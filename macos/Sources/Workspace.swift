import AppKit
import PDFKit
import UniformTypeIdentifiers
import QuartzCore

final class SidebarHandle: NSButton {
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshAppearance()
    }
    func refreshAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.9).cgColor
        }
    }
}

final class Surface: DropView {
    var onResize: (() -> Void)?
    override func resizeSubviews(withOldSize oldSize: NSSize) { onResize?() }
}

/// Single window. The tab rail and the document sidebar are independent.
/// A hover changes only the rail's frame, never the PDF's scroll view.
final class Reader: NSObject, NSApplicationDelegate, NSWindowDelegate, NSToolbarDelegate,
                    NSSearchFieldDelegate, NSMenuItemValidation, NSTableViewDelegate, NSTableViewDataSource {
    let defaults: UserDefaults
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1190, height: 826),
                          styleMask: [.titled, .resizable, .closable, .miniaturizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
    let root = Surface()
    let split = NSSplitViewController()
    let pane = NSViewController()
    let paper = NSViewController()
    lazy var sideItem = NSSplitViewItem(sidebarWithViewController: pane)
    let strip = TabStrip()
    let railEdge = NSBox()
    let handle = SidebarHandle()
    let documentArea = DropView()
    let empty = NSVisualEffectView()
    let thumbnails = PDFThumbnailView()
    let sidebarList = NSTableView()
    let sidebarScroll = NSScrollView()
    let sidebarCaption = NSTextField(labelWithString: "")
    var rows = [SideRow]()
    var adjusting = false
    var trackingSidebar: NSKeyValueObservation?
    let toolbar = NSToolbar(identifier: "ReaderToolbar")
    let search = NSSearchToolbarItem(itemIdentifier: .findPDF)
    let markupBar = NSVisualEffectView()
    let markupStack = NSStackView()
    var markButtons = [Mark: NSButton]()
    let findBar = NSVisualEffectView()
    let findLabel = NSTextField(labelWithString: "")
    var tabs = [ReaderTab]()
    var current: ReaderTab?
    var left: Bool
    var alwaysShow: Bool
    var contextTab: ReaderTab?
    var pendingSearch: DispatchWorkItem?
    var pendingOpens = [URL]()
    var live = false
    var inTest = false
    var layoutBusy = false
    var panel: NSOpenPanel?
    var picker: NSSharingServicePicker?
    var info: NSPanel?
    var pointerMonitor: Any?
    var keys: Any?
    var lastWide: Bool?
    var overlay: Bool { root.bounds.width - railWidth < 740 }
    var railWidth: CGFloat { left && !tabs.isEmpty ? TabStrip.rail : 0 }
    var topHeight: CGFloat { !left && (tabs.count > 1 || alwaysShow) && !tabs.isEmpty ? TabStrip.height : 0 }
    var showingSidebar: Bool { current?.sidebar != .hidden && current != nil }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        left = defaults.bool(forKey: "leftTabs")
        alwaysShow = defaults.bool(forKey: "alwaysShowTabBar")
        super.init()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        installMenus()
        installWindow()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        live = true
        #if READER_TEST
        runTests(self)
        #else
        let args = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("-") && FileManager.default.fileExists(atPath: $0) }
        pendingOpens.append(contentsOf: args.map { URL(fileURLWithPath: $0) })
        if pendingOpens.isEmpty { show() }
        else {
            let urls = pendingOpens
            pendingOpens = []
            open(urls)
        }
        #endif
    }

    func application(_ sender: NSApplication, open urls: [URL]) {
        if live { open(urls) } else { pendingOpens.append(contentsOf: urls) }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return false
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        guard live else { return }
        for tab in tabs where !tab.dirty && fileStamp(tab.url) != tab.modified {
            guard let pdf = PDFDocument(url: tab.url), !pdf.isLocked, pdf.pageCount > 0,
                  let i = tabs.firstIndex(where: { $0 === tab }) else { continue }
            let replacement = makeTab(tab.url, pdf)
            replacement.lastPosition = tab.position()
            replacement.bookmarks = tab.bookmarks
            replacement.sidebar = tab.sidebar
            tabs[i] = replacement
            strip.list.previews[tab.url] = nil
            if current === tab { select(replacement) } else { updateStrip() }
        }
    }

    func show() {
        if window.isMiniaturized { window.deminiaturize(nil) }
        if NSApp.isHidden { NSApp.unhide(nil) }
        window.makeKeyAndOrderFront(nil)
        if #available(macOS 14, *) { NSApp.activate() }
        else { NSApp.activate(ignoringOtherApps: true) }
    }

    func installWindow() {
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.title = "Prev Tabs"
        window.toolbarStyle = .unified
        window.minSize = NSSize(width: 555, height: 360)
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.center()
        if !inTest { window.setFrameAutosaveName("ReaderWindow") }
        let shell = NSViewController()
        let backdrop = NSView(frame: window.contentView!.bounds)
        shell.view = backdrop
        window.contentViewController = shell
        let guide = window.contentLayoutGuide as! NSLayoutGuide
        backdrop.addSubview(root)
        root.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: guide.topAnchor),
            root.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
            root.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor)
        ])
        root.registerForDraggedTypes([.fileURL])
        root.onDrop = { [weak self] in self?.open($0) }
        documentArea.registerForDraggedTypes([.fileURL])
        documentArea.onDrop = root.onDrop
        shell.addChild(split)
        pane.view = NSView(frame: NSRect(x: 0, y: 0, width: 204, height: 700))
        paper.view = Surface(frame: NSRect(x: 0, y: 0, width: 910, height: 700))
        split.splitView.isVertical = true
        split.splitView.dividerStyle = .thin
        sideItem.canCollapse = true
        sideItem.minimumThickness = 132
        sideItem.maximumThickness = 340
        sideItem.holdingPriority = .init(260)
        split.addSplitViewItem(sideItem)
        let content = NSSplitViewItem(viewController: paper)
        content.minimumThickness = 250
        split.addSplitViewItem(content)
        root.addSubview(split.view)
        split.view.autoresizingMask = []
        paper.view.addSubview(documentArea)
        installSidebar()
        installBars()
        installEmpty()
        installStrip()
        installToolbar()
        (paper.view as? Surface)?.onResize = { [weak self] in self?.layoutPaper() }
        root.onResize = { [weak self] in self?.layoutWindow() }
        trackingSidebar = sideItem.observe(\.isCollapsed, options: [.new]) { [weak self] _, _ in
            guard let self = self, !self.adjusting, !self.overlay, let tab = self.current else { return }
            if self.sideItem.isCollapsed { tab.sidebar = .hidden }
            else if tab.sidebar == .hidden { tab.sidebar = tab.lastSidebar }
            self.refreshSidebar()
            self.layoutPaper()
        }
        let nc = NotificationCenter.default
        for name in [Notification.Name.PDFViewPageChanged, .PDFViewScaleChanged, .PDFViewSelectionChanged] {
            nc.addObserver(self, selector: #selector(pdfChanged), name: name, object: nil)
        }
        nc.addObserver(self, selector: #selector(dividerChanged), name: NSSplitView.didResizeSubviewsNotification, object: split.splitView)
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, self.window.isKeyWindow, self.window.attachedSheet == nil else { return event }
            let flags = event.modifierFlags.intersection([.command,.control,.option,.shift])
            if event.keyCode == 48 && (flags == [.control] || flags == [.control,.shift]) {
                self.cycle(flags.contains(.shift) ? -1 : 1)
                return nil
            }
            if event.keyCode == 53 && self.escape() { return nil }
            if event.keyCode == 36, self.current != nil, self.window.firstResponder === self.search.searchField.currentEditor(),
               self.search.searchField.currentEditor() != nil {
                self.commitSearch(next: true, backwards: flags.contains(.shift))
                return nil
            }
            return event
        }
        pointerMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            guard let self = self else { return event }
            return self.filterPointer(event)
        }
        refreshAll()
    }

    func filterPointer(_ event: NSEvent) -> NSEvent? {
        guard event.window === window, let t = current else { return event }
        let p = self.documentArea.convert(event.locationInWindow, from: nil)
        let inStrip = !self.strip.isHidden && self.strip.bounds.contains(self.strip.convert(event.locationInWindow, from: nil))
        let inPane = self.showingSidebar && self.sidebarContainer.bounds.contains(
            self.sidebarContainer.convert(event.locationInWindow, from: nil))
        if inStrip || self.handle.frame.contains(self.paper.view.convert(event.locationInWindow, from: nil)) { return event }
        if inPane {
            // In a narrow window the sidebar lives above the PDF. Let
            // PDFKit handle the click before dismissing the overlay.
            if self.overlay, t.sidebar == .thumbnails, event.type == .leftMouseDown {
                let page = t.index
                let picked = thumbnailIndex(at: event.locationInWindow, in: t)
                DispatchQueue.main.async { [weak self, weak t] in
                    guard let self = self, let t = t, self.current === t,
                          self.overlay, t.sidebar == .thumbnails else { return }
                    // A click in an inactive window may select the window
                    // without navigating. Honor the picked page in that case.
                    if let picked = picked, t.index == page, page != picked { t.move(picked) }
                    if picked != nil || t.index != page { self.setSidebar(.hidden) }
                }
            }
            return event
        }
        if event.type == .leftMouseDown, self.overlay, self.showingSidebar, self.documentArea.bounds.contains(p) {
            self.setSidebar(.hidden)
            return nil
        }
        if event.type == .leftMouseUp, t.tool.usesSelection, self.documentArea.bounds.contains(p) {
            DispatchQueue.main.async { [weak self, weak t] in
                guard let t = t, self?.current === t, t.tool.usesSelection else { return }
                _ = t.markup(t.tool)
            }
        }
        return event
    }

    func installEmpty() {
        empty.material = .underWindowBackground
        empty.state = .active
        documentArea.addSubview(empty)
        // Read our own resource without waiting for the system icon service.
        let appIcon = Bundle.main.url(forResource: "prev", withExtension: "icns").flatMap { NSImage(contentsOf: $0) }
        let icon = NSImageView(image: appIcon ?? symbol("doc.richtext", "Prev Tabs", size: 90))
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 104).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 104).isActive = true
        let title = NSTextField(labelWithString: "Prev Tabs")
        title.font = .systemFont(ofSize: 26, weight: .semibold)
        let hint = NSTextField(labelWithString: "Drop PDFs here or open them from Finder.")
        hint.textColor = .secondaryLabelColor
        let button = NSButton(title: "Open…", target: self, action: #selector(choose))
        button.bezelStyle = .rounded
        button.keyEquivalent = "\r"
        let stack = NSStackView(views: [icon, title, hint, button])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 11
        stack.setCustomSpacing(20, after: hint)
        stack.translatesAutoresizingMaskIntoConstraints = false
        empty.addSubview(stack)
        NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo: empty.centerXAnchor),
                                     stack.centerYAnchor.constraint(equalTo: empty.centerYAnchor, constant: 10)])
    }

    func installStrip() {
        root.addSubview(strip)
        strip.onAdd = { [weak self] in self?.choose() }
        strip.list.onSelect = { [weak self] in self?.select($0) }
        strip.list.onMove = { [weak self] in self?.moveTab($0, $1) }
        strip.list.onClose = { [weak self] in self?.close($0) }
        strip.list.onDrop = root.onDrop
        strip.list.onMenu = { [weak self] in self?.tabMenu($0, event: $1, view: $2) }
        strip.onExpand = { [weak self] expanded in
            guard let self = self else { return }
            var frame = self.strip.frame
            frame.size.width = expanded ? TabStrip.expandedWidth : TabStrip.rail
            self.strip.layer?.shadowColor = NSColor.black.cgColor
            self.strip.layer?.shadowOffset = CGSize(width: 4, height: 0)
            self.strip.layer?.shadowRadius = 10
            self.strip.layer?.shadowOpacity = expanded ? 0.14 : 0
            NSAnimationContext.runAnimationGroup { context in
                context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.16
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.strip.animator().frame = frame
            }
        }
        railEdge.boxType = .separator
        root.addSubview(railEdge, positioned: .below, relativeTo: strip)
        handle.bezelStyle = .regularSquare
        handle.isBordered = false
        handle.wantsLayer = true
        handle.layer?.cornerRadius = 7
        handle.target = self
        handle.action = #selector(toggleSidebar)
        handle.setAccessibilityLabel("Toggle Thumbnails")
        paper.view.addSubview(handle)
    }

    func layoutWindow() {
        guard !layoutBusy, root.bounds.width > 0 else { return }
        layoutBusy = true
        defer { layoutBusy = false }
        let old = adjusting
        adjusting = true
        defer { adjusting = old }
        let r = root.bounds
        let rail = railWidth, top = topHeight
        split.view.frame = NSRect(x: rail, y: top, width: max(1, r.width-rail), height: max(1, r.height-top))
        let narrow = overlay
        if lastWide != !narrow || sideItem.isCollapsed != (narrow || !showingSidebar) {
            lastWide = !narrow
            if let owner = sidebarContainer.superview, owner !== pane.view, !narrow {
                sidebarContainer.removeFromSuperview()
                pane.view.addSubview(sidebarContainer)
            }
            sideItem.isCollapsed = narrow || !showingSidebar
            if !sideItem.isCollapsed { split.splitView.setPosition(current?.sidebarWidth ?? 204, ofDividerAt: 0) }
        }
        if narrow && sidebarContainer.superview !== paper.view {
            sidebarContainer.removeFromSuperview()
            paper.view.addSubview(sidebarContainer, positioned: .below, relativeTo: handle)
        }
        sidebarContainer.isHidden = !showingSidebar
        split.view.layoutSubtreeIfNeeded()
        strip.isHidden = rail == 0 && top == 0
        strip.vertical = left
        strip.frame = left ? NSRect(x: 0, y: 0, width: strip.expanded ? TabStrip.expandedWidth : rail, height: r.height)
                           : NSRect(x: 0, y: 0, width: r.width, height: top)
        strip.needsLayout = true
        railEdge.isHidden = !left || rail == 0
        railEdge.frame = NSRect(x: rail, y: 0, width: 1, height: r.height)
        layoutPaper()
    }

    let sidebarContainer = NSVisualEffectView()
    func layoutPaper() {
        let b = paper.view.bounds
        guard b.width > 0 else { return }
        let marks: CGFloat = (current?.showsMarkup ?? false) ? 40 : 0
        let find: CGFloat = (current?.query.isEmpty ?? true) ? 0 : 35
        markupBar.frame = NSRect(x: 0, y: 0, width: b.width, height: marks)
        markupBar.isHidden = marks == 0
        findBar.frame = NSRect(x: 0, y: marks, width: b.width, height: find)
        findBar.isHidden = find == 0
        documentArea.frame = NSRect(x: 0, y: marks+find, width: b.width, height: max(1,b.height-marks-find))
        empty.frame = documentArea.bounds
        empty.isHidden = current != nil
        let panelWidth = overlay ? min(220, current?.sidebarWidth ?? 204) : pane.view.bounds.width
        if overlay {
            sidebarContainer.frame = NSRect(x: 0, y: marks+find, width: panelWidth, height: documentArea.bounds.height)
        } else { sidebarContainer.frame = pane.view.bounds }
        layoutSidebar()
        let offset: CGFloat = overlay && showingSidebar ? panelWidth : 0
        handle.frame = NSRect(x: offset-2, y: documentArea.frame.midY-21, width: 15, height: 42)
        handle.image = symbol(showingSidebar ? "chevron.compact.left" : "chevron.compact.right", "Toggle Sidebar", size: 12)
        handle.contentTintColor = .secondaryLabelColor
        handle.refreshAppearance()
        handle.toolTip = showingSidebar ? "Hide Sidebar" : "Show Thumbnails"
        handle.isHidden = current == nil
        if let t = current, t.view.superview === documentArea {
            t.view.frame = documentArea.bounds
            t.canvas.frame = documentArea.bounds
        }
    }

    @objc func dividerChanged(_ note: Notification) {
        guard !adjusting, !overlay, showingSidebar, !sideItem.isCollapsed else { return }
        let width = pane.view.bounds.width
        if width >= 131 {
            current?.sidebarWidth = width
            defaults.set(Double(width), forKey: "sidebarWidth")
            layoutPaper()
        }
    }
    @objc func pdfChanged(_ note: Notification) {
        guard let t = current, note.object as? PDFView === t.view, !adjusting else { return }
        if note.name == .PDFViewSelectionChanged { return }
        updateTitle()
        strip.list.needsDisplay = true
    }
    func updateTitle() {
        guard let t = current else {
            window.title = "Prev Tabs"; window.subtitle = ""; window.isDocumentEdited = false
            return
        }
        // Title and subtitle are sufficient here. Creating a document proxy
        // blocks the first open on machines still starting IconServices.
        window.title = t.name
        window.subtitle = t.pageLabel
        window.isDocumentEdited = t.dirty
    }
    func updateStrip() {
        strip.list.tabs = tabs
        strip.list.selected = current
        strip.needsLayout = true
        strip.list.needsDisplay = true
        strip.reveal()
    }
    func refreshAll() {
        updateTitle()
        layoutWindow()
        refreshSidebar()
        updateStrip()
        refreshTools()
        refreshFind()
        toolbar.validateVisibleItems()
    }
}
