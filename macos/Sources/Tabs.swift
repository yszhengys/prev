import AppKit
import PDFKit

func symbol(_ name: String, _ title: String, size: CGFloat = 14) -> NSImage {
    let image = NSImage(systemSymbolName: name, accessibilityDescription: title) ??
        NSImage(systemSymbolName: "doc", accessibilityDescription: title)!
    return image.withSymbolConfiguration(.init(pointSize: size, weight: .regular)) ?? image
}

func iconButton(_ image: String, _ title: String, _ target: AnyObject?, _ action: Selector) -> NSButton {
    let button = NSButton(image: symbol(image, title), target: target, action: action)
    button.isBordered = false
    button.bezelStyle = .texturedRounded
    button.imagePosition = .imageOnly
    button.setAccessibilityLabel(title)
    button.toolTip = title
    button.contentTintColor = .labelColor
    return button
}

class DropView: NSView {
    var onDrop: (([URL]) -> Void)?
    override var isFlipped: Bool { true }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) ? .copy : []
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let files = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty else { return false }
        onDrop?(files)
        return true
    }
}

final class TabScroll: NSScrollView {
    var vertical = false
    override func scrollWheel(with event: NSEvent) {
        if !vertical && abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) {
            var r = contentView.bounds
            r.origin.x -= event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 22)
            contentView.scroll(to: contentView.constrainBoundsRect(r).origin)
            reflectScrolledClipView(contentView)
        } else { super.scrollWheel(with: event) }
    }
}

final class TabStrip: NSVisualEffectView {
    static let rail: CGFloat = 48
    static let expandedWidth: CGFloat = 254
    static let height: CGFloat = 34
    var vertical = false
    var expanded = false
    var menuOpen = false
    var onExpand: ((Bool) -> Void)?
    var onAdd: (() -> Void)?
    let scroll = TabScroll()
    let list = TabList()
    private var tracking: NSTrackingArea?
    private var pending: DispatchWorkItem?
    lazy var plus = iconButton("plus", "Open in New Tab (⌘T)", self, #selector(add))

    override var isFlipped: Bool { true }
    init() {
        super.init(frame: .zero)
        material = .titlebar
        blendingMode = .withinWindow
        state = .followsWindowActiveState
        wantsLayer = true
        layer?.masksToBounds = false
        scroll.documentView = list
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false
        scroll.verticalScrollElasticity = .none
        scroll.horizontalScrollElasticity = .none
        list.strip = self
        list.registerForDraggedTypes([.fileURL])
        addSubview(scroll)
        addSubview(plus)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func add() { onAdd?() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = tracking { removeTrackingArea(old) }
        let area = NSTrackingArea(rect: bounds, options: [.activeInActiveApp, .inVisibleRect,
            .mouseEnteredAndExited, .mouseMoved, .enabledDuringMouseDrag], owner: self, userInfo: nil)
        tracking = area
        addTrackingArea(area)
    }

    func hover(_ inside: Bool, immediately: Bool = false) {
        pending?.cancel()
        guard vertical, !isHidden, inside != expanded else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.vertical, !self.isHidden,
                inside || (!self.menuOpen && self.list.dragSource == nil) else { return }
            self.expanded = inside
            self.onExpand?(inside)
        }
        pending = work
        if immediately { work.perform() }
        else { DispatchQueue.main.asyncAfter(deadline: .now() + (inside ? 0.09 : 0.22), execute: work) }
    }

    func checkPointer() {
        if let point = window?.mouseLocationOutsideOfEventStream {
            hover(bounds.contains(convert(point, from: nil)))
        }
    }

    override func mouseEntered(with event: NSEvent) { hover(true); mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { list.hoverIndex = nil; hover(false) }
    override func mouseMoved(with event: NSEvent) {
        list.hoverIndex = list.index(at: list.convert(event.locationInWindow, from: nil))
        if vertical && !expanded && pending == nil { hover(true) }
    }

    func reset() {
        pending?.cancel()
        pending = nil
        expanded = false
        list.hoverIndex = nil
    }

    override func layout() {
        super.layout()
        scroll.vertical = vertical
        if vertical {
            scroll.frame = NSRect(x: 0, y: 3, width: bounds.width, height: max(0, bounds.height - 47))
            plus.frame = NSRect(x: 6, y: bounds.height - 42, width: 36, height: 36)
        } else {
            scroll.frame = NSRect(x: 0, y: 0, width: max(0,bounds.width - 39), height: bounds.height)
            plus.frame = NSRect(x: bounds.width - 36, y: 2, width: 32, height: 30)
        }
        list.updateSize(scroll.bounds.size)
    }

    func reveal() {
        layoutSubtreeIfNeeded()
        if let active = list.selected, let i = list.tabs.firstIndex(where: { $0 === active }) {
            list.scrollToVisible(list.box(i))
        }
    }
}

final class TabList: DropView {
    weak var strip: TabStrip?
    var tabs = [ReaderTab]()
    weak var selected: ReaderTab?
    var onSelect: ((ReaderTab) -> Void)?
    var onClose: ((ReaderTab) -> Void)?
    var onMove: ((Int, Int) -> Void)?
    var onMenu: ((ReaderTab, NSEvent, NSView) -> Void)?
    var hoverIndex: Int? { didSet { if oldValue != hoverIndex { needsDisplay = true } } }
    var dragSource: Int?
    var dragTarget: Int?
    private var start: NSPoint?
    private var pressedClose: Int?
    var previews = [URL: NSImage]()
    private var span: CGFloat = 150
    private var vertical: Bool { strip?.vertical ?? false }

    func updateSize(_ viewport: NSSize) {
        span = vertical ? 51 : min(285, max(124, floor(viewport.width / CGFloat(max(1, tabs.count)))))
        let total = span * CGFloat(tabs.count)
        frame = NSRect(origin: .zero, size: vertical ?
            NSSize(width: viewport.width, height: max(viewport.height, total)) :
            NSSize(width: max(viewport.width, total), height: viewport.height))
        needsDisplay = true
        removeAllToolTips()
        for i in tabs.indices {
            addToolTip(box(i), owner: self, userData: nil)
        }
    }

    @objc func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
                    userData data: UnsafeMutableRawPointer?) -> String {
        guard let i = index(at: point) else { return "" }
        return tabs[i].url.path
    }

    func box(_ i: Int) -> NSRect {
        let start = span * CGFloat(i)
        return vertical ? NSRect(x: 0, y: start, width: bounds.width, height: span) :
            NSRect(x: start, y: 0, width: span, height: bounds.height)
    }
    func closeBox(_ i: Int) -> NSRect {
        let r = box(i)
        return NSRect(x: vertical ? r.maxX - 29 : r.minX + 6, y: r.midY - 10, width: 20, height: 20)
    }
    func index(at p: NSPoint) -> Int? {
        guard bounds.contains(p), span > 0 else { return nil }
        let i = Int((vertical ? p.y : p.x) / span)
        return tabs.indices.contains(i) ? i : nil
    }
    func hasClose(_ i: Int) -> Bool { (!vertical || bounds.width > 165) && (tabs[i] === selected || hoverIndex == i) }

    func label(_ text: String, _ rect: NSRect, size: CGFloat, weight: NSFont.Weight = .regular,
               color: NSColor = .labelColor, centered: Bool = false) {
        guard rect.width > 2 else { return }
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byTruncatingTail
        p.alignment = centered ? .center : .left
        (text as NSString).draw(in: rect, withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color, .paragraphStyle: p])
    }

    override func draw(_ dirtyRect: NSRect) {
        for (i, tab) in tabs.enumerated() {
            let r = box(i)
            guard r.intersects(dirtyRect) else { continue }
            let active = tab === selected
            let inside = hoverIndex == i
            if active || inside {
                let fill: NSColor = active ? (vertical ? .controlAccentColor.withAlphaComponent(0.16) : .controlBackgroundColor)
                    : .labelColor.withAlphaComponent(0.065)
                fill.setFill()
                NSBezierPath(roundedRect: r.insetBy(dx: 4, dy: 3), xRadius: 7, yRadius: 7).fill()
            } else if !vertical && i > 0 && tabs[i-1] !== selected {
                NSColor.separatorColor.setFill()
                NSRect(x: r.minX, y: 10, width: 1, height: 14).fill()
            }
            if vertical {
                let t = NSRect(x: 12, y: r.midY - 16, width: 24, height: 32)
                if previews[tab.url] == nil {
                    previews[tab.url] = tab.pdf.page(at: 0)?.thumbnail(of: NSSize(width: 54, height: 72), for: .cropBox)
                }
                if let image = previews[tab.url] {
                    let k = min(t.width / image.size.width, t.height / image.size.height)
                    let w = image.size.width * k, h = image.size.height * k
                    let dst = NSRect(x: t.midX - w/2, y: t.midY - h/2, width: w, height: h)
                    image.draw(in: dst, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                    NSColor.separatorColor.setStroke()
                    NSBezierPath(rect: dst).stroke()
                }
                if active {
                    NSColor.controlAccentColor.setFill()
                    NSBezierPath(roundedRect: NSRect(x: 3, y: t.minY + 4, width: 3, height: 24), xRadius: 1.5, yRadius: 1.5).fill()
                }
                if r.width > 100 {
                    label(tab.name, NSRect(x: 47, y: r.midY - 17, width: r.width - 80, height: 17),
                          size: 13, weight: active ? .semibold : .regular)
                    label(tab.detail, NSRect(x: 47, y: r.midY + 2, width: r.width - 71, height: 15),
                          size: 11, color: .secondaryLabelColor)
                }
            } else {
                label(tab.name, NSRect(x: r.minX + 27, y: r.midY-8, width: r.width-48, height: 17),
                      size: 12, weight: active ? .medium : .regular,
                      color: active ? .labelColor : .secondaryLabelColor, centered: true)
            }
            if hasClose(i) {
                let close = closeBox(i)
                label(tab.dirty && !inside ? "●" : "×", close.offsetBy(dx: 0, dy: tab.dirty && !inside ? 4 : 1),
                      size: tab.dirty && !inside ? 10 : 15, color: .secondaryLabelColor, centered: true)
            } else if tab.dirty {
                NSColor.controlAccentColor.setFill()
                NSBezierPath(ovalIn: NSRect(x: r.minX + 7, y: r.minY + 6, width: 6, height: 6)).fill()
            }
            if dragTarget == i, let old = dragSource {
                NSColor.controlAccentColor.setFill()
                if vertical { NSRect(x: 4, y: (i < old ? r.minY : r.maxY-2), width: r.width-8, height: 2).fill() }
                else { NSRect(x: (i < old ? r.minX : r.maxX-2), y: 3, width: 2, height: r.height-6).fill() }
            }
        }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let i = index(at: p) else { return }
        if hasClose(i) && closeBox(i).contains(p) { pressedClose = i; return }
        start = p
        dragSource = i
        onSelect?(tabs[i])
    }
    override func mouseDragged(with event: NSEvent) {
        guard let a = start else { return }
        let p = convert(event.locationInWindow, from: nil)
        if hypot(a.x - p.x, a.y - p.y) > 5 {
            _ = autoscroll(with: event)
            dragTarget = index(at: p)
            needsDisplay = true
        }
    }
    override func mouseUp(with event: NSEvent) {
        defer {
            start = nil; pressedClose = nil; dragSource = nil; dragTarget = nil
            needsDisplay = true; strip?.checkPointer()
        }
        if let i = pressedClose, tabs.indices.contains(i), closeBox(i).contains(convert(event.locationInWindow, from: nil)) {
            onClose?(tabs[i])
        } else if let from = dragSource, let to = dragTarget, from != to { onMove?(from, to) }
    }
    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2, let i = index(at: convert(event.locationInWindow, from: nil)) { onClose?(tabs[i]) }
    }
    override func rightMouseDown(with event: NSEvent) {
        guard let i = index(at: convert(event.locationInWindow, from: nil)) else { return }
        strip?.menuOpen = true
        onMenu?(tabs[i], event, self)
        strip?.menuOpen = false
        strip?.checkPointer()
    }
}
