import AppKit
import PDFKit

/// A transparent drawing surface above the PDF. Normal text selection,
/// scrolling, magnification and links remain PDFKit's responsibility.
final class MarkupCanvas: NSView {
    weak var tab: ReaderTab?
    var finish: (() -> Void)?
    var points = [NSPoint]()
    weak var page: PDFPage?

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let tab = tab, tab.tool != .select && !tab.tool.usesSelection else { return nil }
        return super.hitTest(point)
    }

    override func resetCursorRects() {
        if let t = tab, t.tool != .select && !t.tool.usesSelection {
            addCursorRect(bounds, cursor: .crosshair)
        }
    }
    override func scrollWheel(with event: NSEvent) { tab?.view.scrollWheel(with: event) }
    override func magnify(with event: NSEvent) { tab?.view.magnify(with: event) }

    override func mouseDown(with event: NSEvent) {
        guard let tab = tab else { return }
        let point = tab.view.convert(event.locationInWindow, from: nil)
        page = tab.view.page(for: point, nearest: false)
        guard page != nil else { return }
        points = [convert(event.locationInWindow, from: nil)]
    }
    override func mouseDragged(with event: NSEvent) {
        guard !points.isEmpty else { return }
        points.append(convert(event.locationInWindow, from: nil))
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        defer { points.removeAll(); page = nil; needsDisplay = true }
        guard let tab = tab, let page = page, !points.isEmpty else { return }
        points.append(convert(event.locationInWindow, from: nil))
        let coords = points.map { tab.view.convert(tab.view.convert($0, from: self), to: page) }
        apply(points: coords, page: page, tab: tab)
    }

    func path(_ points: [NSPoint], kind: Mark) -> NSBezierPath {
        let path = NSBezierPath()
        guard let a = points.first, let b = points.last else { return path }
        let box = NSRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
        switch kind {
        case .box, .crop: path.appendRect(box)
        case .oval: path.appendOval(in: box)
        case .pencil:
            path.move(to: a)
            for p in points.dropFirst() { path.line(to: p) }
        case .arrow:
            path.move(to: a); path.line(to: b)
            let angle = atan2(b.y - a.y, b.x - a.x)
            for d: CGFloat in [-0.48, 0.48] {
                path.move(to: b)
                path.line(to: NSPoint(x: b.x - 12 * cos(angle + d), y: b.y - 12 * sin(angle + d)))
            }
        default: break
        }
        return path
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let tab = tab, points.count > 1 else { return }
        let p = path(points, kind: tab.tool)
        p.lineWidth = 2
        p.lineCapStyle = .round
        (tab.tool == .crop ? NSColor.controlAccentColor : tab.color).setStroke()
        p.stroke()
    }

    func apply(points: [NSPoint], page: PDFPage, tab: ReaderTab) {
        guard let start = points.first, let end = points.last else { return }
        let tool = tab.tool
        let crop = page.bounds(for: .cropBox)
        guard crop.contains(start) else { return }
        if tool == .crop {
            guard tab.pdf.allowsDocumentChanges else { NSSound.beep(); return }
            let next = NSRect(x: min(start.x, end.x), y: min(start.y, end.y),
                              width: abs(start.x - end.x), height: abs(start.y - end.y)).intersection(crop)
            guard next.width > 10, next.height > 10 else { return }
            tab.edit({ page.setBounds(next, for: .cropBox) }, { page.setBounds(crop, for: .cropBox) })
            finish?()
            return
        }
        guard tab.editable else { NSSound.beep(); return }
        if tool == .erase {
            guard let annotation = page.annotation(at: start),
                  !["Link", "Widget"].contains(annotation.type ?? "") else { return }
            tab.edit({ page.removeAnnotation(annotation) }, { page.addAnnotation(annotation) })
            return
        }
        let annotation: PDFAnnotation
        if tool == .note || tool == .text {
            let alert = NSAlert()
            alert.messageText = tool.title
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 26))
            field.placeholderString = tool == .note ? "Add a note" : "Enter text"
            alert.accessoryView = field
            alert.addButton(withTitle: "Add")
            alert.addButton(withTitle: "Cancel")
            alert.window.initialFirstResponder = field
            guard alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else { return }
            let font = NSFont.systemFont(ofSize: 14)
            let measured = (field.stringValue as NSString).boundingRect(with: NSSize(width: 260, height: 2000),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font]).size
            let size = tool == .note ? NSSize(width: 22, height: 22) :
                NSSize(width: min(measured.width + 14, crop.width), height: min(measured.height + 12, crop.height))
            let frame = NSRect(x: min(start.x, crop.maxX - size.width),
                               y: max(crop.minY, start.y - size.height), width: size.width, height: size.height)
            annotation = PDFAnnotation(bounds: frame, forType: tool == .note ? .text : .freeText, withProperties: nil)
            annotation.contents = field.stringValue
            if tool == .text {
                annotation.color = .clear
                annotation.font = font
                annotation.fontColor = tab.color == .systemYellow ? .black : tab.color
            } else { annotation.color = tab.color }
        } else {
            let shape = path(points, kind: tool)
            let box = shape.bounds.insetBy(dx: -2, dy: -2).intersection(crop)
            guard !box.isEmpty && max(box.width, box.height) > 5 else { return }
            let type: PDFAnnotationSubtype = tool == .box ? .square : tool == .oval ? .circle : .ink
            annotation = PDFAnnotation(bounds: box, forType: type, withProperties: nil)
            let border = PDFBorder()
            border.lineWidth = 2
            annotation.border = border
            annotation.color = tab.color
            if type == .ink {
                var transform = AffineTransform()
                transform.translate(x: -box.minX, y: -box.minY)
                shape.transform(using: transform)
                annotation.add(shape)
            }
        }
        tab.edit({ page.addAnnotation(annotation) }, { page.removeAnnotation(annotation) })
        if tool != .pencil { finish?() }
    }
}
