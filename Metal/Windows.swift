#if !BLIND
import AppKit

extension App {
    @objc func newWindow() {
        let next = App()
        next.menuBar = menuBar
        next.shortcuts = shortcuts
        next.lineNumbersItem = lineNumbersItem
        next.displaySyncItem = displaySyncItem
        next.secondary = true
        next.workspaceFree = true
        next.isTesting = isTesting
        if isTesting { next.draftsFolder = draftsFolder }
        next.startWindow()
        next.activateMenus()
        next.window.cascadeTopLeft(from:NSPoint(x:window.frame.minX+22,y:window.frame.maxY-22))
    }
    func activateMenus() {
        guard App.menuOwner !== self else { return }
        App.menuOwner = self
        shortcuts.route(to:self)
        shortcuts.updateTips(self)
        recentControlTab = dict.bool(forKey:"recentControlTab")
#if DESIGN
        design.horizontalTabs = dict.bool(forKey:"horizontalTabs")
#endif
        let updated = Style()
        if style != updated {
            style = updated
            generation += 1
            for n in notes.values { n.apply(style) }
        }
        lineNumbersItem?.state = style.lineNumbers ? .on:.off
        let sync = !dict.bool(forKey:"unsyncedMetal")
        displaySyncItem?.state = sync ? .on:.off
        for n in notes.values { n.editor.setDisplaySync(sync) }
        if ready { refresh(); currentPage?.updateValues() }
    }
    func windowWillClose(_ notification:Notification) {
#if DESIGN
        design.motion.clock.stop()
        design.motion.clearCrop()
        design.pill.timer?.invalidate()
#endif
        ready = false
        watches.removeAll()
        folderWatch = nil
        for timer in [saveDelay,periodic,previewDelay,recoveryTimer] { timer?.invalidate() }
        App.controllers.removeAll { $0 === self }
        closedPages.values.forEach { $0.removeFromSuperview() }
        closedPages.removeAll()
        if App.menuOwner === self { App.controllers.last?.activateMenus() }
        // Keep the delegate alive until AppKit completes the close notification.
        DispatchQueue.main.async { [self] in releaseViews() }
    }
    private func releaseViews() {
        active?.scroll.removeFromSuperview()
        active = nil
        notes.removeAll()
        preview?.removeFromSuperview()
        preview = nil
        reader = nil
    }
}
#endif
