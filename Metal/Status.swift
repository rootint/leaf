#if DESIGN
import AppKit

// The status pill: a small readout over the bottom right corner of the note.
// Click it, or open Settings, to choose what it shows. Focus mode hides it.

// In the order they appear. A narrow note drops them from the end.
enum PillItem:String,CaseIterable {
    case position, selection, lines, words, characters, reading
    static let standard:[PillItem] = [.position,.selection,.words,.reading]
    var title:String {
        switch self {
        case .position: return "Line and column"
        case .selection: return "Selected characters"
        case .lines: return "Total lines"
        case .words: return "Word count"
        case .characters: return "Character count"
        case .reading: return "Reading time"
        }
    }
    var detail:String {
        switch self {
        case .position: return "Where the caret is, or the number of cursors"
        case .selection: return "Appears only while text is selected"
        case .lines: return "Lines in the note"
        case .words: return "Words in the note, counted when typing pauses"
        case .characters: return "Characters in the note, including spaces and line breaks"
        case .reading: return "Minutes to read the note at 230 words per minute"
        }
    }
}

final class StatusPill:NSView {
    static let height:CGFloat = 24
    static weak var menuItem:NSMenuItem?
    var on = true, items = PillItem.standard
    var corner = NSPoint.zero, limit:CGFloat = 0
    // The last finished count, and the text it belongs to.
    var words = 0, characters = 0
    var counted:(note:ObjectIdentifier,revision:Int)?
    var ticket = 0
    var timer:Timer?
    var ink = NSColor.gray, paper = NSColor.black, edge = NSColor.gray
    var pick:((NSView)->Void)?, pass:((NSEvent)->Void)?
    private let gap:CGFloat = 14, side:CGFloat = 12
    private var widths = [CGFloat](), hovering = false, area:NSTrackingArea?
    private let font = NSFont.monospacedDigitSystemFont(ofSize:11,weight:.medium)
    var texts = [String]() {
        didSet {
            guard texts != oldValue else { return }
            widths = texts.map { ceil(($0 as NSString).size(withAttributes:[.font:font]).width) }
            setAccessibilityLabel((["Status"]+texts).joined(separator:", "))
            needsDisplay = true
        }
    }
    private var shown:Int {
        var n = texts.count
        while n > 1 && width(n) > limit { n -= 1 }
        return n
    }
    private func width(_ n:Int) -> CGFloat { widths.prefix(n).reduce(0,+)+gap*CGFloat(max(0,n-1))+2*side }
    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer = true
        toolTip = "Choose what to show"
        setAccessibilityElement(true)
        setAccessibilityRole(.popUpButton)
    }
    required init?(coder:NSCoder) { fatalError() }
    override var isFlipped:Bool { true }
    override var mouseDownCanMoveWindow:Bool { false }
    func place() {
        let size = NSSize(width:width(shown),height:Self.height)
        let next = NSRect(origin:NSPoint(x:corner.x-size.width,y:corner.y-size.height),size:size)
        if frame != next { frame = next }
    }
    override func setFrameSize(_ size:NSSize) {
        let changed = size != frame.size
        super.setFrameSize(size)
        if changed { needsDisplay = true }
    }
    override func draw(_ dirtyRect:NSRect) {
        let shape = NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:bounds.height/2,yRadius:bounds.height/2)
        paper.setFill()
        shape.fill()
        edge.setStroke()
        shape.stroke()
        let look:[NSAttributedString.Key:Any] = [.font:font,.foregroundColor:hovering ? ink:ink.withAlphaComponent(0.72)]
        // One point above the centre of the line box, which centres the capitals and digits.
        let y = ((bounds.height-ceil(font.ascender-font.descender))/2).rounded()-1
        var x = side
        for i in 0..<shown {
            (texts[i] as NSString).draw(at:NSPoint(x:x,y:y),withAttributes:look)
            x += widths[i]+gap
        }
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        area = NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect],owner:self)
        addTrackingArea(area!)
    }
    override func mouseEntered(with event:NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event:NSEvent) { hovering = false; needsDisplay = true }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.arrow) }
    override func mouseDown(with event:NSEvent) { pick?(self) }
    override func rightMouseDown(with event:NSEvent) { pick?(self) }
    override func accessibilityPerformPress() -> Bool { pick?(self); return true }
    // Scrolling over the pill scrolls the text under it.
    override func scrollWheel(with event:NSEvent) { pass?(event) }
}

extension App {
    func buildPill() {
        let p = design.pill
        canvas.addSubview(p,positioned:.below,relativeTo:design.frame)
        p.pick = { [weak self] view in
            guard let menu = self?.pillMenu() else { return }
            menu.popUp(positioning:nil,at:NSPoint(x:0,y:-menu.size.height-6),in:view)
        }
        p.pass = { [weak self] event in
            guard let self else { return }
            if self.previewing, let preview = self.preview { preview.scrollWheel(with:event) }
            else { self.active?.editor.scrollWheel(with:event) }
        }
    }
    // Every window reads the same settings when it refreshes.
    func refreshPill() {
        let p = design.pill
        p.on = !dict.bool(forKey:"noStatusPill")
        if let saved = dict.stringArray(forKey:"statusPill") { p.items = PillItem.allCases.filter { saved.contains($0.rawValue) } }
        else { p.items = PillItem.standard }
        StatusPill.menuItem?.state = p.on ? .on:.off
        p.ink = style.fg
        p.paper = style.bg.blended(withFraction:style.dark ? 0.07:0.04,of:style.dark ? .white:.black) ?? style.bg
        p.edge = style.fg.withAlphaComponent(0.10)
        p.needsDisplay = true
        updatePill()
        countText(now:true)
    }
    // Space the pill covers at the bottom of the note.
    var pillRoom:CGFloat { design.pill.on && !design.pill.items.isEmpty && !focus ? StatusPill.height+12:0 }

    func arrangePill(_ card:NSRect,bottom:CGFloat) {
        let p = design.pill
        p.corner = NSPoint(x:card.maxX-16,y:bottom-10)
        p.limit = card.width-32
        p.alphaValue = 1-design.motion.state.focus
        placePill()
    }
    private func placePill() {
        let p = design.pill
        p.isHidden = !p.on || p.texts.isEmpty || showingPage || active == nil || (focusVisible && design.motion.state.focus == 1)
        if !p.isHidden { p.place() }
    }
    func updatePill() {
        design.pill.texts = pillTexts()
        placePill()
    }
    private func pillTexts() -> [String] {
        let p = design.pill
        guard p.on, let e = active?.editor else { return [] }
        func number(_ n:Int) -> String { NumberFormatter.localizedString(from:NSNumber(value:n),number:.decimal) }
        func amount(_ n:Int,_ unit:String) -> String { number(n)+" "+unit+(n == 1 ? "":"s") }
        let reading = previewing && mode == .read
        return p.items.compactMap { item in
            switch item {
            case .position:
                if reading { return nil }
                if !e.extras.isEmpty { return amount(e.extras.count+1,"cursor") }
                // The same numbers Go to Line accepts.
                let i = e.buffer.offsets.index(e.head)
                return "Ln \(i+1), Col \(e.head-e.buffer.offsets.before(i)+1)"
            case .selection:
                if reading { return nil }
                let ranges = [e.selectedRange()]+e.extras.map(\.range)
                guard ranges.contains(where:{ $0.length > 0 }) else { return nil }
                // Counting composed characters takes time in a huge selection.
                let total = ranges.reduce(0) { $0+($1.length > 50_000 ? $1.length:e.buffer.text($1).count) }
                return number(total)+" selected"
            case .lines: return amount(e.buffer.lines.count,"line")
            case .words: return p.counted == nil ? nil:amount(p.words,"word")
            case .characters: return p.counted == nil ? nil:amount(p.characters,"character")
            case .reading: return p.counted == nil || p.words == 0 ? nil:"\(max(1,Int((Double(p.words)/230).rounded()))) min read"
            }
        }
    }
    // Count off the main thread, once typing pauses. The old numbers stay until
    // the new ones are ready.
    func countText(now:Bool = false) {
        let p = design.pill
        p.timer?.invalidate()
        guard p.on, !Set(p.items).isDisjoint(with:[.words,.characters,.reading]) else { return }
        if now { startCount(); return }
        p.timer = Timer.scheduledTimer(withTimeInterval:0.3,repeats:false) { [weak self] _ in self?.startCount() }
    }
    private func startCount() {
        let p = design.pill
        guard let n = active else { return }
        let key = (note:ObjectIdentifier(n),revision:n.revision)
        if let done = p.counted, done == key { return }
        p.ticket += 1
        let ticket = p.ticket, text = n.editor.string
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let (words,characters) = App.measure(text)
            DispatchQueue.main.async {
                guard let self, p.ticket == ticket else { return }
                p.words = words
                p.characters = characters
                p.counted = key
                self.updatePill()
            }
        }
    }
    static func measure(_ text:String) -> (words:Int,characters:Int) {
        var words = 0
        text.enumerateSubstrings(in:text.startIndex...,options:[.byWords,.substringNotRequired]) { _,_,_,_ in words += 1 }
        return (words,text.count)
    }

    func pillMenu() -> NSMenu {
        let menu = NSMenu()
        for item in PillItem.allCases {
            let row = menu.addItem(withTitle:item.title,action:#selector(pickPillItem(_:)),keyEquivalent:"")
            row.representedObject = item.rawValue
            row.state = design.pill.items.contains(item) ? .on:.off
            row.target = self
        }
        menu.addItem(.separator())
        let hide = menu.addItem(withTitle:"Hide Status Pill",action:#selector(togglePill),keyEquivalent:"")
        hide.target = self
        return menu
    }
    @objc private func pickPillItem(_ sender:NSMenuItem) {
        guard let item = (sender.representedObject as? String).flatMap(PillItem.init) else { return }
        setPill(item,!design.pill.items.contains(item))
    }
    @objc func togglePill() { setPill(on:!design.pill.on) }
    func setPill(_ item:PillItem,_ enabled:Bool) {
        let next = PillItem.allCases.filter { $0 == item ? enabled:design.pill.items.contains($0) }
        dict.set(next.map(\.rawValue),forKey:"statusPill")
        pillChanged()
    }
    func setPill(on:Bool) {
        dict.set(!on,forKey:"noStatusPill")
        pillChanged()
    }
    private func pillChanged() {
        refreshPill()
        arrangeDesign()
        currentPage?.updateValues()
    }
}
#endif
