import AppKit
import QuartzCore

extension App {
    func sample(_ stage:String) {
        print(stage,"MiB",leaf_memory_mib(),"Metal",Double(Painter.shared.device.currentAllocatedSize)/1048576.0,"atlas",Painter.shared.atlas.stamps.count)
    }
    func test() {
        let path = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("MetalCheck.log").path
        freopen(path,"w",stdout); setbuf(stdout,nil)
        let gpu = Painter.shared
        print("GPU",gpu.device.name,style.font.fontName,"frames",gpu.completed,"atlas",gpu.atlas.stamps.count,"footprint MiB",leaf_memory_mib())
        guard gpu.completed > 0, gpu.error == nil, active?.editor.drawnGlyphs ?? 0 > 20 else { print("Draw failure",gpu.error ?? "no glyphs"); exit(2) }
        let temp = fm.temporaryDirectory.appendingPathComponent("LeafGPU-"+UUID().uuidString,isDirectory:true)
        try! fm.createDirectory(at:temp,withIntermediateDirectories:true)
        let url = temp.appendingPathComponent("Sample.md")
        let small = "# Metal test\n\n**bold** and `code` => != Привет 👋\n\n| Left | Right |\n| --- | --- |\n| A | B |\n"
        try! small.write(to:url,atomically:true,encoding:.utf8)
        guard active?.url != url, let safe = active?.url, safe.deletingLastPathComponent().lastPathComponent.hasPrefix("LeafCheck-") else { exit(13) }
        openNote(url)
        sample("before first edit")
        guard let n = active,n.url == url else { exit(3) }
        let e = n.editor
        let absent = NSRange(location:NSNotFound,length:0)
        e.insertText("🍎",replacementRange:absent)
        e.undo(nil)
        guard e.string == small else { print("undo failed"); exit(4) }
        e.redo(nil)
        e.deleteBackward(nil)
        guard e.string == small else { print("grapheme deletion failed"); exit(5) }
        e.setMarkedText("ka",selectedRange:NSRange(location:2,length:0),replacementRange:absent)
        e.insertText("か",replacementRange:absent)
        e.deleteBackward(nil)
        e.setSelectedRange(NSRange(location:0,length:7))
        e.insertText("# Hello\nWorld",replacementRange:absent)
        guard e.string == "# Hello\nWorld"+small.dropFirst(7) else { exit(6) }
        e.setSelectedRange(NSRange(location:0,length:13))
        e.insertText("# Metal",replacementRange:absent)
        guard e.string == small,flush() else { exit(7) }
        print("PASS undo, redo, composed input, multiline replacements")
        let b = LineBuffer("one\r\ntwo\r\nthree")
        b.replace(NSRange(location:3,length:2),with:" ")
        guard b.string == "one two\r\nthree", b.offsets.index(9) == 1 else { exit(8) }
        let item = NSMenuItem()
        item.state = .on
        toggleMetalSync(item)
        toggleMetalSync(item)
        sample("new tab")
        toggleSplit()
        DispatchQueue.main.asyncAfter(deadline:.now()+0.55) { [self] in
            sample("split")
            guard reader?.string.contains("Left") == true else { exit(9) }
            let saved = n.saved
            let start = CACurrentMediaTime()
            e.setSelectedRange(NSRange(location:e.buffer.count,length:0))
            e.insertText("\nLive preview ",replacementRange:absent)
            var firstSave:Double?
            let timer = Timer(timeInterval:0.25,repeats:true) { [self] timer in
                let elapsed = CACurrentMediaTime()-start
                if n.saved > saved && firstSave == nil { firstSave = elapsed }
                if elapsed < 10.8 {
                    e.insertText("x",replacementRange:absent)
                    return
                }
                timer.invalidate()
                guard n.saved > saved, (try? String(contentsOf:url,encoding:.utf8))?.contains("Live preview") == true,
                      reader?.string.contains("Live preview x") == true, previewHasTables else { exit(15) }
                print("PASS live split with table, first autosave observed after",firstSave ?? elapsed,"seconds")
                guard flush() else { exit(16) }
                toggleFocus()
                guard focus,preview == nil else { exit(10) }
                toggleFocus()
                toggleSplit()
                sample("after switching")
                let source = small + String(repeating:"Sample line **emphasis** with Привет and =>.\n",count:10000)
                try! source.write(to:url,atomically:true,encoding:.utf8)
                openNote(url,reload:true)
                let current = active!.editor
                current.move(to:250000)
                sample("loaded")
                print("PASS split, focus, load 10000 lines, shaped",current.layoutEngine.builds)
                DispatchQueue.main.asyncAfter(deadline:.now()+0.6) {
                    self.runTyping(current,folder:temp,url:url)
                }
            }
            RunLoop.main.add(timer,forMode:.common)
        }
    }
    private func runTyping(_ e:Editor,folder:URL,url:URL) {
        let gpu = Painter.shared
        var cpu = [Double](), presented = [Double](), peak = 0.0
        sample("before typing")
        let before = e.layoutEngine.builds
        let submittedBefore = gpu.completed
        print("Visible at start of sampling",window.occlusionState.contains(.visible))
        let timer = Timer(timeInterval:0.047,repeats:true) { timer in
            let start = CACurrentMediaTime()
            gpu.onPresent = { t in
                if t > start { presented.append(1000*(t-start)) }
            }
            e.insertText("x",replacementRange:e.selectedRange())
            gpu.onPresent = nil
            cpu.append((CACurrentMediaTime()-start)*1000)
            peak = max(peak,leaf_memory_mib())
            if cpu.count % 16 == 0 { self.sample("typing") }
            if cpu.count == 64 {
                timer.invalidate()
                DispatchQueue.main.asyncAfter(deadline:.now()+2.1) {
                    func summary(_ name:String,_ values:[Double]) {
                        let s = values.sorted()
                        guard !s.isEmpty else { print("No samples for",name); return }
                        print(name,"samples",s.count,"median",s[s.count/2],"p95",s[Int(Double(s.count)*0.95)],"max",s.last!)
                    }
                    summary("Insert through submission ms",cpu)
                    summary("Insert through drawable presentation ms",presented)
                    print("Shaped paragraphs during test",e.layoutEngine.builds-before,"GPU frames",gpu.completed,"peak sample MiB",peak,"settled MiB",leaf_memory_mib())
                    guard gpu.error == nil,(try? String(contentsOf:url,encoding:.utf8)) == e.string else { print("FAILED",gpu.error ?? "save"); exit(11) }
                    try? fm.removeItem(at:folder)
                    if self.book.root.url.lastPathComponent.hasPrefix("LeafCheck-") {
                        try? fm.removeItem(at:self.book.root.url.appendingPathComponent("Typing.md"))
                        if (try? fm.contentsOfDirectory(atPath:self.book.root.url.path))?.isEmpty == true {
                            try? fm.removeItem(at:self.book.root.url)
                        }
                    }
                    guard gpu.completed > submittedBefore else { print("No completed Metal commands"); exit(12) }
                    if presented.count < cpu.count { print("Incomplete presentation timestamps. Avoid latency comparisons for this run.") }
                    print("PASS Metal command completion and autosave")
                    self.sample("after saving")
                    DispatchQueue.main.asyncAfter(deadline:.now()+2.2) {
                        self.sample("after idle")
                        exit(0)
                    }
                }
            }
        }
        RunLoop.main.add(timer,forMode:.common)
    }
}
