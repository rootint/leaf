import AppKit

extension App {
    func redrawTest(_ label:String) {
        let n = active!
        let e = n.editor
        var times = [Double]()
        let before = n.paint.validations
        for i in 0..<72 {
            autoreleasepool {
                let t = CACurrentMediaTime()
                if i % 2 == 0 { e.insertText("a",replacementRange:e.selectedRange()) }
                else { e.deleteBackward(nil) }
                window.displayIfNeeded()
                times.append(1000*(CACurrentMediaTime()-t))
            }
        }
        times.sort()
        print(label,"72 insert/delete + displayIfNeeded ms p50", times[36],"p95",times[68],"max",times.last!,"fragments", n.paint.validations-before)
        guard flush() else { exit(10) }
    }
    func test() {
        if Bundle.main.bundleIdentifier == "local.textapp.LeafChecks" {
            let path = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Check.log").path
            freopen(path,"w",stdout); setbuf(stdout,nil); print("Checking Leaf")
        }
        print("Small note footprint MiB",leaf_memory_mib())
        let temp = fm.temporaryDirectory.appendingPathComponent("leaf-"+UUID().uuidString,isDirectory:true)
        try! fm.createDirectory(at:temp,withIntermediateDirectories:true)
        let url = temp.appendingPathComponent("Benchmark.md")
        let img = temp.appendingPathComponent("image.png")
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:128,pixelsHigh:80,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        memset(rep.bitmapData!,180,rep.bytesPerRow*80)
        try! rep.representation(using:.png,properties:[:])!.write(to:img)
        let small = "# Title\n\n![Icon](image.png)\n\n| Left | Right |\n| --- | --- |\n| A | B |\n\n**bold** and `code`\n"
        try! Data().write(to:url)
        openNote(url)
        guard let emptyEditor = active?.editor, active?.url == url else { exit(14) }
        emptyEditor.insertText("=> test",replacementRange:emptyEditor.selectedRange())
        let typedFont = emptyEditor.textStorage?.attribute(.font,at:0,effectiveRange:nil) as? NSFont
        print("New note font",typedFont?.fontName ?? "missing")
        guard typedFont?.fontName == style.font.fontName else { exit(11) }
        emptyEditor.undoStack.undo()
        guard emptyEditor.string.isEmpty else { exit(12) }
        guard flush() else { exit(13) }
        try! small.write(to:url,atomically:true,encoding:.utf8)
        openNote(url)
        print("after image fixture",leaf_memory_mib())
        autoreleasepool { redrawTest("short") }
        print("after short edits",leaf_memory_mib())
        let source = small + String(repeating:"A line with **emphasis** and some text => --> привет.\n",count:10000)
        try! source.write(to:url,atomically:true,encoding:.utf8)
        print("after creating file",leaf_memory_mib())
        autoreleasepool { openNote(url); window.displayIfNeeded() }
        print("after opening",leaf_memory_mib())
        guard let n = active,n.url == url,n.editor.textLayoutManager != nil else { exit(2) }
        let e = n.editor
        let mid = 250000
        autoreleasepool {
        e.setSelectedRange(NSRange(location:mid,length:0))
        print("after selection",leaf_memory_mib())
        e.scrollRangeToVisible(e.selectedRange())
        window.displayIfNeeded()
        }
        print("10k note footprint MiB",leaf_memory_mib())
        redrawTest("long")
        print("after 72 edits",leaf_memory_mib())
        var times = [Double]()
        for _ in 0..<120 {
            autoreleasepool {
            let start = CACurrentMediaTime()
            e.insertText("a",replacementRange:e.selectedRange())
            times.append((CACurrentMediaTime()-start)*1000) }
        }
        times.sort()
        print("after 120 inserts",leaf_memory_mib())
        print("Font \(style.font.fontName), \(n.paint.validations) fragments validated. 10k lines, 120 synchronous inserts ms: p50 \(times[60]), p95 \(times[114]), max \(times.last!)")
        guard n.dirty, flush(), (try? String(contentsOf:url,encoding:.utf8)) == e.string else { exit(3) }
        print("after flush",leaf_memory_mib())
        window.displayIfNeeded()
        print("after display",leaf_memory_mib())
        for wait in [0.2,0.9,1.8,3.2] {
            DispatchQueue.main.asyncAfter(deadline:.now()+wait) {
                print("long note after",wait,"seconds",leaf_memory_mib(),"fragments", n.paint.validations)
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+3.4) {
            var samples = [Double](), last = CACurrentMediaTime(), gap = 0.0, peak = 0.0
            let timer = Timer(timeInterval:0.04,repeats:true) { timer in
                let t = CACurrentMediaTime()
                gap = max(gap,(t-last)*1000)
                last = t
                e.insertText("x",replacementRange:e.selectedRange())
                self.window.displayIfNeeded()
                samples.append((CACurrentMediaTime()-t)*1000)
                peak = max(peak,leaf_memory_mib())
                if samples.count == 75 {
                    timer.invalidate()
                    let sorted = samples.sorted()
                    print("Paced 25/s insert and redraw p50",sorted[37],"p95",sorted[71],"max",sorted.last!,"max tick interval ms",gap,"sampled peak MiB",peak)
                }
            }
            RunLoop.main.add(timer,forMode:.common)
        }
        let cases = ["# Title\n\n**text**", "# Title\n\n| Left | Right |\n| --- | --- |\n| A | B |\n", small]
        for (i,sample) in cases.enumerated() {
            DispatchQueue.main.asyncAfter(deadline:.now()+8.3+Double(i)*0.65) { [self] in
                if i == 0 {
                    guard !n.dirty,(try? String(contentsOf:url,encoding:.utf8)) == e.string else { exit(15) }
                    print("PASS autosave")
                }
                print("case",i,"prior footprint",leaf_memory_mib(),"reader frame",reader?.frame as Any)
                try! sample.write(to:url,atomically:true,encoding:.utf8)
                openNote(url,reload:true)
                if i == 0 { toggleSplit() }
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+10.6) { [self] in
            guard let text = reader?.textStorage, text.string.contains("Left"), text.containsAttachments(in:NSRange(location:0,length:text.length)) else { exit(4) }
            let i = (text.string as NSString).range(of:"Left").location
            guard let p = text.attribute(.paragraphStyle,at:i,effectiveRange:nil) as? NSParagraphStyle, p.textBlocks.first is NSTextTableBlock else { exit(5) }
            print("Split view footprint MiB",leaf_memory_mib())
            toggleFocus()
            guard focus,preview == nil else { exit(6) }
            toggleFocus()
            guard mode == .split,preview != nil else { exit(7) }
            toggleSplit()
            let activeNote = active!
            try! "externally changed".write(to:url,atomically:true,encoding:.utf8)
            do { try activeNote.write("internal edit"); exit(8) } catch is ChangedFile { } catch { exit(9) }
            try? fm.removeItem(at:temp)
            print("PASS save, conflict detection, table, local image, split and focus")
            exit(0)
        }
    }
}
