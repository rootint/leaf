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
#if DESIGN
        var slide:TabSlide?
#endif
        while let e = window.nextEvent(matching:[.leftMouseUp,.leftMouseDragged]) {
            if e.type == .leftMouseUp { break }
            let delta = horizontal ? e.locationInWindow.x-start.x:start.y-e.locationInWindow.y
            if abs(delta) > 5 { dragging = true }
            if dragging {
                if horizontal { moving.frame.origin.x = origin.x+delta }
                else { moving.frame.origin.y = origin.y+delta }
                moving.alphaValue = 0.75
                moving.layer?.zPosition = 10
#if DESIGN
                if slide == nil { slide = TabSlide(app,index:tag) }
                slide?.move(to:horizontal ? moving.frame.midX:moving.frame.midY)
#endif
            }
        }
#if DESIGN
        slide?.finish()
#endif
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
    func tabTarget(_ index:Int,at position:CGFloat,centers:[CGFloat]) -> Int {
        let url = tabs[index]
        let target = centers.indices.reduce(0) { $0 + ($1 != index && centers[$1] < position ? 1:0) }
        let pins = tabs.reduce(0) { $0 + (pinned.contains($1) && $1 != url ? 1:0) }
        return pinned.contains(url) ? min(target,pins):max(target,pins)
    }
    // Move a tab to the slot under the pointer along the tab strip.
    func dropTab(_ index:Int,at position:CGFloat) {
        guard tabs.indices.contains(index) else { drawTabs(); return }
        let url = tabs[index]
#if DESIGN
        let centers = design.tabRows.prefix(tabs.count).map { headerTabs ? $0.frame.midX:$0.frame.midY }
#else
        let centers = tabsView.subviews.compactMap { $0 as? TabButton }.filter { tabs.indices.contains($0.tag) }
            .sorted { $0.tag < $1.tag }.map { $0.frame.midX }
#endif
        let target = tabTarget(index,at:position,centers:centers)
        tabs.remove(at:index)
        tabs.insert(url,at:min(target,tabs.count))
        drawTabs()
        saveSession()
    }
}

#if DESIGN
// Keep the hit targets fixed while their layers move. Otherwise the shifted
// midpoints can send the drag back and forth across the same boundary.
final class TabSlide {
    private let app:App, index:Int, horizontal:Bool
    private let rows:[HoverRow], centers:[CGFloat], step:CGFloat
    private var slot:Int
    init(_ app:App,index:Int) {
        self.app = app
        self.index = index
        slot = index
        horizontal = app.headerTabs
        rows = Array(app.design.tabRows.prefix(app.tabs.count))
        centers = rows.map { app.headerTabs ? $0.frame.midX:$0.frame.midY }
        step = horizontal ? rows[index].frame.width+3:32
    }
    func move(to position:CGFloat) {
        guard app.tabs.indices.contains(index) else { return }
        let target = app.tabTarget(index,at:position,centers:centers)
        guard target != slot else { return }
        slot = target
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i,row) in rows.enumerated() where i != index {
            guard let layer = row.layer else { continue }
            let delta = i >= target && i < index ? step:i <= target && i > index ? -step:0
            let shift = CATransform3DMakeTranslation(horizontal ? delta:0,horizontal ? 0:delta,0)
            guard !CATransform3DEqualToTransform(layer.transform,shift) else { continue }
            let previous = layer.presentation()?.transform ?? layer.transform
            layer.transform = shift
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let animation = CABasicAnimation(keyPath:"transform")
                animation.fromValue = NSValue(caTransform3D:previous)
                animation.toValue = NSValue(caTransform3D:shift)
                animation.duration = 0.13
                animation.timingFunction = CAMediaTimingFunction(name:.easeOut)
                layer.add(animation,forKey:"tabSlide")
            }
        }
        CATransaction.commit()
        CATransaction.flush() // The drag tracking loop waits for another mouse event.
    }
    func finish() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for row in rows {
            row.layer?.removeAnimation(forKey:"tabSlide")
            row.layer?.transform = CATransform3DIdentity
        }
        CATransaction.commit()
    }
}
#endif
#endif
