import AppKit
import Metal
import QuartzCore

final class Editor: NSView, NSTextInputClient {
    let buffer:LineBuffer
    var layoutEngine:Typesetter
    var note:URL?
    var onEscape:(()->Void)?
    var onScroll:(()->Void)?
    var onChange:(()->Void)?
    let undoStack = UndoManager()
    override var undoManager: UndoManager? { undoStack }
    var string:String { buffer.string }
    var style:Style { layoutEngine.style }
    var head = 0, anchor = 0
    var desiredX:CGFloat?
    var marked = NSRange(location:NSNotFound,length:0)
    var composition:(position:Int,original:String)?
#if !BLIND
    var matches = [NSRange]() { didSet { schedule() } }
    var handlingKey = false
    // Additional selections. The primary one stays in head and anchor.
    var extras = [Caret]()
    var batching = false
    var capture:[Captured]?
    var typing:TypingRun?
    var wiki:WikiCompletion?
#else
    var searchString = ""
#endif
    var scrollY:CGFloat = 0
    private(set) var followsCaret = true
    private var selectingWithMouse = false
    var dragHandle:CGFloat?
#if DESIGN
    let paragraphFade = ParagraphFade()
    // Reports a new caret, selection or text length, at most once per frame.
    var onCaret:(()->Void)?
    private var reported = [Int]()
#endif
    // Focus mode dims every paragraph except the one being edited.
    var dimOthers = false { didSet { if dimOthers != oldValue { schedule() } } }
    // The caret blinks with a short fade. It stays solid for half a second
    // after it moves, and frames are drawn only while its opacity changes.
    private var caretAt = SIMD2<Float>(-1,-1)
    private var blinkStart = 0.0
    private var blinkTimer:Timer?
    private func caretOpacity(at position:SIMD2<Float>) -> Float {
        blinkTimer?.invalidate()
        blinkTimer = nil
        guard style.smoothCaret else { return 1 }
        let now = CACurrentMediaTime()
        if position != caretAt { caretAt = position; blinkStart = now }
        // One cycle: solid 0.55 s, fade out 0.15 s, hidden 0.35 s, fade in 0.15 s.
        let t = (now-blinkStart).truncatingRemainder(dividingBy:1.2)
        let alpha:Double, wait:Double
        if t < 0.55 { alpha = 1; wait = 0.55-t }
        else if t < 0.70 { alpha = 1-(t-0.55)/0.15; wait = 1.0/30 }
        else if t < 1.05 { alpha = 0; wait = 1.05-t }
        else { alpha = (t-1.05)/0.15; wait = 1.0/30 }
        let timer = Timer(timeInterval:max(0.01,wait),repeats:false) { [weak self] _ in
            self?.blinkTimer = nil
            self?.drawFrame()
        }
        RunLoop.main.add(timer,forMode:.common)
        blinkTimer = timer
        return Float(alpha)
    }
    // Focus mode hides line numbers without changing the setting.
    var hideNumbers = false { didSet { if hideNumbers != oldValue { schedule() } } }
#if DESIGN
    // The scroll thumb shows while the view scrolls and fades out afterwards.
    let thumbInset:CGFloat = 5
    private var thumbUntil = 0.0
    private var thumbTimer:Timer?
    private var thumbOpacity:Float {
        if dragHandle != nil { return 1 }
        return Float(max(0,min(1,1-(CACurrentMediaTime()-thumbUntil)/0.25)))
    }
    func flashThumb() {
        thumbUntil = CACurrentMediaTime()+0.8
        thumbTimer?.invalidate()
        thumbTimer = Timer.scheduledTimer(withTimeInterval:0.8,repeats:false) { [weak self] _ in
            // Fade out over a quarter of a second, then stop drawing.
            self?.thumbTimer = Timer.scheduledTimer(withTimeInterval:1.0/60,repeats:true) { timer in
                guard let self else { timer.invalidate(); return }
                if self.dragHandle != nil { return }
                if self.thumbOpacity <= 0 { timer.invalidate() }
                self.drawFrame()
            }
        }
    }
#else
    let thumbInset:CGFloat = 0
#endif
    var padX:CGFloat { textContainerInset.width+5 }
    // Width reserved for line numbers, from the left edge of the view.
    var gutter:CGFloat {
        guard style.lineNumbers && !hideNumbers else { return 0 }
        return CGFloat(max(3,String(buffer.lines.count).count))*layoutEngine.advance+26
    }
    // Left edge of the text. Numbers use the existing margin when it is wide enough.
    var textX:CGFloat { max(padX,gutter) }
    private var layoutX:CGFloat = -1
    // Give the first and last rows enough room to reach the middle.
    var padY:CGFloat { style.typewriter ? max(0,(bounds.height-lineH)/2):textContainerInset.height }
    var lineH:CGFloat { layoutEngine.height }
    // Height hidden at the bottom by the status pill. The last line scrolls clear of it.
    var covered:CGFloat = 0 {
        didSet {
            guard covered != oldValue else { return }
            if !style.typewriter { scrollY = min(scrollY,maxY) }
            schedule()
        }
    }
    var maxY:CGFloat { max(0,padY+max(padY,covered)+CGFloat(buffer.visual.total)*lineH-bounds.height) }
    var scrollFraction:CGFloat { scrollY/max(1,maxY) }
    var textContainerInset = NSSize(width:28,height:24) {
        didSet { if textContainerInset != oldValue { resized() } }
    }
    private var screen:CAMetalLayer { layer as! CAMetalLayer }
    private var drawing = false, again = false, scheduled = false
    private var wheelPending = false
    private var tiles = [Tile]()
    private var thumb:NSRect = .zero
    // Empty space kept to the right of the text. Focus mode uses it so the
    // view can reach the window's edge and put the scroll bar there.
    var rightMargin:CGFloat = 0 { didSet { if rightMargin != oldValue { resized() } } }
    var lastTileCount:Int { tiles.count }
    var frames = 0
    var drawnGlyphs = 0
    var isActive:Bool { window?.firstResponder === self && window?.isKeyWindow == true }
    override var isFlipped:Bool { true }
    override var isOpaque:Bool { true }
    override var acceptsFirstResponder:Bool { true }
    override func makeBackingLayer() -> CALayer {
        let surface = CAMetalLayer()
        surface.device = Painter.shared.device
        surface.pixelFormat = .bgra8Unorm
        surface.framebufferOnly = true
        surface.isOpaque = true
        // The compositor can still hold two surfaces after GPU completion.
        // Leave a third available so nextDrawable needn't stall input. The
        // drawing flag still limits this editor to one GPU job at a time.
        surface.maximumDrawableCount = 3
        surface.presentsWithTransaction = false
        surface.displaySyncEnabled = !Style.defaults.bool(forKey:"unsyncedMetal")
        surface.colorspace = CGColorSpace(name:CGColorSpace.sRGB)
        return surface
    }
    init(_ text:String, _ style:Style) {
        let b = LineBuffer(text)
        buffer = b
        layoutEngine = Typesetter(b,style)
        super.init(frame:NSRect(x:0,y:0,width:720,height:540))
        wantsLayer = true
        undoStack.levelsOfUndo = 300
        registerForDraggedTypes([.fileURL])
        setAccessibilityElement(true)
        setAccessibilityRole(.textArea)
        setAccessibilityLabel("Markdown editor")
        resized()
    }
    required init?(coder:NSCoder) { fatalError() }
    override func accessibilityValue() -> Any? { string }
    override func accessibilitySelectedTextRange() -> NSRange { selectedRange() }
    override func accessibilitySelectedText() -> String? { buffer.text(selectedRange()) }
    override func accessibilityNumberOfCharacters() -> Int { buffer.count }
    override func accessibilityString(for range:NSRange) -> String? { buffer.text(buffer.valid(range)) }
    override func setAccessibilitySelectedTextRange(_ range:NSRange) { setSelectedRange(range) }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        wheelPending = false
        NotificationCenter.default.removeObserver(self)
        if let window {
            for name in [NSWindow.didBecomeKeyNotification,NSWindow.didResignKeyNotification,NSWindow.didChangeOcclusionStateNotification,NSWindow.didEndLiveResizeNotification] {
                NotificationCenter.default.addObserver(self,selector:#selector(changedWindow),name:name,object:window)
            }
            resized()
        } else {
#if DESIGN
            paragraphFade.clock.finish()
#endif
            if let metal = layer as? CAMetalLayer { metal.drawableSize = CGSize(width:1,height:1) }
            tiles.removeAll()
        }
    }
    @objc func changedWindow() { schedule() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); resized() }
    override func viewDidUnhide() { super.viewDidUnhide(); schedule() }
    override func becomeFirstResponder() -> Bool { schedule(); return true }
    override func resignFirstResponder() -> Bool {
#if !BLIND
        wiki?.dismiss()
#endif
        if hasMarkedText() { unmarkText(); inputContext?.discardMarkedText() }
        schedule()
        return true
    }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.iBeam) }
    override func setFrameSize(_ newSize:NSSize) {
        guard frame.size != newSize else { return }
        super.setFrameSize(newSize)
        resized()
    }
    func setDisplaySync(_ enabled:Bool) {
        screen.displaySyncEnabled = enabled
        schedule()
    }
    func apply(_ newStyle:Style) {
        let leavingTypewriter = style.typewriter && !newStyle.typewriter
        let oldPadding = padY
        layoutEngine = Typesetter(buffer,newStyle)
        if leavingTypewriter { scrollY = max(0,scrollY+padY-oldPadding) }
        resized()
        scrollRangeToVisible(selectedRange())
    }
    // A pane transition changes the size and both margins together. Reflow once.
    // Its picture joins the same Core Animation commit as the new frame.
    // Otherwise the old picture is stretched over the new frame for a refresh.
    private var settingViewport = false
    private(set) var joiningCommit = false
    func configureViewport(size:NSSize,inset:NSSize,right:CGFloat) {
        guard size != frame.size || inset != textContainerInset || right != rightMargin else { return }
        settingViewport = true
        setFrameSize(size)
        rightMargin = right
        textContainerInset = inset
        settingViewport = false
        if let window, window.isVisible, !window.inLiveResize, !isHiddenOrHasHiddenAncestor {
            joiningCommit = true
            needsLayout = true
        }
        resized()
    }
    // AppKit lays views out just before it commits their frames.
    override func layout() {
        super.layout()
        guard joiningCommit else { return }
        if scheduled { drawFrame() }
        joiningCommit = false
    }
    private func resized() {
        guard !settingViewport else { return }
        guard let surface = layer as? CAMetalLayer, bounds.width > 0, bounds.height > 0 else { return }
        let factor = window?.backingScaleFactor ?? 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.contentsScale = factor
        surface.drawableSize = CGSize(width:(bounds.width*factor).rounded(),height:(bounds.height*factor).rounded())
        surface.backgroundColor = style.bg.cgColor
        CATransaction.commit()
        layoutX = textX
        layoutEngine.resize(bounds.width-textX-padX-3-rightMargin)
        if style.typewriter && followsCaret { centerCaret() }
        else { scrollY = min(scrollY,maxY) }
        schedule()
    }
    func schedule() {
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self, self.scheduled else { return }
            self.drawFrame()
        }
    }
    func drawFrame() {
        scheduled = false
        guard let window, !isHiddenOrHasHiddenAncestor, bounds.width > 1, bounds.height > 1, !window.isMiniaturized else { return }
        // A spare drawable lets a layout change draw over a frame in flight.
        if drawing && !joiningCommit { again = true; return }
        if screen.presentsWithTransaction != joiningCommit { screen.presentsWithTransaction = joiningCommit }
        if layoutX != textX { resized() }
        if wheelPending {
            wheelPending = false
            scrollY = settled(scrollY)
#if DESIGN
            flashThumb()
#endif
            onScroll?()
        }
        let gpu = Painter.shared, factor = window.backingScaleFactor
        let atlas = gpu.atlas
        atlas.prepare(factor)
        let accent = style.accent.rgba
        let selection = selectedRange()
        let caret = layoutEngine.locate(head)
        let first = buffer.visual.index(Int(max(0,scrollY-padY)/lineH))
        let x = Float((textX*factor).rounded())
        let numberRight = textX-16
        let h = Float((lineH*factor).rounded())
        let selectionColor = style.selection.rgba
        let lineColor = style.currentLine?.rgba
        let width = Float((bounds.width*factor).rounded())
        let px = Float(factor)
        tiles.removeAll(keepingCapacity:true)
        var rowTop = padY+CGFloat(buffer.visual.before(first))*lineH-scrollY
        var caretTop:Float?
        // The block of non-blank lines around the selection stays bright.
        var bright = 0...Int.max
        let dimmed = Float(100-style.focusDim)/100
        if dimOthers && style.focusDim > 0 {
            func blank(_ i:Int) -> Bool { (buffer.lines[i].body as String).allSatisfy { $0 == " " || $0 == "\t" } }
            var lo = buffer.offsets.index(selection.location), hi = buffer.offsets.index(max(selection.location,NSMaxRange(selection)-1))
            var steps = 0
            while lo > 0 && steps < 2000 && !blank(lo) && !blank(lo-1) { lo -= 1; steps += 1 }
            steps = 0
            while hi+1 < buffer.lines.count && steps < 2000 && !blank(hi) && !blank(hi+1) { hi += 1; steps += 1 }
            bright = lo...max(lo,hi)
        }
#if DESIGN
        paragraphFade.update(self,bright:bright,dim:dimOthers ? dimmed:1)
#endif
#if !BLIND
        let others = extras.map { (range:$0.range,at:layoutEngine.locate($0.head)) }
        var otherCarets = [Tile]()
        var matchIndex = 0, high = matches.count
        let from = buffer.offsets.before(first)
        while matchIndex < high {
            let mid = (matchIndex+high)/2
            if NSMaxRange(matches[mid]) <= from { matchIndex = mid+1 } else { high = mid }
        }
#endif
        outer: for i in first..<buffer.lines.count {
            let start = buffer.offsets.before(i)
            let lines = layoutEngine.rows(i)
#if DESIGN
            let opacity = paragraphFade.opacity(i)
#else
            let opacity:Float = bright.contains(i) ? 1:dimmed
#endif
            let skip = max(0,Int((-rowTop)/lineH))
            if skip > 0 { rowTop += CGFloat(min(skip,lines.count))*lineH }
            for j in min(skip,lines.count)..<lines.count {
                if rowTop > bounds.height { break outer }
                let row = lines[j]
                let y = Float((rowTop*factor).rounded())
                let lower = start+row.range.location
                let upper = start+NSMaxRange(row.range)
                if i == caret.line && j == caret.sub { caretTop = y }
                if let c = lineColor, i == caret.line { tiles.append(Tile(0,y,width-Float(rightMargin*factor),h,c)) }
                if j == 0 && style.lineNumbers && !hideNumbers {
                    let n = layoutEngine.number(i+1,current:i == caret.line)
                    let nx = Float(((numberRight-n.width)*factor).rounded())
                    n.emit(atlas,origin:SIMD2(nx,y+Float(layoutEngine.baseline)*px),into:&tiles)
                }
#if !BLIND
                while matchIndex < matches.count && NSMaxRange(matches[matchIndex]) <= lower { matchIndex += 1 }
                var idx = matchIndex
                while idx < matches.count && matches[idx].location < upper {
                    let match = matches[idx]
                    let a = row.x(max(lower,match.location)-start)
                    let b = row.x(min(upper,NSMaxRange(match))-start)
                    tiles.append(Tile(x+Float(min(a,b))*px,y,max(1,Float(abs(b-a))*px),h,Vec4(0.94,0.64,0.12,match == selection ? 0.62:0.29)))
                    idx += 1
                }
#endif
                if selection.length > 0 && selection.location <= upper && NSMaxRange(selection) > lower {
                    let a = row.x(max(lower,selection.location)-start)
                    let b = NSMaxRange(selection) > upper ? row.width+layoutEngine.advance*0.48:row.x(NSMaxRange(selection)-start)
                    tiles.append(Tile(x+Float(min(a,b))*px,y,max(1,Float(abs(b-a))*px),h,selectionColor))
                }
#if !BLIND
                for o in others {
                    if o.range.length > 0 && o.range.location <= upper && NSMaxRange(o.range) > lower {
                        let a = row.x(max(lower,o.range.location)-start)
                        let b = NSMaxRange(o.range) > upper ? row.width+layoutEngine.advance*0.48:row.x(NSMaxRange(o.range)-start)
                        tiles.append(Tile(x+Float(min(a,b))*px,y,max(1,Float(abs(b-a))*px),h,selectionColor))
                    } else if o.range.length == 0 && o.at.line == i && o.at.sub == j {
                        otherCarets.append(Tile(x+Float((o.at.x*factor).rounded()),y+2,ceil(1.4*px),h-4,style.caret.rgba))
                    }
                }
#endif
                let glyphs = tiles.count
                row.emit(atlas,origin:SIMD2(x,y+Float(layoutEngine.baseline)*px),into:&tiles)
                if opacity < 1 { for k in glyphs..<tiles.count { tiles[k].color.w *= opacity } }
                if hasMarkedText() && marked.location <= upper && NSMaxRange(marked) > lower {
                    let a = row.x(max(lower,marked.location)-start)
                    let b = row.x(min(upper,NSMaxRange(marked))-start)
                    tiles.append(Tile(x+Float(min(a,b))*px,y+h-3,Float(abs(b-a))*px,2,accent))
                }
                rowTop += lineH
            }
        }
        drawnGlyphs = tiles.count
#if !BLIND
        if isActive { tiles += otherCarets }
#endif
        if let y = caretTop, isActive && (head == anchor || hasMarkedText()) {
            // Content coordinates, so scrolling alone does not restart the blink.
            let cx = x+Float((caret.x*factor).rounded())
            var color = style.caret.rgba
            color.w *= caretOpacity(at:SIMD2(cx,y+Float((scrollY*factor).rounded())))
            if color.w > 0 { tiles.append(Tile(cx,y+2,ceil(1.4*px),h-4,color)) }
        } else {
            blinkTimer?.invalidate()
            blinkTimer = nil
        }
        if maxY > 0 {
            let height = max(24,bounds.height*bounds.height/(maxY+bounds.height))
#if DESIGN
            thumb = NSRect(x:bounds.width-8,y:thumbInset+(bounds.height-2*thumbInset-height)*scrollFraction,width:4,height:height)
#else
            thumb = NSRect(x:bounds.width-6,y:(bounds.height-height)*scrollFraction,width:4,height:height)
#endif
#if DESIGN
            // A capsule: one tile for the straight part and a tile per pixel
            // row for each rounded end.
            let color = Vec4(accent.x,accent.y,accent.z,0.2*thumbOpacity)
            let x0 = (Float(thumb.minX)*px).rounded(), y0 = (Float(thumb.minY)*px).rounded()
            let tw = (4*px).rounded(), th = max(tw,(Float(height)*px).rounded()), r = tw/2
            let rows = Int(r)
            if color.w > 0 { tiles.append(Tile(x0,y0+Float(rows),tw,th-2*Float(rows),color)) }
            for k in 0..<(color.w > 0 ? rows:0) {
                let d = r-Float(k)-0.5
                let half = (r*r-d*d).squareRoot().rounded()
                guard half > 0 else { continue }
                tiles.append(Tile(x0+r-half,y0+Float(k),2*half,1,color))
                tiles.append(Tile(x0+r-half,y0+th-1-Float(k),2*half,1,color))
            }
#else
            tiles.append(Tile(Float(thumb.minX)*px,Float(thumb.minY)*px,4*px,Float(height)*px,Vec4(accent.x,accent.y,accent.z,0.25)))
#endif
        } else { thumb = .zero }
        if atlas.overflow && atlas.width < 4096 { drawFrame(); return }
        drawing = true
        let ok = gpu.submit(screen,tiles,bg:style.bg.rgba) { [weak self] in
            guard let self else { return }
            self.drawing = false
            if self.again { self.again = false; self.drawFrame() }
        }
        if ok { frames += 1 } else { drawing = false }
#if DESIGN
        let state = [head,anchor,buffer.count]+extras.flatMap { [$0.anchor,$0.head] }
        if state != reported { reported = state; onCaret?() }
#endif
    }
    private func centerCaret() {
        let caret = layoutEngine.locate(head)
        // Unseen paragraphs have estimated heights. Measure only those above
        // the caret that will be visible, then use the updated row index.
        var needed = Int(ceil(padY/lineH))-caret.sub
        var i = caret.line
        while needed > 0 && i > 0 {
            i -= 1
            needed -= layoutEngine.rows(i).count
        }
        scrollY = CGFloat(buffer.visual.before(caret.line)+caret.sub)*lineH
    }
    func scrollRangeToVisible(_ r:NSRange) {
        wheelPending = false
        let target = r == selectedRange() ? head:r.location
        if style.typewriter {
            followsCaret = !selectingWithMouse && target == head
            if followsCaret {
                centerCaret()
                onScroll?()
                return
            }
        }
        let y = padY+CGFloat(layoutEngine.locate(target).visual)*lineH
        if y-scrollY < 2 { scrollY = max(0,y-lineH) }
        else if y+lineH > scrollY+bounds.height-max(2,covered) { scrollY = y+lineH*2-bounds.height+covered }
        scrollY = settled(scrollY)
        onScroll?()
    }
    // Row counts of unvisited paragraphs are estimates. Measure what the target
    // viewport shows before clamping, so the end of the document stays reachable.
    private func settled(_ y:CGFloat) -> CGFloat {
        var target = y.clamped(0...maxY)
        for _ in 0..<12 {
            let before = buffer.visual.total
            var i = buffer.visual.index(Int(max(0,target-padY)/lineH))
            var covered = CGFloat(buffer.visual.before(i))*lineH+padY
            while i < buffer.lines.count && covered < target+bounds.height {
                covered += CGFloat(layoutEngine.rows(i).count)*lineH
                i += 1
            }
            if buffer.visual.total == before { break }
            target = y.clamped(0...maxY)
        }
        return target
    }
    func scrollTo(_ y:CGFloat) {
        wheelPending = false
        followsCaret = false
#if DESIGN
        let before = scrollY
        scrollY = settled(y)
        if scrollY != before { flashThumb() }
#else
        scrollY = settled(y)
#endif
        drawFrame()
        onScroll?()
    }
    override func scrollWheel(with e:NSEvent) {
        scrollWheel(by:-e.scrollingDeltaY*(e.hasPreciseScrollingDeltas ? 1:lineH*2))
    }
    func scrollWheel(by delta:CGFloat) {
        guard delta != 0 else { return }
        // Submit immediately in either window mode. If the GPU is busy,
        // drawFrame coalesces further deltas into the next frame and syncs
        // the preview once, using the latest position.
        let next = (scrollY+delta).clamped(0...maxY)
        guard next != scrollY else { return }
        followsCaret = false
        scrollY = next
        wheelPending = true
        drawFrame()
    }
    func characterIndexForInsertion(at point:NSPoint) -> Int {
        let y = Int(floor((point.y+scrollY-padY)/lineH))
        return layoutEngine.position(y,x:point.x-textX)
    }
#if !BLIND
    override func menu(for event:NSEvent) -> NSMenu? {
        selectingWithMouse = true
        defer { selectingWithMouse = false }
        return editingMenu(at:convert(event.locationInWindow,from:nil))
    }
#endif
    override func mouseDown(with event:NSEvent) {
#if !BLIND
        wiki?.dismiss()
        if event.modifierFlags.contains(.command), followWiki(at:convert(event.locationInWindow,from:nil)) { return }
#endif
        window?.makeFirstResponder(self)
        inputContext?.discardMarkedText()
        unmarkText()
        let point = convert(event.locationInWindow,from:nil)
        if maxY > 0 && point.x > bounds.maxX-10 {
            dragHandle = thumb.insetBy(dx:-10,dy:0).contains(point) ? point.y-thumb.minY:thumb.height/2
            mouseDragged(with:event)
            return
        }
        selectingWithMouse = true
        defer { selectingWithMouse = false }
        let pos = characterIndexForInsertion(at:point)
#if !BLIND
        typing = nil
        if event.modifierFlags.contains(.option) && event.clickCount == 1 { toggleCaret(at:pos); return }
#endif
        let i = buffer.offsets.index(pos)
        let start = buffer.offsets.before(i), line = buffer.lines[i]
        if event.clickCount >= 3 { setSelectedRange(NSRange(location:start,length:line.count)) }
        else if event.clickCount == 2 && line.body.length > 0 {
            let k = min(line.body.length-1,pos-start)
            let char = line.body.rangeOfComposedCharacterSequence(at:k)
            let local = word(at:k,in:line.body) ?? char
            setSelectedRange(NSRange(location:start+local.location,length:local.length))
        } else { move(to:pos,extend:event.modifierFlags.contains(.shift)) }
    }
    override func mouseDragged(with event:NSEvent) {
        let pt = convert(event.locationInWindow,from:nil)
        if let dy = dragHandle { scrollTo((pt.y-dy-thumbInset)*maxY/max(1,bounds.height-2*thumbInset-thumb.height)); return }
#if !BLIND
        if event.modifierFlags.contains(.option) && !extras.isEmpty { return }
#endif
        if pt.y < 0 { scrollY = max(0,scrollY+pt.y) }
        if pt.y > bounds.height { scrollY = min(maxY,scrollY+pt.y-bounds.height) }
        selectingWithMouse = true
        defer { selectingWithMouse = false }
        move(to:characterIndexForInsertion(at:pt),extend:true)
    }
#if DESIGN
    override func mouseUp(with event:NSEvent) { if dragHandle != nil { dragHandle = nil; flashThumb() } }
#else
    override func mouseUp(with event:NSEvent) { dragHandle = nil }
#endif
    // A picture becomes an image link in the text. Any note dropped here opens
    // as a tab, the same as a drop anywhere else in the window.
    override func draggingEntered(_ sender:NSDraggingInfo) -> NSDragOperation {
        if picture(sender) != nil { return .link }
#if BLIND
        return []
#else
        return App.notes(in:sender.draggingPasteboard).isEmpty ? []:.copy
#endif
    }
    private func picture(_ sender:NSDraggingInfo) -> URL? {
        guard let file = (sender.draggingPasteboard.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL])?.first,
              ["png","jpg","jpeg","webp","gif","heic","tif","tiff","bmp"].contains(file.pathExtension.lowercased()) else { return nil }
        return file
    }
    override func performDragOperation(_ sender:NSDraggingInfo) -> Bool {
        guard let file = picture(sender) else {
#if BLIND
            return false
#else
            return (window?.delegate as? App)?.openDropped(App.notes(in:sender.draggingPasteboard)) ?? false
#endif
        }
        let folder = note?.deletingLastPathComponent().path ?? ""
        let path = file.path.hasPrefix(folder + "/") ? String(file.path.dropFirst(folder.count + 1)) : file.path
        let label = file.deletingPathExtension().lastPathComponent.replacingOccurrences(of:"]",with:"\\]")
        let escaped = path.addingPercentEncoding(withAllowedCharacters:.urlPathAllowed) ?? path
        insertText("![\(label)](<\(escaped)>)",replacementRange:NSRange(location:characterIndexForInsertion(at:convert(sender.draggingLocation,from:nil)),length:0))
        return true
    }
    override func keyDown(with event:NSEvent) {
        NSCursor.setHiddenUntilMouseMoves(true)
#if !BLIND
        if let wiki, wiki.handle(event) { return }
        handlingKey = true
        defer { handlingKey = false }
#endif
        interpretKeyEvents([event])
#if !BLIND
        if wiki != nil || event.characters == "[" { updateWiki() }
#endif
    }
    override func doCommand(by selector:Selector) {
        if !handle(NSStringFromSelector(selector)) { super.doCommand(by:selector) }
    }
    override func selectAll(_ sender: Any?) { setSelectedRange(NSRange(location:0,length:buffer.count)) }
#if !BLIND
    override func cancelOperation(_ sender:Any?) { if !collapseCarets() { onEscape?() } }
#else
    override func cancelOperation(_ sender:Any?) { onEscape?() }
#endif
    override func deleteBackward(_ sender:Any?) { erase(-1) }
    override func deleteForward(_ sender:Any?) { erase(1) }
#if !BLIND
    override func insertNewline(_ sender:Any?) { continueLine() }
    override func insertTab(_ sender:Any?) { smartTab(back:false) }
    override func insertBacktab(_ sender:Any?) { smartTab(back:true) }
#else
    override func insertNewline(_ sender:Any?) { insertText(buffer.lineEnding,replacementRange:selectedRange()) }
    override func insertTab(_ sender:Any?) { insertText("\t",replacementRange:selectedRange()) }
#endif
}
