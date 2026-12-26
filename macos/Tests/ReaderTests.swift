import AppKit
import PDFKit

private func check(_ ok: @autoclosure () -> Bool, _ label: String) {
    if !ok() {
        print("FAIL " + label)
        fflush(stdout)
        exit(1)
    }
    print("PASS " + label)
    fflush(stdout)
}

private func wait(_ seconds: TimeInterval) {
    let deadline = Date(timeIntervalSinceNow: seconds)
    while Date() < deadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03)) }
}

private func fixture(_ url: URL, title: String, hue: CGFloat) {
    var bounds = CGRect(x: 0,y: 0,width: 540,height: 720)
    let context = CGContext(url as CFURL, mediaBox: &bounds, nil)!
    for i in 1...12 {
        context.beginPDFPage(nil)
        let drawing = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = drawing
        NSColor.white.setFill()
        bounds.fill()
        let accent = NSColor(calibratedHue: hue, saturation: 0.77, brightness: 0.72, alpha: 1)
        let ink = NSColor(calibratedRed: 0.10, green: 0.15, blue: 0.24, alpha: 1)
        func write(_ text: String,_ x: CGFloat,_ y: CGFloat,_ size: CGFloat,_ weight: NSFont.Weight,_ tone: NSColor) {
            (text as NSString).draw(at:NSPoint(x:x,y:y),withAttributes: [.font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:tone])
        }
        write("LECTURE NOTES   /   MATHEMATICS", 42, 661, 10, .semibold, accent)
        write(String(format:"%02d",i), 478, 661, 10, .semibold, ink)
        accent.setFill()
        NSRect(x:42,y:647,width:456,height:1).fill()
        write(title, 41, 576, 37, .bold, ink)
        write("Chapter \(i)    ·    Functions and their graphs", 43, 538, 16, .regular, ink)
        let area = NSRect(x:42, y:246, width:456, height:254)
        accent.withAlphaComponent(0.055).setFill()
        area.fill()
        for column in 0...16 {
            NSColor(calibratedWhite:0.85,alpha:1).setFill()
            NSRect(x:70+CGFloat(column)*25,y:271,width:0.5,height:200).fill()
        }
        for row in 0...8 {
            NSRect(x:70,y:271+CGFloat(row)*25,width:400,height:0.5).fill()
        }
        ink.setFill()
        NSRect(x:70,y:371,width:400,height:0.8).fill()
        NSRect(x:270,y:271,width:0.8,height:200).fill()
        for j in 1...2 {
            let p = NSBezierPath()
            for step in 0...400 {
                let x = CGFloat(step) / 42
                let y = sin(x + CGFloat(i)*0.6) * (j == 1 ? 68 : 27) + (j == 1 ? 0 : sin(2*x)*30)
                let point = NSPoint(x:70+CGFloat(step),y:371+y)
                if step == 0 { p.move(to:point) } else { p.line(to:point) }
            }
            (j == 1 ? accent : NSColor(calibratedRed:0.89,green:0.44,blue:0.20,alpha:1)).setStroke()
            p.lineWidth = 2.3
            p.stroke()
        }
        write("Figure \(i).1    Two periodic functions",42,220,11,.medium,accent)
        write("Discussion",42,165,20,.semibold,ink)
        write("Compare the two curves on the interval shown above.",42,131,14,.regular,ink)
        write("Which points are local extrema? How does the period change?",42,107,14,.regular,ink)
        NSGraphicsContext.restoreGraphicsState()
        context.endPDFPage()
    }
    context.closePDF()
}

private func shot(_ reader: Reader, _ name: String, _ folder: URL) {
    wait(0.42)
    reader.window.displayIfNeeded()
    let path = folder.appendingPathComponent(name+".png")
    // PDFKit presents tiled layers that are absent from NSView's print cache.
    // Capture only our test window, never a full screen or another app.
    let capture = Process()
    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    capture.arguments = ["-x", "-o", "-l", String(reader.window.windowNumber), path.path]
    do {
        try capture.run()
        capture.waitUntilExit()
        if capture.terminationStatus == 0 && FileManager.default.fileExists(atPath: path.path) {
            print("WINDOW", name, reader.window.isKeyWindow, reader.window.isVisible)
            return
        }
    } catch { print(error.localizedDescription) }
    print("LAYER CACHE", name)
    let view = reader.window.contentView!.superview ?? reader.root
    let rect = view.bounds
    guard let rep = view.bitmapImageRepForCachingDisplay(in: rect) else { return }
    view.cacheDisplay(in: rect,to:rep)
    if let png = rep.representation(using:.png,properties:[:]) {
        try? png.write(to:folder.appendingPathComponent(name+".png"))
    }
}

func runTests(_ reader: Reader) {
    Timer.scheduledTimer(withTimeInterval: 0.1, repeats: false) { _ in
        print("RUN open test documents")
        fflush(stdout)
        let parent = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("build/mac")
        let folder = parent.appendingPathComponent("screens")
        try! FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let files = ["Analysis I","Linear Algebra","Mechanics"].map { parent.appendingPathComponent($0+".pdf") }
        for (i,url) in files.enumerated() {
            fixture(url,title:url.deletingPathExtension().lastPathComponent,hue:[0.59,0.42,0.96][i])
        }
        reader.window.setFrame(NSRect(x:15,y:20,width:1170,height:792),display:true)
        reader.show()
        wait(0.4)
        reader.open([files[0]])
        wait(0.7)
        check(reader.tabs.count == 1 && reader.strip.isHidden, "One document has a clean title bar")
        check(reader.current?.pdf.pageCount == 12, "Multipage fixture loaded")
        let original = reader.tabs[0]
        check(reader.thumbnails.pdfView === original.view, "PDFKit thumbnails follow the active document")
        shot(reader,"Single",folder)
        reader.open([files[1],files[2]])
        check(reader.tabs.count == 3 && reader.current?.url == files[2].resolvingSymlinksInPath(), "Multiple documents share a single host")
        reader.window.orderOut(nil)
        wait(0.15)
        check(!reader.window.isVisible, "Window can leave the screen")
        reader.application(NSApp, open:[files[0]])
        wait(0.2)
        check(reader.window.isVisible && !reader.window.isMiniaturized, "External file request restores the window")
        check(reader.current === original && reader.tabs.count == 3, "Finder reopens a tab without duplication")
        reader.adjustZoom(.actual)
        original.move(5)
        wait(0.5)
        print("GEOMETRY",reader.root.bounds,reader.pane.view.frame,reader.paper.view.frame,original.view.frame,original.index,original.view.scaleFactor)
        check(original.index == 5, "Jump to page six")
        shot(reader,"Top",folder)
        reader.cycle(1)
        reader.setSidebar(.hidden)
        let next = reader.current!
        next.move(2)
        reader.cycle(-1)
        wait(0.4)
        check(original.index == 5 && abs(original.view.scaleFactor-1)<0.002, "Independent page and zoom after switching")
        check(reader.showingSidebar && next.sidebar == .hidden, "Independent thumbnail visibility")
        check(reader.thumbnails.selectedPages?.first === original.view.currentPage, "Active thumbnail restored with its tab")
        reader.setPosition(left:true)
        wait(0.4)
        let pageSize = original.view.frame
        shot(reader,"Rail",folder)
        reader.strip.hover(true,immediately:true)
        wait(0.42)
        check(reader.strip.frame.width > 230 && original.view.frame == pageSize, "Hover expands the left tabs without resizing the document")
        shot(reader,"Left",folder)
        reader.strip.hover(false,immediately:true)
        wait(0.4)
        check(abs(reader.strip.frame.width-48)<1, "Leaving the rail retracts the tabs")
        reader.handle.performClick(nil)
        check(!reader.showingSidebar, "Edge handle closes the thumbnail pane")
        reader.handle.performClick(nil)
        wait(0.2)
        check(reader.showingSidebar && reader.thumbnails.pdfView === original.view, "Edge handle restores thumbnails")
        check(reader.thumbnails.selectedPages?.first === original.view.currentPage, "Reopened thumbnails select the current page")
        reader.window.appearance = NSAppearance(named: .darkAqua)
        shot(reader,"Dark",folder)
        reader.window.appearance = nil
        reader.setPosition(left:false)
        let list = reader.strip.list
        func pointer(_ type: NSEvent.EventType, at i: Int) -> NSEvent {
            let r = list.box(i)
            let point = list.convert(NSPoint(x:r.midX, y:r.midY), to:nil)
            return NSEvent.mouseEvent(with:type, location:point, modifierFlags:[], timestamp:ProcessInfo.processInfo.systemUptime,
                windowNumber:reader.window.windowNumber, context:nil, eventNumber:0, clickCount:1, pressure:1)!
        }
        list.mouseDown(with:pointer(.leftMouseDown, at:0))
        list.mouseDragged(with:pointer(.leftMouseDragged, at:2))
        list.mouseUp(with:pointer(.leftMouseUp, at:2))
        check(reader.tabs[2] === original && reader.current === original,"Mouse drag retains active document")
        reader.perform(.bookmark)
        reader.setSidebar(.bookmarks)
        check(reader.rows.count == 1, "Bookmark sidebar")
        reader.setSidebar(.thumbnails)
        reader.perform(.markup)
        wait(0.3)
        shot(reader,"Markup",folder)
        reader.search.searchField.stringValue = "periodic"
        reader.commitSearch(next:false)
        for _ in 0..<60 where original.matches.count < 12 { wait(0.1) }
        check(original.matches.count == 12,"PDFKit asynchronous search")
        reader.findNext()
        check(original.match == 1,"Next match")
        reader.toggleResults()
        wait(0.2)
        shot(reader,"Search",folder)
        reader.select(next)
        check(reader.search.searchField.stringValue.isEmpty,"Search belongs to the document")
        reader.select(original)
        check(reader.search.searchField.stringValue == "periodic" && original.match == 1,"Search results survive a tab switch")
        reader.endFind()
        let selection = original.matches.first ?? original.pdf.findString("periodic",withOptions:[]).first!
        original.view.setCurrentSelection(selection,animate:false)
        reader.setTool(.highlight)
        let page = original.pdf.page(at:0)!
        check(original.dirty && page.annotations.count == 1,"Create a native highlight")
        reader.perform(.undo)
        check(!original.dirty && page.annotations.isEmpty,"Undo annotation")
        reader.perform(.redo)
        check(original.dirty && page.annotations.count == 1,"Redo annotation")
        reader.setTool(.box)
        original.canvas.apply(points:[NSPoint(x:45,y:95),NSPoint(x:351,y:190)],page:page,tab:original)
        check(page.annotations.count == 2,"Shape markup")
        original.move(1)
        wait(0.25)
        let rotated = original.view.currentPage!
        check(rotated !== page, "Reading a different page from the marked page")
        let before = rotated.rotation
        reader.perform(.rotateRight)
        check(rotated.rotation == (before+90)%360 && page.rotation == 0,"Rotate only the visible page")
        reader.perform(.undo)
        check(rotated.rotation == before,"Undo rotation")
        let untouched = try! Data(contentsOf:original.url)
        let output = parent.appendingPathComponent("Exported.pdf")
        try! original.write(to:output)
        check(untouched == (try! Data(contentsOf:original.url)) && original.dirty,"Export leaves original untouched")
        check(PDFDocument(url:output)?.page(at:0)?.annotations.count == 2,"Exported markup round trip")
        check(reader.save(original) && !original.dirty,"Explicit Save")
        check(PDFDocument(url:original.url)?.page(at:0)?.annotations.count == 2,"Saved document reopens")
        reader.window.setFrame(NSRect(x:15,y:20,width:670,height:680),display:true)
        wait(0.3)
        reader.setSidebar(.thumbnails)
        wait(0.2)
        check(reader.overlay && reader.showingSidebar && reader.sidebarContainer.superview === reader.paper.view,"Narrow sidebar uses an overlay")
        shot(reader,"Narrow",folder)
        check(reader.escape() && !reader.showingSidebar,"Escape closes narrow overlay")
        original.move(0)
        wait(0.25)
        reader.setSidebar(.thumbnails)
        wait(0.4)
        let thumbs = reader.thumbnails
        let second = thumbs.convert(NSPoint(x: thumbs.bounds.midX, y: thumbs.isFlipped ? 300 : thumbs.bounds.height - 300), to:nil)
        func click(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with:type,location:second,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                windowNumber:reader.window.windowNumber, context:nil, eventNumber:0, clickCount:1, pressure:1)!
        }
        let content = reader.window.contentView!
        let hit = content.hitTest(content.superview!.convert(second,from:nil))
        var path = [String]()
        var node = hit
        while let item = node, item !== thumbs {
            path.append(String(describing:type(of:item)))
            node = item.superview
        }
        print("HIT", second, path, reader.thumbnailIndex(at: second, in: original) ?? -1)
        check(hit?.isDescendant(of:thumbs) == true, "Mouse target belongs to the thumbnail view")
        check(original.index == 0, "Thumbnail test starts on page one")
        let down = reader.filterPointer(click(.leftMouseDown))
        check(down != nil && reader.showingSidebar, "Thumbnail click passes through the document overlay")
        // The hosted runner does not give a command-line test process key
        // status. Deliver the event to the actual AppKit hit-tested view.
        NSApp.postEvent(click(.leftMouseUp), atStart:true)
        hit!.mouseDown(with:down!)
        if let up = reader.filterPointer(click(.leftMouseUp)) { hit!.mouseUp(with:up) }
        wait(0.5)
        print("PICK",original.index,reader.showingSidebar,thumbs.selectedPages?.count ?? -1)
        check(original.index == 1, "Narrow overlay delivers a mouse click to the second thumbnail")
        check(!reader.showingSidebar, "Selecting a different thumbnail retracts the narrow overlay")
        let future = Date(timeIntervalSinceNow: 120)
        try! FileManager.default.setAttributes([.modificationDate:future], ofItemAtPath:original.url.path)
        let external = try! Data(contentsOf:original.url)
        do {
            try original.write(to:original.url)
            check(false,"Refuse an external write conflict")
        } catch {
            check(external == (try! Data(contentsOf:original.url)), "External changes are protected from overwrite")
        }
        reader.close(original)
        check(reader.tabs.count == 2 && reader.current !== original, "Close a single tab")
        check(reader.closeAll() && reader.tabs.isEmpty,"Close all and return to the open screen")
        print("PASS native reader integration")
        fflush(stdout)
        exit(0)
    }
}
