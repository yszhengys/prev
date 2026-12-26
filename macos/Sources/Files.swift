import AppKit
import PDFKit
import UniformTypeIdentifiers

extension Reader {
    @objc func choose() {
        if let panel = panel { panel.makeKeyAndOrderFront(nil); return }
        show()
        let open = NSOpenPanel()
        open.canChooseDirectories = false
        open.allowsMultipleSelection = true
        open.allowedContentTypes = [.pdf, .image, .plainText, UTType(filenameExtension: "md") ?? .text]
        open.prompt = "Open"
        panel = open
        open.beginSheetModal(for: window) { [weak self] response in
            self?.panel = nil
            if response == .OK { self?.open(open.urls) }
        }
    }

    func open(_ urls: [URL]) {
        var other = [URL]()
        var target: ReaderTab?
        for raw in urls where raw.isFileURL {
            let url = raw.standardizedFileURL.resolvingSymlinksInPath()
            if let existing = tabs.first(where: { $0.url == url }) { target = existing; continue }
            let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType
            guard url.pathExtension.lowercased() == "pdf" || type?.conforms(to: .pdf) == true else {
                other.append(url)
                continue
            }
            guard let pdf = PDFDocument(url: url) else {
                showError(ReaderError("The PDF “\(url.lastPathComponent)” could not be opened."))
                continue
            }
            if pdf.isLocked {
                let alert = NSAlert()
                alert.messageText = "Unlock “\(url.lastPathComponent)”"
                let secure = NSSecureTextField(frame: NSRect(x: 0,y: 0,width: 275,height: 24))
                secure.placeholderString = "Password"
                alert.accessoryView = secure
                alert.window.initialFirstResponder = secure
                alert.addButton(withTitle: "Unlock")
                alert.addButton(withTitle: "Cancel")
                while pdf.isLocked && alert.runModal() == .alertFirstButtonReturn {
                    if pdf.unlock(withPassword: secure.stringValue) { break }
                    secure.stringValue = ""
                    alert.informativeText = "The password was incorrect. Please try again."
                }
                if pdf.isLocked { continue }
            }
            guard pdf.pageCount > 0 else { showError(ReaderError("The document contains no pages.")); continue }
            let tab = makeTab(url, pdf)
            tabs.append(tab)
            target = tab
            if !inTest { NSDocumentController.shared.noteNewRecentDocumentURL(url) }
        }
        if let target = target { select(target); show() }
        if !other.isEmpty { openWithTools(other) }
    }

    func makeTab(_ url: URL, _ pdf: PDFDocument) -> ReaderTab {
        let t = ReaderTab(url: url, pdf: pdf, frame: documentArea.bounds, defaults: defaults)
        t.canvas.tab = t
        t.canvas.finish = { [weak self, weak t] in
            guard let self = self, self.current === t else { return }
            self.setTool(.select)
        }
        t.refresh = { [weak self, weak t] in
            guard let self = self, self.current === t else { return }
            self.updateTitle()
            self.strip.list.needsDisplay = true
            if t?.sidebar == .notes { self.refreshSidebar() }
        }
        t.refreshSearch = { [weak self, weak t] in
            guard let self = self, self.current === t else { return }
            self.refreshFind()
            if t?.sidebar == .results { self.refreshSidebar() }
        }
        return t
    }

    func select(_ tab: ReaderTab) {
        guard tabs.contains(where: { $0 === tab }) else { return }
        if current === tab {
            layoutWindow()
            updateStrip()
            window.makeFirstResponder(tab.view)
            return
        }
        detach()
        current = tab
        adjusting = true
        layoutWindow()
        tab.view.frame = documentArea.bounds
        documentArea.addSubview(tab.view)
        tab.canvas.frame = documentArea.bounds
        tab.canvas.autoresizingMask = [.width,.height]
        documentArea.addSubview(tab.canvas)
        if !tab.attached {
            tab.attached = true
            tab.view.autoScales = true
        }
        search.searchField.stringValue = tab.query
        refreshAll()
        if let position = tab.lastPosition { tab.restore(position) }
        adjusting = false
        updateTitle()
        window.makeFirstResponder(tab.view)
    }

    func detach() {
        pendingSearch?.cancel()
        guard let t = current else { return }
        if search.searchField.stringValue != t.query && !search.searchField.stringValue.isEmpty {
            t.find(search.searchField.stringValue)
        }
        t.lastPosition = t.position()
        t.remember(defaults)
        thumbnails.pdfView = nil
        t.canvas.removeFromSuperview()
        t.view.removeFromSuperview()
        current = nil
        search.searchField.stringValue = ""
    }

    func cycle(_ direction: Int) {
        guard let t = current, let i = tabs.firstIndex(where: { $0 === t }) else { return }
        select(tabs[(i + direction + tabs.count) % tabs.count])
    }

    func moveTab(_ from: Int, _ to: Int) {
        guard tabs.indices.contains(from), tabs.indices.contains(to), from != to else { return }
        tabs.insert(tabs.remove(at: from), at: to)
        updateStrip()
    }

    func setPosition(left newValue: Bool) {
        let anchor = current?.position()
        left = newValue
        defaults.set(left, forKey: "leftTabs")
        strip.reset()
        strip.layer?.shadowOpacity = 0
        layoutWindow()
        updateStrip()
        if let anchor = anchor { current?.restore(anchor) }
    }

    @discardableResult func save(_ t: ReaderTab, copy: Bool = false) -> Bool {
        var destination = t.url
        if copy {
            let target = NSSavePanel()
            target.allowedContentTypes = [.pdf]
            target.nameFieldStringValue = t.url.deletingPathExtension().lastPathComponent + " copy.pdf"
            target.title = "Export as PDF"
            if t.pdf.isEncrypted { target.message = "The exported copy may not be password protected." }
            guard target.runModal() == .OK, let url = target.url else { return false }
            destination = url
        }
        do { try t.write(to: destination); return true }
        catch { showError(error); return false }
    }

    func confirmClose(_ t: ReaderTab) -> Bool {
        if !t.dirty { return true }
        select(t)
        let alert = NSAlert()
        alert.messageText = "Save changes to “\(t.name)”?"
        alert.informativeText = "Your edits will be lost if you close this tab without saving."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "Don't Save")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return save(t)
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    @discardableResult func close(_ t: ReaderTab, confirm: Bool = true) -> Bool {
        guard let i = tabs.firstIndex(where: { $0 === t }), !confirm || confirmClose(t) else { return false }
        let old = current?.position()
        let active = t === current
        if active { detach() }
        t.pdf.cancelFindString()
        t.pdf.delegate = nil
        t.refresh = nil
        t.refreshSearch = nil
        tabWillClose(t)
        tabs.remove(at: i)
        strip.list.previews[t.url] = nil
        if active && !tabs.isEmpty { select(tabs[min(i,tabs.count-1)]) }
        else {
            refreshAll()
            if let old = old { current?.restore(old) }
        }
        return true
    }

    func tabWillClose(_ t: ReaderTab) {
        if t.sidebar != .hidden && t.sidebar != .results { t.lastSidebar = t.sidebar }
        if tabs.count <= 1 { strip.reset(); info?.orderOut(nil) }
    }

    func closeAll() -> Bool {
        for t in tabs where t.dirty {
            if !confirmClose(t) { return false }
        }
        detach()
        for t in tabs { t.pdf.cancelFindString(); t.pdf.delegate = nil }
        tabs.removeAll()
        strip.list.previews.removeAll()
        strip.reset()
        refreshAll()
        return true
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { closeAll() }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        closeAll() ? .terminateNow : .terminateCancel
    }
    func windowDidResignKey(_ notification: Notification) { strip.hover(false) }

    func showError(_ error: Error) {
        if inTest { print("FAIL \(error.localizedDescription)"); return }
        NSAlert(error: error).runModal()
    }
    func openWithTools(_ urls: [URL]) {
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Prev Tools.app")
        let options = NSWorkspace.OpenConfiguration()
        options.activates = true
        NSWorkspace.shared.open(urls, withApplicationAt: helper, configuration: options) { [weak self] _, error in
            if let error = error { DispatchQueue.main.async { self?.showError(error) } }
        }
    }
}
