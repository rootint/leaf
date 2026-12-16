import AppKit
import QuartzCore

// Build with ./build-metal.sh --check-scroll and launch Leaf Scroll Checks.app.
// Exercise the editor with point deltas in a temporary workspace.
extension App {
    func test() {
        let root = book.root.url
        guard isTesting,root.lastPathComponent.hasPrefix("LeafCheck-"),let note = active,
              note.url.deletingLastPathComponent().resolvingSymlinksInPath().path == root.resolvingSymlinksInPath().path else { exit(2) }
        let log = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("ScrollCheck.log")
        freopen(log.path,"w",stdout); setbuf(stdout,nil)
        @Sendable func finish(_ failure:String? = nil) -> Never {
            print(failure.map { "FAIL "+$0 } ?? "PASS scroll checks")
            try? FileManager.default.removeItem(at:root)
            exit(failure == nil ? 0:3)
        }
        let e = note.editor
        let text = String(repeating:"A short **paragraph**.\n\n",count:1500)
        e.write(text,over:NSRange(location:0,length:e.buffer.count))
        e.move(to:0)
        style.sync = true
        setMode(.split)
        DispatchQueue.main.asyncAfter(deadline:.now()+20) { finish("full screen transition or scroll timeout") }
        Task { @MainActor [self] in
            @MainActor func waitForGPU() async {
                let gpu = Painter.shared
                for _ in 0..<100 {
                    if gpu.completed == gpu.submitted { return }
                    try? await Task.sleep(for:.milliseconds(10))
                }
                finish("GPU did not finish drawing")
            }
            await waitForGPU()
            var syncs = 0
            let sync = e.onScroll
            e.onScroll = { syncs += 1; sync?() }
            e.scrollWheel(by:3)
            guard e.scrollY == 3,syncs == 1 else { finish("windowed scroll") }
            print("PASS windowed scroll")
            @MainActor func checkButtons(hidden:Bool) {
                for kind in [NSWindow.ButtonType.closeButton,.miniaturizeButton,.zoomButton] {
                    guard window.standardWindowButton(kind)?.isHidden == hidden else { finish("traffic light visibility") }
                }
            }
            @MainActor func checkHeader(fullScreen:Bool) {
                checkButtons(hidden:false)
                guard !showSide,actions[2].superview === top,let close = window.standardWindowButton(.closeButton),
                      let zoom = window.standardWindowButton(.zoomButton) else { finish("header controls") }
                let x = actions[2].frame.minX
                if fullScreen {
                    guard x == 10 else { finish("full screen left gap") }
                } else {
                    guard close.frame.minX == 18,x == zoom.frame.maxX+10 else {
                        finish("windowed padding: close \(close.frame), zoom \(zoom.frame), toggle \(x)")
                    }
                }
                let label = headerTabs ? tabsScroll.frame:design.title.frame
                guard label.minX == actions[2].frame.maxX+10 else { finish("header spacing") }
            }
            hiddenSide = true
            refresh()
            draftsFolder = root.appendingPathComponent("Drafts",isDirectory:true)
            newWindow()
            guard let other = App.controllers.last, other !== self else { finish("second window") }
            try? await Task.sleep(for:.milliseconds(150))
            checkHeader(fullScreen:false)
            other.closeNote()
            window.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for:.milliseconds(150))
            checkHeader(fullScreen:false)
            print("PASS windowed padding through window activation")
            design.horizontalTabs = true
            refresh()
            try? await Task.sleep(for:.milliseconds(150))
            checkHeader(fullScreen:false)
            let center = NotificationCenter.default
            let entered = center.notifications(named:NSWindow.didEnterFullScreenNotification,object:window).makeAsyncIterator()
            window.toggleFullScreen(nil)
            _ = await entered.next()
            // Entering full screen resizes the preview and starts asynchronous layout.
            for _ in 0..<120 {
                if window.occlusionState.contains(.visible),!rendering,
                   let reader,let preview,reader.frame.height > preview.contentSize.height { break }
                try? await Task.sleep(for:.milliseconds(25))
            }
            guard window.occlusionState.contains(.visible) else { finish("test window occluded") }
            guard window.styleMask.contains(.fullScreen),e.layer?.cornerRadius == 0,
                  let preview,preview.layer?.cornerRadius == 0,design.frame.surround != nil else { finish("full screen layout") }
            checkHeader(fullScreen:true)
            design.horizontalTabs = false
            refresh()
            checkHeader(fullScreen:true)
            toggleFocus()
            guard focusVisible,top.isHidden else { finish("full screen focus") }
            checkButtons(hidden:false)
            toggleFocus()
            checkHeader(fullScreen:true)
            print("PASS full screen title, tabs and Focus buttons")
            guard (e.layer as? CAMetalLayer)?.maximumDrawableCount == 3 else { finish("drawable pool") }
            await waitForGPU()
            let frame = e.frames
            e.scrollWheel(by:4)
            guard e.frames == frame+1 else { finish("first full screen scroll waited for a timer") }
            e.scrollTo(0)
            syncs = 0
            for _ in 0..<12 { e.scrollWheel(by:6.25) }
            e.scrollWheel(by:-2)
            guard e.scrollY == 73,syncs == 0 else { finish("accumulate scroll burst") }
            for _ in 0..<80 {
                if syncs > 0,preview.contentView.bounds.minY > 0 { break }
                try? await Task.sleep(for:.milliseconds(25))
            }
            guard e.scrollY == 73 else { finish("position after refresh \(e.scrollY)") }
            guard syncs == 1 else { finish("expected one sync, got \(syncs)") }
            guard preview.contentView.bounds.minY > 0 else { finish("preview did not follow") }
            print("PASS full screen scroll burst and split sync")
            await waitForGPU()
            e.scrollWheel(by:4)
            e.scrollWheel(by:2)
            e.scrollTo(0)
            await waitForGPU()
            guard e.scrollY == 0,syncs == 3 else { finish("jump during scroll") }
            e.scrollWheel(by:-3)
            e.scrollWheel(by:5)
            await waitForGPU()
            guard e.scrollY == 5,syncs == 4 else { finish("edge reversal and resume") }
            print("PASS jump, edge reversal and resume")
            let exited = center.notifications(named:NSWindow.didExitFullScreenNotification,object:window).makeAsyncIterator()
            window.toggleFullScreen(nil)
            _ = await exited.next()
            await waitForGPU()
            let before = syncs
            e.scrollWheel(by:3)
            guard syncs == before+1 else { finish("windowed scroll after full screen") }
            try? await Task.sleep(for:.milliseconds(150))
            checkHeader(fullScreen:false)
            toggleFocus()
            checkButtons(hidden:true)
            let focusedEntry = center.notifications(named:NSWindow.didEnterFullScreenNotification,object:window).makeAsyncIterator()
            window.toggleFullScreen(nil)
            _ = await focusedEntry.next()
            checkButtons(hidden:false)
            let focusedExit = center.notifications(named:NSWindow.didExitFullScreenNotification,object:window).makeAsyncIterator()
            window.toggleFullScreen(nil)
            _ = await focusedExit.next()
            checkButtons(hidden:true)
            toggleFocus()
            try? await Task.sleep(for:.milliseconds(150))
            checkHeader(fullScreen:false)
            print("PASS entering and leaving full screen while focused")
            finish()
        }
    }
}
