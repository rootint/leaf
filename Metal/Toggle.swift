#if !BLIND
import AppKit

// A switch drawn with two layers. The system switch takes a few milliseconds
// each to lay out and draw, which made a page with fifteen of them stutter
// every time it opened.
final class Toggle: NSControl {
    var state:NSControl.StateValue = .off { didSet { if state != oldValue { render(animated:window != nil) } } }
    // Colours: the track when on, the track when off, and the knob for each.
    var onColor = NSColor.white, offColor = NSColor.gray, knobOn = NSColor.black, knobOff = NSColor.white
    private let track = CALayer(), knob = CALayer()
    private weak var receiver:AnyObject?
    private var message:Selector?
    override var target:AnyObject? { get { receiver } set { receiver = newValue } }
    override var action:Selector? { get { message } set { message = newValue } }
    override var isFlipped:Bool { true }
    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer = true
        layer?.addSublayer(track)
        layer?.addSublayer(knob)
        setAccessibilityRole(.checkBox)
    }
    required init?(coder:NSCoder) { fatalError() }
    private var trackRect:NSRect { NSRect(x:bounds.maxX-36,y:((bounds.height-20)/2).rounded(),width:36,height:20) }
    func setColors(on:NSColor,off:NSColor,knobOn:NSColor,knobOff:NSColor) {
        onColor = on; offColor = off; self.knobOn = knobOn; self.knobOff = knobOff
        render(animated:false)
    }
    override func layout() { super.layout(); render(animated:false) }
    private func render(animated:Bool) {
        let on = state == .on, r = trackRect
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(0.12)
        track.frame = r
        track.cornerRadius = 10
        track.backgroundColor = (on ? onColor:offColor).cgColor
        knob.frame = NSRect(x:on ? r.maxX-18:r.minX+2,y:r.minY+2,width:16,height:16)
        knob.cornerRadius = 8
        knob.backgroundColor = (on ? knobOn:knobOff).cgColor
        CATransaction.commit()
        setAccessibilityValue(on ? 1:0)
    }
    private func flip() {
        state = state == .on ? .off:.on
        _ = sendAction(action,to:target)
    }
    override func mouseDown(with event:NSEvent) {
        guard isEnabled, let window else { return }
        // Toggle on release inside the control, like a button.
        while let e = window.nextEvent(matching:[.leftMouseUp,.leftMouseDragged]) {
            if e.type == .leftMouseUp {
                if bounds.insetBy(dx:-4,dy:-4).contains(convert(e.locationInWindow,from:nil)) { flip() }
                break
            }
        }
    }
    override var acceptsFirstResponder:Bool { isEnabled }
    override func keyDown(with event:NSEvent) {
        if event.charactersIgnoringModifiers == " " { flip() } else { super.keyDown(with:event) }
    }
    override func performClick(_ sender:Any?) { if isEnabled { flip() } }
    override func accessibilityPerformPress() -> Bool { performClick(nil); return true }
    override var focusRingMaskBounds:NSRect { trackRect }
    override func drawFocusRingMask() { NSBezierPath(roundedRect:trackRect,xRadius:10,yRadius:10).fill() }
}

// The installed font families, listed once in the background at launch so
// that opening Settings does not wait for it.
enum FontList {
    private static var cached:[String]?
    static func warm() {
        DispatchQueue.global(qos:.utility).async {
            let all = CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? []
            let names = all.filter { !$0.hasPrefix(".") }.sorted()
            DispatchQueue.main.async { if !names.isEmpty { cached = names } }
        }
    }
    static var names:[String] { cached ?? NSFontManager.shared.availableFontFamilies.sorted() }
}
#endif
