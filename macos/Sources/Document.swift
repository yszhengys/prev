import AppKit
import PDFKit

enum Sidebar: Int {
    case hidden, thumbnails, outline, notes, bookmarks, results
}

enum Mark: String, CaseIterable {
    case select, highlight, underline, strike, pencil, box, oval, arrow, text, note, crop, erase
    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .highlight: return "highlighter"
        case .underline: return "underline"
        case .strike: return "strikethrough"
        case .pencil: return "pencil.tip"
        case .box: return "rectangle"
        case .oval: return "oval"
        case .arrow: return "arrow.up.right"
        case .text: return "textformat"
        case .note: return "note.text"
        case .crop: return "crop"
        case .erase: return "eraser"
        }
    }
    var title: String {
        switch self {
        case .select: return "Text Selection"
        case .strike: return "Strikethrough"
        case .box: return "Rectangle"
        case .text: return "Text Box"
        case .erase: return "Remove Markup"
        default: return rawValue.capitalized
        }
    }
    var usesSelection: Bool { self == .highlight || self == .underline || self == .strike }
}

struct Change {
    let apply: () -> Void
    let revert: () -> Void
    let before: UUID
    let after = UUID()
}

func fileStamp(_ url: URL) -> Date? {
    // Retained URLs can cache resource values across an external edit.
    (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
}

final class ReaderTab: NSObject, PDFDocumentDelegate {
    let url: URL
    let pdf: PDFDocument
    let view: PDFView
    let canvas = MarkupCanvas()
    var modified: Date?
    var sidebar: Sidebar
    var lastSidebar: Sidebar = .thumbnails
    var sidebarWidth: CGFloat
    var bookmarks = IndexSet()
    var query = ""
    var matches = [PDFSelection]()
    var match = -1
    var lastSearchSidebar: Sidebar = .hidden
    var refreshSearch: (() -> Void)?
    var refresh: (() -> Void)?
    var tool: Mark = .select
    var color = NSColor.systemYellow
    var showsMarkup = false
    var lastPosition: ReadingPosition?
    var attached = false
    private var revision = UUID()
    private var saved: UUID
    private(set) var undo = [Change]()
    private(set) var redo = [Change]()
    var dirty: Bool { saved != revision }
    var index: Int {
        guard let page = view.currentPage else { return 0 }
        let i = pdf.index(for: page)
        return i < pdf.pageCount ? i : 0
    }
    var pageLabel: String { "Page \(index + 1) of \(pdf.pageCount)" }
    var detail: String { "\(pageLabel)  ·  \(Int((view.scaleFactor * 100).rounded()))%" }
    var name: String { url.lastPathComponent }
    var editable: Bool { pdf.allowsCommenting && !pdf.isLocked }
    var settingsKey: String { "reading:" + url.absoluteString }

    init(url: URL, pdf: PDFDocument, frame: NSRect, defaults: UserDefaults) {
        self.url = url
        self.pdf = pdf
        self.saved = revision
        modified = fileStamp(url)
        sidebar = defaults.object(forKey: "showThumbnails") as? Bool == false ? .hidden : .thumbnails
        let width = CGFloat(defaults.double(forKey: "sidebarWidth"))
        sidebarWidth = width > 0 ? max(132, min(340, width)) : 204
        view = PDFView(frame: NSRect(origin: .zero, size: frame.size))
        super.init()
        view.autoresizingMask = [.width, .height]
        view.backgroundColor = .windowBackgroundColor
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.displayBox = .cropBox
        view.displaysPageBreaks = true
        view.pageBreakMargins = NSEdgeInsets(top: 6, left: 9, bottom: 6, right: 9)
        view.pageShadowsEnabled = true
        view.minScaleFactor = 0.1
        view.maxScaleFactor = 12
        view.document = pdf
        view.autoScales = true
        pdf.delegate = self
        let state = defaults.dictionary(forKey: settingsKey) ?? [:]
        if let numbers = state["bookmarks"] as? [Int] {
            for n in numbers where n >= 0 && n < pdf.pageCount { bookmarks.insert(n) }
        }
        if let page = state["page"] as? Int, page >= 0, page < pdf.pageCount {
            lastPosition = ReadingPosition(index: page, point: nil)
        }
    }

    func remember(_ defaults: UserDefaults) {
        defaults.set(["page": index, "bookmarks": Array(bookmarks)], forKey: settingsKey)
    }

    struct ReadingPosition {
        let index: Int
        let point: NSPoint?
    }

    func position() -> ReadingPosition {
        guard let page = view.currentPage, view.window != nil else {
            return lastPosition ?? ReadingPosition(index: index, point: nil)
        }
        let center = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
        return ReadingPosition(index: index, point: view.convert(center, to: page))
    }

    func restore(_ p: ReadingPosition) {
        guard let page = pdf.page(at: p.index) else { return }
        view.layoutSubtreeIfNeeded()
        if let point = p.point, let document = view.documentView,
           let scroll = document.enclosingScrollView {
            if view.currentPage !== page { view.go(to: page) }
            let location = document.convert(view.convert(point, from: page), from: view)
            let clip = scroll.contentView
            let proposed = NSRect(x: location.x - clip.bounds.width / 2,
                                  y: location.y - clip.bounds.height / 2,
                                  width: clip.bounds.width, height: clip.bounds.height)
            clip.scroll(to: clip.constrainBoundsRect(proposed).origin)
            scroll.reflectScrolledClipView(clip)
        } else { view.go(to: page) }
    }

    func move(_ index: Int) {
        guard let page = pdf.page(at: index) else { return }
        view.go(to: page)
    }

    func find(_ string: String) {
        if pdf.isFinding { pdf.cancelFindString() }
        query = string
        matches.removeAll()
        match = -1
        view.highlightedSelections = []
        view.clearSelection()
        if !string.isEmpty { pdf.beginFindString(string, withOptions: [.caseInsensitive, .diacriticInsensitive]) }
        refreshSearch?()
    }

    func didMatchString(_ instance: PDFSelection) {
        guard !query.isEmpty, let value = instance.string,
              value.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil else { return }
        matches.append(instance)
        if match == -1 { focusMatch(0) }
        if matches.count <= 6 || matches.count % 48 == 0 { refreshSearch?() }
    }

    func documentDidEndDocumentFind(_ notification: Notification) { refreshSearch?() }

    func focusMatch(_ number: Int) {
        guard !matches.isEmpty else { return }
        match = (number + matches.count) % matches.count
        let result = matches[match]
        view.setCurrentSelection(result, animate: false)
        view.go(to: result)
        refreshSearch?()
    }

    func edit(_ apply: @escaping () -> Void, _ revert: @escaping () -> Void) {
        let change = Change(apply: apply, revert: revert, before: revision)
        redo.removeAll()
        undo.append(change)
        apply()
        revision = change.after
        updateDrawing()
    }

    func reverse(redo forward: Bool) {
        if forward, let change = redo.popLast() {
            change.apply()
            revision = change.after
            undo.append(change)
        } else if !forward, let change = undo.popLast() {
            change.revert()
            revision = change.before
            redo.append(change)
        } else { NSSound.beep(); return }
        updateDrawing()
    }

    func updateDrawing() {
        view.layoutDocumentView()
        view.documentView?.needsDisplay = true
        view.needsDisplay = true
        refresh?()
    }

    func markup(_ kind: Mark) -> Bool {
        guard editable, let selection = view.currentSelection,
              !(selection.string ?? "").isEmpty else { return false }
        var entries = [(PDFPage, PDFAnnotation)]()
        let type: PDFAnnotationSubtype = kind == .underline ? .underline : kind == .strike ? .strikeOut : .highlight
        for line in selection.selectionsByLine() {
            for page in line.pages {
                let box = line.bounds(for: page)
                guard !box.isEmpty else { continue }
                let annotation = PDFAnnotation(bounds: box, forType: type, withProperties: nil)
                annotation.color = color
                annotation.contents = line.string
                entries.append((page, annotation))
            }
        }
        guard !entries.isEmpty else { return false }
        edit({ entries.forEach { $0.0.addAnnotation($0.1) } },
             { entries.forEach { $0.0.removeAnnotation($0.1) } })
        view.clearSelection()
        return true
    }

    func write(to destination: URL) throws {
        if destination == url && fileStamp(url) != modified {
            throw ReaderError("The file changed in another app. Use Export to save a separate copy.")
        }
        guard !pdf.isLocked, let data = pdf.dataRepresentation(),
              let check = PDFDocument(data: data), check.pageCount == pdf.pageCount else {
            throw ReaderError("Could not verify the edited PDF. The original was left intact.")
        }
        if pdf.isEncrypted && destination == url {
            throw ReaderError("Use Export to save a copy of a protected document.")
        }
        try data.write(to: destination, options: .atomic)
        if destination == url { modified = fileStamp(url); saved = revision; refresh?() }
    }
}

struct ReaderError: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
