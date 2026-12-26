import AppKit
import PDFKit

extension NSToolbarItem.Identifier {
    static let pane = Self("pane")
    static let boundary = Self("boundary")
    static let zoomPDF = Self("zoom")
    static let mark = Self("highlight")
    static let rotatePage = Self("rotate")
    static let editPDF = Self("markup")
    static let inspect = Self("info")
    static let send = Self("share")
    static let findPDF = Self("search")
    static let movePage = Self("navigation")
    static let showPage = Self("page")
    static let openPDF = Self("open")
    static let exportPDF = Self("export")
}

extension Reader {
    typealias Item = NSToolbarItem.Identifier
    func installToolbar() {
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = true
        toolbar.autosavesConfiguration = !inTest
        toolbar.delegate = self
        search.label = "Search"
        search.paletteLabel = "Search"
        search.preferredWidthForSearchField = 224
        search.searchField.placeholderString = "Search"
        search.searchField.delegate = self
        search.searchField.sendsSearchStringImmediately = true
        search.searchField.sendsWholeSearchString = false
        search.searchField.target = self
        search.searchField.action = #selector(searchAction)
        window.toolbar = toolbar
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [Item] {
        [.pane, .boundary, .flexibleSpace, .zoomPDF, .mark, .rotatePage, .editPDF, .inspect, .send, .findPDF]
    }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [Item] {
        toolbarDefaultItemIdentifiers(toolbar) + [.movePage, .showPage, .openPDF, .exportPDF, .space]
    }
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: Item,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        func simple(_ icon: String, _ title: String, _ action: String) -> NSToolbarItem {
            let item = NSToolbarItem(itemIdentifier: id)
            item.image = symbol(icon, title)
            item.label = title
            item.paletteLabel = title
            item.toolTip = title
            item.target = self
            item.action = #selector(command)
            item.tag = Command(rawValue: action)?.tag ?? 0
            item.autovalidates = false
            return item
        }
        func group(_ icons: [String], _ labels: [String], _ title: String, _ action: Selector) -> NSToolbarItem {
            let group = NSToolbarItemGroup(itemIdentifier: id,
                images: zip(icons,labels).map { symbol($0.0,$0.1) },
                selectionMode: .momentary, labels: labels, target: self, action: action)
            group.label = title
            group.paletteLabel = title
            group.autovalidates = false
            for (part, label) in zip(group.subitems,labels) { part.toolTip = label }
            return group
        }
        switch id {
        case .pane:
            let item = NSMenuToolbarItem(itemIdentifier: id)
            item.label = "Sidebar"
            item.paletteLabel = item.label
            item.image = symbol("sidebar.left", "Sidebar")
            item.toolTip = "Show or Hide Sidebar"
            item.showsIndicator = true
            item.itemMenu = sidebarMenu()
            item.target = self
            item.action = #selector(toggleSidebar)
            item.autovalidates = false
            return item
        case .boundary:
            return NSTrackingSeparatorToolbarItem(identifier: id, splitView: split.splitView, dividerIndex: 0)
        case .zoomPDF:
            return group(["minus.magnifyingglass","1.magnifyingglass","plus.magnifyingglass"],
                         ["Zoom Out","Actual Size","Zoom In"],"Zoom",#selector(zoomGroup))
        case .movePage:
            return group(["chevron.left","chevron.right"],["Previous Page","Next Page"],"Pages",#selector(paging))
        case .mark:
            let item = NSMenuToolbarItem(itemIdentifier: id)
            item.label = "Highlight"
            item.paletteLabel = item.label
            item.image = symbol("highlighter", "Highlight")
            item.toolTip = "Highlight Selection"
            item.showsIndicator = true
            item.itemMenu = colors()
            item.target = self
            item.action = #selector(highlight)
            item.autovalidates = false
            return item
        case .findPDF: return search
        case .rotatePage: return simple("rotate.left","Rotate Left","rotateLeft")
        case .editPDF: return simple("pencil.tip.crop.circle","Markup","markup")
        case .inspect: return simple("info.circle","Inspector","inspector")
        case .send: return simple("square.and.arrow.up","Share","share")
        case .showPage: return simple("number","Go to Page","page")
        case .openPDF: return simple("folder","Open","open")
        case .exportPDF: return simple("square.and.arrow.down","Export","export")
        default: return nil
        }
    }

    @objc func paging(_ sender: NSToolbarItemGroup) {
        if sender.selectedIndex == 0 { current?.view.goToPreviousPage(nil) }
        else { current?.view.goToNextPage(nil) }
    }
    @objc func zoomGroup(_ sender: NSToolbarItemGroup) {
        switch sender.selectedIndex {
        case 0: adjustZoom(.zoomOut)
        case 1: adjustZoom(.actual)
        case 2: adjustZoom(.zoomIn)
        default: break
        }
    }
    func adjustZoom(_ command: Command) {
        guard let t = current else { return }
        let anchor = t.position()
        let v = t.view
        v.autoScales = command == .fit
        switch command {
        case .actual: v.scaleFactor = 1
        case .zoomOut: v.zoomOut(nil)
        case .zoomIn: v.zoomIn(nil)
        default: break
        }
        t.restore(anchor)
        updateTitle()
    }

    func installBars() {
        for bar in [markupBar, findBar] {
            bar.material = .headerView
            bar.blendingMode = .withinWindow
            bar.state = .followsWindowActiveState
            paper.view.addSubview(bar)
        }
        markupStack.orientation = .horizontal
        markupStack.alignment = .centerY
        markupStack.spacing = 4
        for (index,kind) in Mark.allCases.enumerated() {
            let button = iconButton(kind.symbol,kind.title,self,#selector(chooseMark))
            button.tag = index
            button.setButtonType(.toggle)
            button.bezelStyle = .texturedRounded
            button.isBordered = true
            button.widthAnchor.constraint(equalToConstant: 33).isActive = true
            button.heightAnchor.constraint(equalToConstant: 27).isActive = true
            markButtons[kind] = button
            markupStack.addArrangedSubview(button)
        }
        let color = iconButton("circle.fill","Markup Color",self,#selector(chooseColor))
        color.widthAnchor.constraint(equalToConstant: 32).isActive = true
        color.heightAnchor.constraint(equalToConstant: 26).isActive = true
        color.identifier = .init("color")
        markupStack.addArrangedSubview(color)
        let scroller = TabScroll()
        scroller.drawsBackground = false
        scroller.documentView = markupStack
        scroller.automaticallyAdjustsContentInsets = false
        markupStack.frame = NSRect(x: 0, y: 0, width: 37*CGFloat(Mark.allCases.count+1), height: 34)
        scroller.translatesAutoresizingMaskIntoConstraints = false
        markupBar.addSubview(scroller)
        let w = scroller.widthAnchor.constraint(equalToConstant: markupStack.frame.width)
        w.priority = .defaultHigh
        NSLayoutConstraint.activate([scroller.centerXAnchor.constraint(equalTo: markupBar.centerXAnchor),
            scroller.centerYAnchor.constraint(equalTo: markupBar.centerYAnchor),
            scroller.heightAnchor.constraint(equalToConstant: 34), w,
            scroller.widthAnchor.constraint(lessThanOrEqualTo: markupBar.widthAnchor, constant: -10)])
        let prev = iconButton("chevron.left","Previous Result",self,#selector(findPrevious))
        let next = iconButton("chevron.right","Next Result",self,#selector(findNext))
        let show = NSButton(title: "Results", target: self, action: #selector(toggleResults))
        let done = NSButton(title: "Done", target: self, action: #selector(endFind))
        show.bezelStyle = .rounded
        done.bezelStyle = .rounded
        findLabel.font = .monospacedDigitSystemFont(ofSize: 12,weight: .regular)
        findLabel.textColor = .secondaryLabelColor
        let line = NSStackView(views: [show, findLabel, prev, next, done])
        line.spacing = 12
        line.alignment = .centerY
        line.translatesAutoresizingMaskIntoConstraints = false
        findBar.addSubview(line)
        NSLayoutConstraint.activate([line.trailingAnchor.constraint(equalTo: findBar.trailingAnchor,constant: -10),
                                     line.centerYAnchor.constraint(equalTo: findBar.centerYAnchor)])
    }
    func refreshTools() {
        for item in toolbar.items {
            switch item.itemIdentifier {
            case .pane, .zoomPDF, .movePage, .showPage, .editPDF, .inspect, .send, .exportPDF, .findPDF:
                item.isEnabled = current != nil
            case .mark:
                item.isEnabled = current?.editable == true
                item.image = symbol(current?.tool == .highlight ? "highlighter.badge.ellipsis" : "highlighter","Highlight")
            case .rotatePage: item.isEnabled = current?.pdf.allowsDocumentChanges == true
            default: break
            }
        }
        for (kind,button) in markButtons {
            button.state = current?.tool == kind ? .on : .off
            button.isEnabled = kind == .select || (kind == .crop ? current?.pdf.allowsDocumentChanges == true : current?.editable == true)
        }
        (markupStack.arrangedSubviews.last as? NSButton)?.contentTintColor = current?.color
    }

    @objc func highlight() { setTool(.highlight) }
    @objc func chooseMark(_ sender: NSButton) { setTool(Mark.allCases[sender.tag]) }
    @objc func chooseColor(_ sender: NSButton) {
        colors().popUp(positioning: nil, at: NSPoint(x: 0,y: sender.bounds.minY), in: sender)
    }
    func setTool(_ kind: Mark) {
        guard let t = current else { return }
        if kind.usesSelection && t.markup(kind) { t.tool = .select }
        else { t.tool = t.tool == kind ? .select : kind }
        window.invalidateCursorRects(for: t.canvas)
        window.makeFirstResponder(t.view)
        refreshTools()
    }

    func controlTextDidChange(_ notification: Notification) {
        guard notification.object as? NSSearchField === search.searchField else { return }
        queueSearch()
    }
    @objc func searchAction() { queueSearch() }
    func queueSearch() {
        pendingSearch?.cancel()
        guard let t = current, t.query != search.searchField.stringValue else { return }
        if search.searchField.stringValue.isEmpty { endFind(); return }
        let work = DispatchWorkItem { [weak self, weak t] in
            if let self = self, self.current === t { self.commitSearch(next: false) }
        }
        pendingSearch = work
        DispatchQueue.main.asyncAfter(deadline: .now()+0.17, execute: work)
    }
    func commitSearch(next: Bool, backwards: Bool = false) {
        guard let t = current else { return }
        pendingSearch?.cancel()
        let q = search.searchField.stringValue
        if q != t.query { t.find(q); layoutPaper() }
        else if next { t.focusMatch(t.match + (backwards ? -1 : 1)) }
    }
    @objc func findNext() { commitSearch(next: true) }
    @objc func findPrevious() { commitSearch(next: true, backwards: true) }
    func refreshFind() {
        guard let t = current else { return }
        if t.matches.isEmpty { findLabel.stringValue = t.pdf.isFinding ? "Searching…" : "No matches" }
        else { findLabel.stringValue = "\(t.match + 1) of \(t.matches.count)" }
    }
    @objc func toggleResults() {
        guard let t = current else { return }
        if t.sidebar == .results { setSidebar(t.lastSearchSidebar) }
        else { t.lastSearchSidebar = t.sidebar; setSidebar(.results) }
    }
    @objc func endFind() {
        pendingSearch?.cancel()
        guard let t = current else { return }
        search.searchField.stringValue = ""
        t.find("")
        if t.sidebar == .results { setSidebar(t.lastSearchSidebar) }
        layoutPaper()
        window.makeFirstResponder(t.view)
    }
    func escape() -> Bool {
        guard let t = current else { return false }
        if strip.expanded { strip.hover(false, immediately: true) }
        else if t.tool != .select { setTool(.select) }
        else if !t.query.isEmpty { endFind() }
        else if overlay && showingSidebar { setSidebar(.hidden) }
        else if t.showsMarkup { perform(.markup) }
        else { return false }
        return true
    }
}
