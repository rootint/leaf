#if !BLIND
import AppKit

// A tab that can be dragged to a new position. A middle click closes it.
final class TabButton: NSButton {
    override func mouseDown(with event:NSEvent) {
        guard let window, let app = window.delegate as? App, app.tabs.indices.contains(tag) else { super.mouseDown(with:event); return }
#if DESIGN
        let moving:NSView = superview is HoverRow ? superview!:self
#else
        let moving:NSView = self
#endif
        let horizontal = app.headerTabs
        let start = event.locationInWindow, origin = moving.frame.origin
        var dragging = false
        while let e = window.nextEvent(matching:[.leftMouseUp,.leftMouseDragged]) {
            if e.type == .leftMouseUp { break }
            let delta = horizontal ? e.locationInWindow.x-start.x:start.y-e.locationInWindow.y
            if abs(delta) > 5 { dragging = true }
            if dragging {
                if horizontal { moving.frame.origin.x = origin.x+delta }
                else { moving.frame.origin.y = origin.y+delta }
                moving.alphaValue = 0.75
                moving.layer?.zPosition = 10
            }
        }
        moving.alphaValue = 1
        if dragging { app.dropTab(tag,at:horizontal ? moving.frame.midX:moving.frame.midY) }
        else { app.tabClick(self) }
    }
    override func otherMouseDown(with event:NSEvent) {
        if event.buttonNumber == 2, let app = window?.delegate as? App { app.closeClick(self) }
        else { super.otherMouseDown(with:event) }
    }
}

#if !DESIGN
extension App {
    // Outside the Design build the tab strip is always in the header.
    var headerTabs:Bool { true }
}
#endif

extension App {
    // Pinned tabs stay together at the start of the strip.
    func orderPinned() {
        tabs = tabs.filter { pinned.contains($0) }+tabs.filter { !pinned.contains($0) }
    }
    func togglePin(_ url:URL) {
        guard tabs.contains(url) else { return }
        if pinned.contains(url) {
            pinned.remove(url)
            tabs.removeAll { $0 == url }
            tabs.insert(url,at:tabs.filter { pinned.contains($0) }.count)
        } else {
            tabs.removeAll { $0 == url }
            tabs.insert(url,at:tabs.filter { pinned.contains($0) }.count)
            pinned.insert(url)
        }
        drawTabs()
        saveSession()
    }
    @objc func unpinClick(_ sender:NSButton) {
        if tabs.indices.contains(sender.tag) { togglePin(tabs[sender.tag]) }
    }
    // Move a tab to the slot under the pointer along the tab strip.
    // A tab cannot leave its pinned or unpinned group.
    func dropTab(_ index:Int,at position:CGFloat) {
        guard tabs.indices.contains(index) else { drawTabs(); return }
        let url = tabs[index]
#if DESIGN
        let rows = tabsView.subviews.compactMap { $0 as? HoverRow }.filter { r in r.button.map { $0.tag != index && tabs.indices.contains($0.tag) } ?? false }
        var target = rows.filter { (headerTabs ? $0.frame.midX:$0.frame.midY) < position }.count
#else
        let buttons = tabsView.subviews.compactMap { $0 as? TabButton }.filter { $0.tag != index && tabs.indices.contains($0.tag) }.sorted { $0.tag < $1.tag }
        var target = buttons.filter { $0.frame.midX < position }.count
#endif
        let pins = tabs.filter { pinned.contains($0) && $0 != url }.count
        target = pinned.contains(url) ? min(target,pins):max(target,pins)
        tabs.remove(at:index)
        tabs.insert(url,at:min(target,tabs.count))
        drawTabs()
        saveSession()
    }
}
#endif
