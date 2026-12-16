#if DESIGN
import AppKit
import QuartzCore

// A short, view-bound animation. No running display link between transitions.
final class MotionClock: NSObject {
    private var link:CADisplayLink?
    private var start:Double = 0, duration:Double = 0
    private var update:((CGFloat)->Void)?
    var running:Bool { link != nil }

    func run(in view:NSView,seconds:Double,update:@escaping (CGFloat)->Void) {
        stop()
        guard seconds > 0, let window = view.window, window.isVisible,
              !window.inLiveResize, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            update(1)
            return
        }
        start = CACurrentMediaTime()
        duration = seconds
        self.update = update
        let link = view.displayLink(target:self,selector:#selector(tick(_:)))
        let fps = Float(window.screen?.maximumFramesPerSecond ?? 0)
        if fps > 60 { link.preferredFrameRateRange = CAFrameRateRange(minimum:60,maximum:fps,preferred:fps) }
        self.link = link
        link.add(to:.main,forMode:.common)
    }
    @objc private func tick(_ sender:CADisplayLink) {
        let t = CGFloat((sender.targetTimestamp-start)/duration).clamped(0...1)
        let apply = update
        if t >= 1 { stop() }
        apply?(1-(1-t)*(1-t)*(1-t))
    }
    func finish() {
        let apply = update
        stop()
        apply?(1)
    }
    func stop() {
        link?.invalidate()
        link = nil
        update = nil
    }
}

struct PaneState:Equatable {
    var side:CGFloat = 0, focus:CGFloat = 0, split:CGFloat = 0, read:CGFloat = 0
    func towards(_ other:Self,_ t:CGFloat) -> Self {
        func mix(_ a:CGFloat,_ b:CGFloat) -> CGFloat { a+(b-a)*t }
        return Self(side:mix(side,other.side),focus:mix(focus,other.focus),
                    split:mix(split,other.split),read:mix(read,other.read))
    }
}

// The destination determines wrapping and drawable size. Only the visible
// edges and the origin of the live text move between the two layouts.
final class PaneMotion {
    let clock = MotionClock()
    var state = PaneState()
    var progress:CGFloat = 1
    var source = NSPoint.zero
    var lights:CGFloat = 0
    private var crops: [(layer:CALayer,mask:CALayer)] = []

    func begin(_ app:App,seconds:Double) {
        clock.stop()
        clearCrop()
        let from = state
        let to = PaneState(side:app.showSide ? 1:0,focus:app.focusVisible ? 1:0,
                           split:app.previewing && app.mode == .split ? 1:0,
                           read:app.previewing && app.mode == .read ? 1:0)
        guard seconds > 0, from != to, !app.design.changingFullScreen else {
            state = to
            progress = 1
            return
        }
        if let e = app.active?.editor {
            source = NSPoint(x:e.frame.minX+e.textX,y:e.frame.minY+e.padY)
        }
        progress = 0
        clock.run(in:app.canvas,seconds:seconds) { [weak app,weak self] t in
            guard let self,let app else { self?.clock.stop(); return }
            self.progress = t
            self.state = t == 1 ? to:from.towards(to,t)
            if t == 1 { self.clearCrop() }
            app.arrangeDesign()
        }
    }
    func clip(_ view:NSView,to rect:NSRect,in canvas:NSView) {
        guard clock.running,let layer = view.layer,let parent = canvas.layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let mask:CALayer
        if let item = crops.first(where:{ $0.layer === layer }) {
            mask = item.mask
        } else {
            guard layer.mask == nil else { return }
            mask = CALayer()
            mask.backgroundColor = NSColor.black.cgColor
            layer.mask = mask
            crops.append((layer,mask))
        }
        mask.frame = layer.convert(rect,from:parent)
    }
    func clearCrop() {
        guard !crops.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for item in crops where item.layer.mask === item.mask { item.layer.mask = nil }
        crops.removeAll(keepingCapacity:true)
        CATransaction.commit()
    }
    deinit { clock.stop() }
}
// Fade only glyphs. The caret, selection and edits stay at full contrast.
// Remember visible brightness during a fade so rapid moves can reverse it.
final class ParagraphFade {
    struct Tone:Equatable {
        var bright = 0...Int.max
        var dim:Float = 1
        func opacity(_ line:Int) -> Float { bright.contains(line) ? 1:dim }
    }
    let clock = MotionClock()
    private var start = Tone(), end = Tone()
    private var progress:Float = 1
    private var interrupted = [Int:Float](), visible = [Int:Float]()

    func update(_ editor:Editor,bright:ClosedRange<Int>,dim:Float) {
        let next = Tone(bright:bright,dim:dim)
        if next != end {
            start = end
            end = next
            interrupted = visible
            progress = 0
            let duration = start.dim == 1 || end.dim == 1 ? 0.22:0.15
            clock.run(in:editor,seconds:duration) { [weak self,weak editor] t in
                guard let self else { return }
                self.progress = Float(t)
                if t == 1 { self.interrupted.removeAll(); self.visible.removeAll() }
                editor?.schedule()
            }
        }
        if clock.running { visible.removeAll(keepingCapacity:true) }
    }
    func opacity(_ line:Int) -> Float {
        let target = end.opacity(line)
        guard progress < 1 else { return target }
        let from = interrupted[line] ?? start.opacity(line)
        let value = from+(target-from)*progress
        visible[line] = value
        return value
    }
    deinit { clock.stop() }
}
#endif
