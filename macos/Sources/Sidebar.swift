import AppKit
import PDFKit

struct SideRow {
    let label: String
    let detail: String
    let level: Int
    let visit: () -> Void
}

extension Reader {
    func installSidebar() {
        pane.view.addSubview(sidebarContainer)
        sidebarContainer.material = .sidebar
        sidebarContainer.blendingMode = .withinWindow
        sidebarContainer.state = .followsWindowActiveState
        sidebarContainer.autoresizingMask = [.width, .height]
        sidebarContainer.addSubview(thumbnails)
        thumbnails.backgroundColor = .clear
        thumbnails.thumbnailSize = NSSize(width: 164, height: 202)
        thumbnails.allowsDragging = false
        thumbnails.allowsMultipleSelection = false
        thumbnails.labelFont = .systemFont(ofSize: 11)
        sidebarList.headerView = nil
        sidebarList.addTableColumn(NSTableColumn(identifier: .init("entry")))
        sidebarList.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        sidebarList.delegate = self
        sidebarList.dataSource = self
        sidebarList.rowHeight = 42
        sidebarList.backgroundColor = .clear
        sidebarList.style = .sourceList
        sidebarList.target = self
        sidebarList.action = #selector(jumpToRow)
        sidebarScroll.hasVerticalScroller = true
        sidebarScroll.drawsBackground = false
        sidebarScroll.documentView = sidebarList
        sidebarContainer.addSubview(sidebarScroll)
        sidebarCaption.textColor = .secondaryLabelColor
        sidebarCaption.font = .systemFont(ofSize: 12, weight: .semibold)
        sidebarContainer.addSubview(sidebarCaption)
    }
    // Only use a native item index when the collection has exactly one
    // item per PDF page. Other layouts retain normal PDFKit navigation.
    func thumbnailIndex(at location: NSPoint, in tab: ReaderTab) -> Int? {
        guard let host = thumbnails.superview, thumbnails.pdfView === tab.view else { return nil }
        var node = thumbnails.hitTest(host.convert(location, from: nil))
        while let view = node, view !== thumbnails {
            let point = view.convert(location, from: nil)
            if let grid = view as? NSCollectionView, grid.numberOfSections == 1,
               grid.numberOfItems(inSection: 0) == tab.pdf.pageCount,
               let item = grid.indexPathForItem(at: point) {
                return item.item
            }
            if let list = view as? NSTableView, list.numberOfRows == tab.pdf.pageCount {
                let row = list.row(at: point)
                if row >= 0 { return row }
            }
            node = view.superview
        }
        return nil
    }
    func layoutSidebar() {
        guard showingSidebar else { return }
        let bounds = sidebarContainer.bounds
        thumbnails.frame = bounds
        let width = max(85, bounds.width - 39)
        let size = NSSize(width: width, height: floor(width*1.37))
        if abs(thumbnails.thumbnailSize.width - width) > 1 { thumbnails.thumbnailSize = size }
        sidebarCaption.frame = NSRect(x: 15, y: max(0, bounds.height - 30), width: max(1,bounds.width-24), height: 20)
        sidebarScroll.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(1,bounds.height - 35))
        sidebarList.tableColumns.first?.width = max(1, bounds.width - 26)
    }
    func refreshSidebar() {
        rows.removeAll()
        guard let t = current, t.sidebar != .hidden else {
            thumbnails.pdfView = nil
            sidebarList.reloadData()
            return
        }
        let thumbs = t.sidebar == .thumbnails
        if thumbs {
            if thumbnails.pdfView !== t.view {
                thumbnails.pdfView = t.view
                // Reattaching an existing PDFView does not change its page, so
                // PDFKit otherwise leaves the thumbnail list at the beginning.
                DispatchQueue.main.async { [weak self, weak t] in
                    guard let self = self, let t = t, self.current === t,
                          self.thumbnails.pdfView === t.view, let page = t.view.currentPage,
                          self.thumbnails.selectedPages?.first !== page else { return }
                    self.thumbnails.layoutSubtreeIfNeeded()
                    NotificationCenter.default.post(name: .PDFViewPageChanged, object: t.view)
                }
            }
        } else { thumbnails.pdfView = nil }
        thumbnails.isHidden = !thumbs
        sidebarCaption.isHidden = thumbs
        sidebarScroll.isHidden = thumbs
        func append(_ text: String, _ detail: String, _ level: Int = 0, _ action: @escaping () -> Void) {
            rows.append(SideRow(label: text, detail: detail, level: level, visit: action))
        }
        switch t.sidebar {
        case .outline:
            sidebarCaption.stringValue = "Table of Contents"
            func add(_ parent: PDFOutline, depth: Int) {
                guard depth < 32, rows.count < 30000 else { return }
                for i in 0..<parent.numberOfChildren {
                    guard let item = parent.child(at: i) else { continue }
                    let dest = item.destination ?? (item.action as? PDFActionGoTo)?.destination
                    let num = dest?.page.map { "Page \(t.pdf.index(for: $0)+1)" } ?? ""
                    append(item.label ?? "Section", num, depth) { [weak t] in
                        if let dest = dest { t?.view.go(to: dest) }
                    }
                    add(item, depth: depth + 1)
                }
            }
            if let root = t.pdf.outlineRoot { add(root, depth: 0) }
            if rows.isEmpty { append("No table of contents", "") {} }
        case .bookmarks:
            sidebarCaption.stringValue = "Bookmarks"
            for i in t.bookmarks {
                let label = t.pdf.page(at: i)?.string?.split(separator: "\n").first.map(String.init) ?? "Bookmark"
                append(label, "Page \(i+1)") { [weak t] in t?.move(i) }
            }
            if rows.isEmpty { append("No bookmarks", "Press ⌘D to add one.") {} }
        case .notes:
            sidebarCaption.stringValue = "Highlights and Notes"
            for i in 0..<t.pdf.pageCount {
                guard let page = t.pdf.page(at: i) else { continue }
                for annotation in page.annotations where !["Link", "Widget"].contains(annotation.type ?? "") {
                    let text = annotation.contents?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    append(text.isEmpty ? (annotation.type ?? "Note") : text, "Page \(i+1)") { [weak t] in
                        t?.view.go(to: annotation.bounds.insetBy(dx: -8, dy: -8), on: page)
                    }
                }
            }
            if rows.isEmpty { append("No annotations", "") {} }
        case .results:
            sidebarCaption.stringValue = "Search Results"
            for (i, result) in t.matches.enumerated() {
                guard let page = result.pages.first else { continue }
                let context = result.copy() as? PDFSelection
                context?.extendForLineBoundaries()
                let line = context?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
                append(line ?? t.query, "Page \(t.pdf.index(for: page)+1)") { [weak t] in t?.focusMatch(i) }
            }
            if rows.isEmpty { append(t.pdf.isFinding ? "Searching…" : "No matches", "") {} }
        default: break
        }
        sidebarList.reloadData()
        if t.sidebar == .results, t.match >= 0, t.match < rows.count {
            sidebarList.selectRowIndexes(IndexSet(integer: t.match), byExtendingSelection: false)
            sidebarList.scrollRowToVisible(t.match)
        }
        layoutSidebar()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        let entry = rows[row]
        let cell = NSTableCellView()
        cell.frame = NSRect(x: 0, y: 0, width: tableColumn?.width ?? 160, height: 42)
        let dx = CGFloat(min(entry.level,5))*10+4
        func add(_ value: String, y: CGFloat, detail: Bool) {
            let field = NSTextField(labelWithString: value)
            field.frame = NSRect(x: dx, y: y, width: max(22, cell.frame.width-dx-4), height: 17)
            field.lineBreakMode = .byTruncatingTail
            field.autoresizingMask = .width
            field.font = .systemFont(ofSize: detail ? 11 : 12, weight: detail ? .regular : .medium)
            field.textColor = detail ? .secondaryLabelColor : .labelColor
            cell.addSubview(field)
            if !detail { cell.textField = field }
        }
        add(entry.label, y: entry.detail.isEmpty ? 12 : 21, detail: false)
        add(entry.detail, y: 3, detail: true)
        cell.toolTip = entry.label
        return cell
    }
    @objc func jumpToRow() {
        let index = sidebarList.clickedRow
        guard rows.indices.contains(index) else { return }
        rows[index].visit()
        if overlay { setSidebar(.hidden) }
    }
    @objc func toggleSidebar() {
        guard let t = current else { return }
        setSidebar(showingSidebar ? .hidden : t.lastSidebar)
    }
    func setSidebar(_ mode: Sidebar) {
        guard let t = current else { return }
        let pos = t.position()
        t.sidebar = mode
        if mode != .hidden && mode != .results { t.lastSidebar = mode }
        if mode == .thumbnails || mode == .hidden { defaults.set(mode == .thumbnails, forKey: "showThumbnails") }
        layoutWindow()
        refreshSidebar()
        t.restore(pos)
        refreshTools()
    }
}
