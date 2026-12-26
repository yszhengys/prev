import AppKit
import PDFKit

enum Command: String, CaseIterable {
    case open, closeTab, closeOthers, closeWindow, save, export, printDoc, finder, tools, share
    case undo, redo, find, findNext, findPrevious, useSelection
    case hidden, thumbnails, outline, notes, bookmarks
    case continuous, single, spread, spreadScroll, zoomIn, zoomOut, actual, fit
    case top, left, alwaysShow, nextTab, previousTab
    case first, previous, next, last, page, back, forward, bookmark
    case highlight, underline, strike, markup, rotateLeft, rotateRight, inspector
    var tag: Int { Self.allCases.firstIndex(of: self)! + 100 }
    static func from(_ tag: Int) -> Command? { allCases.indices.contains(tag - 100) ? allCases[tag - 100] : nil }
}

extension Reader: NSMenuDelegate {
    @discardableResult
    func add(_ menu: NSMenu, _ title: String, _ command: Command, _ key: String = "",
             _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: #selector(self.command(_:)), keyEquivalent: key)
        item.keyEquivalentModifierMask = mods
        item.tag = command.tag
        item.target = self
        return item
    }
    func submenu(_ parent: NSMenu, _ title: String) -> NSMenu {
        let item = parent.addItem(withTitle: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        item.submenu = menu
        return menu
    }
    func sidebarMenu(_ target: NSMenu = NSMenu()) -> NSMenu {
        let mods: NSEvent.ModifierFlags = [.command,.option]
        add(target,"Hide Sidebar",.hidden,"1",mods)
        add(target,"Thumbnails",.thumbnails,"2",mods)
        add(target,"Table of Contents",.outline,"3",mods)
        add(target,"Highlights and Notes",.notes,"4",mods)
        add(target,"Bookmarks",.bookmarks,"5",mods)
        target.addItem(.separator())
        add(target,"Continuous Scroll",.continuous,"1")
        add(target,"Single Page",.single,"2")
        add(target,"Two Pages",.spread,"3")
        add(target,"Two Pages Continuous",.spreadScroll)
        return target
    }
    func positions(_ menu: NSMenu) {
        let sub = submenu(menu,"Tab Position")
        add(sub,"Top",.top)
        add(sub,"Left",.left)
        add(menu,"Always Show Tab Bar",.alwaysShow)
    }
    func installMenus() {
        let main = NSMenu()
        func system(_ item: NSMenu, _ title: String, _ selector: Selector, _ key: String = "",
                    _ modifiers: NSEvent.ModifierFlags = .command) {
            let entry = item.addItem(withTitle: title, action: selector, keyEquivalent: key)
            entry.keyEquivalentModifierMask = modifiers
        }
        let app = submenu(main,"Prev Tabs")
        system(app,"About Prev Tabs",#selector(NSApplication.orderFrontStandardAboutPanel(_:)))
        app.addItem(.separator())
        NSApp.servicesMenu = submenu(app,"Services")
        app.addItem(.separator())
        system(app,"Hide Prev Tabs",#selector(NSApplication.hide(_:)),"h")
        system(app,"Hide Others",#selector(NSApplication.hideOtherApplications(_:)),"h",[.command,.option])
        system(app,"Show All",#selector(NSApplication.unhideAllApplications(_:)))
        app.addItem(.separator())
        system(app,"Quit Prev Tabs",#selector(NSApplication.terminate(_:)),"q")
        let file = submenu(main,"File")
        add(file,"Open…",.open,"o")
        add(file,"Open in New Tab…",.open,"t")
        let recent = submenu(file,"Open Recent")
        recent.delegate = self
        file.addItem(.separator())
        add(file,"Close Tab",.closeTab,"w")
        add(file,"Close Window",.closeWindow,"w",[.command,.shift])
        file.addItem(.separator())
        add(file,"Save",.save,"s")
        add(file,"Export as PDF…",.export,"s",[.command,.shift])
        add(file,"Share…",.share)
        add(file,"Show in Finder",.finder)
        add(file,"Open in Prev Tools",.tools)
        file.addItem(.separator())
        add(file,"Print…",.printDoc,"p")
        let edit = submenu(main,"Edit")
        add(edit,"Undo",.undo,"z")
        add(edit,"Redo",.redo,"z",[.command,.shift])
        edit.addItem(.separator())
        system(edit,"Cut",#selector(NSText.cut(_:)),"x")
        system(edit,"Copy",#selector(NSText.copy(_:)),"c")
        system(edit,"Paste",#selector(NSText.paste(_:)),"v")
        system(edit,"Select All",#selector(NSText.selectAll(_:)),"a")
        let find = submenu(edit,"Find")
        add(find,"Find…",.find,"f")
        add(find,"Find Next",.findNext,"g")
        add(find,"Find Previous",.findPrevious,"g",[.command,.shift])
        add(find,"Use Selection for Find",.useSelection,"e")
        let view = sidebarMenu(submenu(main,"View"))
        view.addItem(.separator())
        add(view,"Actual Size",.actual,"0")
        add(view,"Zoom to Fit",.fit,"9")
        add(view,"Zoom In",.zoomIn,"+")
        add(view,"Zoom Out",.zoomOut,"-")
        view.addItem(.separator())
        positions(view)
        view.addItem(.separator())
        add(view,"Show Markup Toolbar",.markup,"a",[.command,.shift])
        system(view,"Customize Toolbar…",#selector(NSWindow.runToolbarCustomizationPalette(_:)))
        system(view,"Enter Full Screen",#selector(NSWindow.toggleFullScreen(_:)),"f",[.control,.command])
        let go = submenu(main,"Go")
        add(go,"Back",.back,"[")
        add(go,"Forward",.forward,"]")
        go.addItem(.separator())
        add(go,"Previous Page",.previous,String(UnicodeScalar(NSUpArrowFunctionKey)!))
        add(go,"Next Page",.next,String(UnicodeScalar(NSDownArrowFunctionKey)!))
        add(go,"First Page",.first)
        add(go,"Last Page",.last)
        add(go,"Go to Page…",.page,"g",[.command,.option])
        go.addItem(.separator())
        add(go,"Add Bookmark",.bookmark,"d")
        let tools = submenu(main,"Tools")
        add(tools,"Show Inspector",.inspector,"i")
        tools.addItem(.separator())
        add(tools,"Highlight",.highlight,"h",[.command,.control])
        add(tools,"Underline",.underline,"u")
        add(tools,"Strikethrough",.strike)
        tools.addItem(.separator())
        add(tools,"Rotate Left",.rotateLeft,"l")
        add(tools,"Rotate Right",.rotateRight,"r")
        let windows = submenu(main,"Window")
        system(windows,"Minimize",#selector(NSWindow.performMiniaturize(_:)),"m")
        system(windows,"Zoom",#selector(NSWindow.performZoom(_:)))
        windows.addItem(.separator())
        add(windows,"Show Previous Tab",.previousTab,"{")
        add(windows,"Show Next Tab",.nextTab,"}")
        add(windows,"Close Other Tabs",.closeOthers)
        windows.addItem(.separator())
        system(windows,"Bring All to Front",#selector(NSApplication.arrangeInFront(_:)))
        NSApp.windowsMenu = windows
        NSApp.mainMenu = main
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let urls = NSDocumentController.shared.recentDocumentURLs
        for url in urls {
            let item = menu.addItem(withTitle: url.lastPathComponent, action: #selector(openRecent),keyEquivalent:"")
            item.representedObject = url
            item.target = self
            item.toolTip = url.path
        }
        if !urls.isEmpty { menu.addItem(.separator()) }
        let clear = menu.addItem(withTitle: "Clear Menu",action: #selector(clearRecent),keyEquivalent:"")
        clear.target = self
    }
    @objc func openRecent(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { open([url]) }
    }
    @objc func clearRecent() { NSDocumentController.shared.clearRecentDocuments(nil) }

    func tabMenu(_ t: ReaderTab, event: NSEvent, view: NSView) {
        let menu = NSMenu()
        contextTab = t
        defer { contextTab = nil }
        add(menu,"Open in New Tab…",.open)
        add(menu,"Show in Finder",.finder)
        menu.addItem(.separator())
        positions(menu)
        menu.addItem(.separator())
        add(menu,"Close Tab",.closeTab)
        add(menu,"Close Other Tabs",.closeOthers)
        NSMenu.popUpContextMenu(menu,with: event,for: view)
    }
    var palette: [(String, NSColor)] {
        [("Yellow",.systemYellow),("Green",.systemGreen),("Blue",.systemBlue),("Pink",.systemPink),
         ("Purple",.systemPurple),("Orange",.systemOrange),("Red",.systemRed),("Black",.black)]
    }
    func colors() -> NSMenu {
        let menu = NSMenu()
        for (i,entry) in palette.enumerated() {
            let item = menu.addItem(withTitle: entry.0,action:#selector(setColor),keyEquivalent:"")
            item.target = self
            item.tag = i
            item.image = NSImage(size: NSSize(width: 15,height: 15),flipped:false) { r in
                entry.1.setFill()
                NSBezierPath(ovalIn: r.insetBy(dx:1,dy:1)).fill()
                return true
            }
        }
        menu.addItem(.separator())
        add(menu,"Underline",.underline)
        add(menu,"Strikethrough",.strike)
        return menu
    }
    @objc func setColor(_ sender: NSMenuItem) {
        current?.color = palette[sender.tag].1
        if current?.view.currentSelection != nil { _ = current?.markup(.highlight) }
        refreshTools()
    }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(setColor) {
            item.state = current?.color == palette[item.tag].1 ? .on : .off
            return current?.editable == true
        }
        guard let action = Command.from(item.tag) else { return true }
        let t = contextTab ?? current
        func tick(_ condition: Bool) { item.state = condition ? .on : .off }
        switch action {
        case .left: tick(left); return true
        case .top: tick(!left); return true
        case .alwaysShow: tick(alwaysShow); return !left
        case .closeWindow, .open, .closeTab: return true
        case .closeOthers, .nextTab, .previousTab: return tabs.count > 1
        case .hidden: tick(t?.sidebar == .hidden)
        case .thumbnails: tick(t?.sidebar == .thumbnails)
        case .outline: tick(t?.sidebar == .outline)
        case .notes: tick(t?.sidebar == .notes)
        case .bookmarks: tick(t?.sidebar == .bookmarks)
        case .continuous: tick(t?.view.displayMode == .singlePageContinuous)
        case .single: tick(t?.view.displayMode == .singlePage)
        case .spread: tick(t?.view.displayMode == .twoUp)
        case .spreadScroll: tick(t?.view.displayMode == .twoUpContinuous)
        case .fit: tick(t?.view.autoScales == true)
        case .save: return t?.dirty == true
        case .undo: return fieldUndo()?.canUndo ?? (t?.undo.isEmpty == false)
        case .redo: return fieldUndo()?.canRedo ?? (t?.redo.isEmpty == false)
        case .markup: item.title = (t?.showsMarkup == true ? "Hide" : "Show") + " Markup Toolbar"
        case .bookmark: item.title = t?.bookmarks.contains(t?.index ?? -1) == true ? "Remove Bookmark" : "Add Bookmark"
        case .highlight, .underline, .strike: return t?.editable == true
        case .rotateLeft, .rotateRight: return t?.pdf.allowsDocumentChanges == true
        case .back: return t?.view.canGoBack == true
        case .forward: return t?.view.canGoForward == true
        case .printDoc: return t?.pdf.allowsPrinting == true
        case .useSelection: return !(t?.view.currentSelection?.string?.isEmpty ?? true)
        default: break
        }
        return t != nil
    }
    func fieldUndo() -> UndoManager? {
        (window.firstResponder as? NSTextView)?.undoManager
    }
    @objc func command(_ sender: AnyObject) {
        let tag = (sender as? NSMenuItem)?.tag ?? (sender as? NSToolbarItem)?.tag ?? 0
        if let action = Command.from(tag) { perform(action) }
    }
    func perform(_ action: Command) {
        let target = contextTab ?? current
        switch action {
        case .open: choose()
        case .closeWindow: window.performClose(nil)
        case .closeTab: if let t = target { close(t) } else { window.performClose(nil) }
        case .closeOthers:
            if let selected = target {
                for t in tabs where t !== selected { if !close(t) { return } }
                select(selected)
            }
        case .finder: if let t = target { NSWorkspace.shared.activateFileViewerSelecting([t.url]) }
        case .top, .left: setPosition(left: action == .left)
        case .alwaysShow: alwaysShow.toggle(); defaults.set(alwaysShow, forKey:"alwaysShowTabBar"); layoutWindow(); updateStrip()
        case .nextTab, .previousTab: cycle(action == .nextTab ? 1 : -1)
        default:
            guard let t = current else { return }
            documentAction(action, t)
        }
    }
    func documentAction(_ action: Command, _ t: ReaderTab) {
        switch action {
        case .save, .export: save(t, copy: action == .export)
        case .tools:
            guard !t.dirty || save(t) else { return }
            openWithTools([t.url])
        case .share:
            guard !t.dirty || save(t) else { return }
            picker = NSSharingServicePicker(items: [t.url])
            picker?.show(relativeTo: NSRect(x: documentArea.bounds.width-180,y: 2,width: 36,height: 12),
                         of: documentArea,preferredEdge:.maxY)
        case .printDoc:
            t.pdf.printOperation(for: NSPrintInfo.shared,scalingMode:.pageScaleToFit,autoRotate:true)?.runModal(
                for: window, delegate: nil, didRun: nil, contextInfo: nil)
        case .undo, .redo:
            if let manager = fieldUndo() { if action == .undo { manager.undo() } else { manager.redo() } }
            else { t.reverse(redo: action == .redo) }
        case .find, .useSelection:
            if !toolbar.items.contains(where: { $0.itemIdentifier == .findPDF }) {
                toolbar.insertItem(withItemIdentifier:.findPDF,at:toolbar.items.count)
            }
            if action == .useSelection, let s = t.view.currentSelection?.string {
                search.searchField.stringValue = s
                commitSearch(next:false)
            }
            search.beginSearchInteraction()
            window.makeFirstResponder(search.searchField)
            search.searchField.selectText(nil)
        case .findNext: findNext()
        case .findPrevious: findPrevious()
        case .hidden: setSidebar(.hidden)
        case .thumbnails: setSidebar(.thumbnails)
        case .outline: setSidebar(.outline)
        case .notes: setSidebar(.notes)
        case .bookmarks: setSidebar(.bookmarks)
        case .continuous, .single, .spread, .spreadScroll:
            let page = t.index
            t.view.displayMode = action == .single ? .singlePage : action == .spread ? .twoUp :
                                 action == .spreadScroll ? .twoUpContinuous : .singlePageContinuous
            t.move(page)
        case .zoomIn, .zoomOut, .fit, .actual: adjustZoom(action)
        case .first: t.move(0)
        case .last: t.move(t.pdf.pageCount-1)
        case .previous: t.view.goToPreviousPage(nil)
        case .next: t.view.goToNextPage(nil)
        case .back: t.view.goBack(nil)
        case .forward: t.view.goForward(nil)
        case .page: goToPage(t)
        case .bookmark:
            if t.bookmarks.contains(t.index) { t.bookmarks.remove(t.index) } else { t.bookmarks.insert(t.index) }
            t.remember(defaults)
            if t.sidebar == .bookmarks { refreshSidebar() }
        case .highlight: setTool(.highlight)
        case .underline: setTool(.underline)
        case .strike: setTool(.strike)
        case .markup:
            let pos = t.position()
            t.showsMarkup.toggle()
            if !t.showsMarkup { setTool(.select) }
            layoutPaper()
            t.restore(pos)
        case .rotateLeft, .rotateRight:
            guard t.pdf.allowsDocumentChanges, let page = t.view.currentPage else { return }
            let old = page.rotation
            let new = (old + (action == .rotateLeft ? 270 : 90)) % 360
            t.edit({ page.rotation = new }, { page.rotation = old })
        case .inspector: inspector(t)
        default: break
        }
    }
    func goToPage(_ t: ReaderTab) {
        let alert = NSAlert()
        alert.messageText = "Go to Page"
        alert.informativeText = "Enter a page from 1 to \(t.pdf.pageCount)."
        let input = NSTextField(frame: NSRect(x:0,y:0,width:250,height:24))
        input.integerValue = t.index + 1
        alert.accessoryView = input
        alert.window.initialFirstResponder = input
        alert.addButton(withTitle:"Go")
        alert.addButton(withTitle:"Cancel")
        while alert.runModal() == .alertFirstButtonReturn {
            if (1...t.pdf.pageCount).contains(input.integerValue) {
                t.move(input.integerValue-1)
                return
            }
            NSSound.beep()
        }
    }
    func inspector(_ t: ReaderTab) {
        let alert = NSAlert()
        alert.messageText = t.name
        let size = (try? t.url.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0
        let box = t.view.currentPage?.bounds(for: .cropBox) ?? .zero
        let bytes = ByteCountFormatter.string(fromByteCount: Int64(size),countStyle:.file)
        alert.informativeText = ["PDF \(t.pdf.majorVersion).\(t.pdf.minorVersion)  ·  \(bytes)",
            "\(t.pdf.pageCount) pages", "\(Int(box.width)) × \(Int(box.height)) pt",
            t.pdf.isEncrypted ? "Encrypted" : "Not encrypted", t.url.deletingLastPathComponent().path].joined(separator:"\n\n")
        alert.addButton(withTitle:"Done")
        alert.addButton(withTitle:"Show in Finder")
        if alert.runModal() == .alertSecondButtonReturn { perform(.finder) }
    }
}
