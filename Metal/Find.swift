#if !BLIND
import AppKit

struct NoteQuery {
    let text:String
    var exactCase = false, whole = false
    func ranges(in string:String,limit:Int = .max) -> [NSRange] {
        guard !text.isEmpty,limit > 0 else { return [] }
        let source = string as NSString
        let term = NSRegularExpression.escapedPattern(for:text)
        let pattern = whole ? #"(?<![\p{L}\p{M}\p{N}_])"# + term + #"(?![\p{L}\p{M}\p{N}_])"# : term
        guard let regex = try? NSRegularExpression(pattern:pattern,options:exactCase ? []:.caseInsensitive) else { return [] }
        var result = [NSRange]()
        regex.enumerateMatches(in:string,range:NSRange(location:0,length:source.length)) { match,_,stop in
            guard let r = match?.range, r.length > 0, source.rangeOfComposedCharacterSequences(for:r) == r else { return }
            result.append(r)
            if result.count >= limit { stop.pointee = true }
        }
        return result
    }
}

final class NoteFindBar: NSView, NSTextFieldDelegate {
    unowned let app:App
    let query = NSTextField(), replacement = NSTextField()
    let count = NSTextField(labelWithString:"")
    private let toggle = NSButton(), matchCase = NSButton(), word = NSButton()
    private let up = NSButton(), down = NSButton(), close = NSButton()
    private let one = NSButton(), all = NSButton()
    private var timer:Timer?
    private var request = 0
    private let queue = DispatchQueue(label:"leaf.find",qos:.userInitiated)
    private var nextAfterUpdate = false
    private var pendingDirection = 0
#if DESIGN
    var barHeight:CGFloat { replacement.isHidden ? 44:80 }
#else
    var barHeight:CGFloat { replacement.isHidden ? 40:74 }
#endif
    init(_ app:App) {
        self.app = app
        super.init(frame:.zero)
        isHidden = true
        for field in [query,replacement] {
            field.delegate = self
            field.bezelStyle = .roundedBezel
            field.font = .systemFont(ofSize:13)
            field.lineBreakMode = .byTruncatingTail
            field.usesSingleLineMode = true
            addSubview(field)
        }
        query.placeholderString = "Find in note"
        replacement.placeholderString = "Replace with"
        count.font = .monospacedDigitSystemFont(ofSize:11,weight:.medium)
        count.textColor = .secondaryLabelColor
        count.alignment = .center
        addSubview(count)
        func button(_ b:NSButton,_ title:String,_ action:Selector,_ symbol:String? = nil) {
            b.target = self
            b.action = action
            b.toolTip = title
            b.setAccessibilityLabel(title)
            b.bezelStyle = .rounded
            if let symbol {
                b.image = NSImage(systemSymbolName:symbol,accessibilityDescription:title)
                b.imagePosition = .imageOnly
                b.isBordered = false
            } else { b.title = title }
            addSubview(b)
        }
        button(toggle,"Show or hide Replace",#selector(expand),"chevron.right")
        button(matchCase,"Match case",#selector(options))
        button(word,"Whole word",#selector(options))
        matchCase.title = "Aa"; word.title = "W"
        for b in [matchCase,word] { b.setButtonType(.pushOnPushOff) }
        button(up,"Previous match",#selector(previous),"chevron.up")
        button(down,"Next match",#selector(next),"chevron.down")
        button(close,"Close search",#selector(dismiss),"xmark")
        button(one,"Replace",#selector(replaceOne))
        button(all,"Replace All",#selector(replaceAll))
#if DESIGN
        // A floating card: borderless fields in tinted wells and flat buttons.
        for field in [query,replacement] {
            field.isBordered = false
            field.isBezeled = false
            field.drawsBackground = false
            field.focusRingType = .none
            field.font = .systemFont(ofSize:13.5)
        }
        query.placeholderString = "Find"
        replacement.placeholderString = "Replace"
        count.alignment = .right
        for b in [matchCase,word,one,all] {
            b.isBordered = false
            b.wantsLayer = true
            b.layer?.cornerRadius = 7
            b.layer?.cornerCurve = .continuous
            b.focusRingType = .none
        }
        all.title = "All"
        for b in [toggle,up,down,close] { b.symbolConfiguration = NSImage.SymbolConfiguration(pointSize:11,weight:.semibold) }
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.35
        layer?.shadowRadius = 14
        layer?.shadowOffset = CGSize(width:0,height:-5)
        layer?.zPosition = 40
#endif
        showReplace(false)
    }
    required init?(coder:NSCoder) { fatalError() }
#if DESIGN
    private var wells:[NSRect] {
        let w = bounds.width, x:CGFloat = 36, width = max(60,w-x-8-134-6)
        return [NSRect(x:x,y:8,width:width,height:28)]+(replacement.isHidden ? []:[NSRect(x:x,y:44,width:width,height:28)])
    }
    // Colours follow the theme and the buttons' state.
    func restyle() {
        let style = app.style
        for field in [query,replacement] { field.textColor = style.fg }
        count.textColor = style.dim
        for b in [toggle,up,down,close] { b.contentTintColor = style.dim }
        for b in [up,down] { b.alphaValue = b.isEnabled ? 1:0.35 }
        func text(_ b:NSButton,_ color:NSColor,_ weight:NSFont.Weight) {
            b.attributedTitle = NSAttributedString(string:b.title,attributes:[.foregroundColor:color,.font:NSFont.systemFont(ofSize:12.5,weight:weight)])
        }
        for b in [matchCase,word] {
            let on = b.state == .on
            b.layer?.backgroundColor = style.fg.withAlphaComponent(on ? 0.20:0).cgColor
            text(b,on ? style.fg:style.dim,on ? .semibold:.medium)
        }
        for b in [one,all] {
            b.layer?.backgroundColor = style.fg.withAlphaComponent(0.09).cgColor
            text(b,style.fg.withAlphaComponent(b.isEnabled ? 1:0.4),.medium)
        }
        needsDisplay = true
    }
#endif
    override var isFlipped:Bool { true }
    override func draw(_ dirtyRect:NSRect) {
#if DESIGN
        let style = app.style
        let card = NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:12,yRadius:12)
        (style.bg.blended(withFraction:0.07,of:style.fg) ?? style.bg).setFill()
        card.fill()
        style.fg.withAlphaComponent(0.13).setStroke()
        card.stroke()
        style.fg.withAlphaComponent(0.06).setFill()
        for well in wells { NSBezierPath(roundedRect:well,xRadius:8,yRadius:8).fill() }
        return
#else
        app.style.side.setFill()
        bounds.fill()
        app.style.line.setFill()
        NSRect(x:0,y:bounds.height-1,width:bounds.width,height:1).fill()
#endif
    }
    override func layout() {
        super.layout()
#if DESIGN
        // Everything sits on an 8-point inset: a well per row on the left and
        // one column of controls, 134 points wide, on the right.
        let width = bounds.width, right = width-8-134
        guard let top = wells.first else { return }
        toggle.frame = NSRect(x:8,y:8,width:24,height:28)
        query.frame = NSRect(x:top.minX+9,y:top.minY+5,width:max(20,top.width-9-70),height:18)
        count.frame = NSRect(x:top.maxX-70,y:top.minY+7,width:62,height:14)
        matchCase.frame = NSRect(x:right,y:9,width:30,height:26)
        word.frame = NSRect(x:right+32,y:9,width:26,height:26)
        up.frame = NSRect(x:right+62,y:8,width:24,height:28)
        down.frame = NSRect(x:right+86,y:8,width:24,height:28)
        close.frame = NSRect(x:right+110,y:8,width:24,height:28)
        replacement.frame = NSRect(x:top.minX+9,y:49,width:max(20,top.width-18),height:18)
        one.frame = NSRect(x:right,y:45,width:78,height:26)
        all.frame = NSRect(x:right+82,y:45,width:52,height:26)
        restyle()
        return
#else
        let w = bounds.width, fieldWidth = max(80,w-304)
        func place(_ v:NSView,_ x:CGFloat,_ width:CGFloat,_ y:CGFloat = 7) {
            v.frame = NSRect(x:x,y:y,width:width,height:26)
        }
        place(toggle,5,26)
        place(query,35,fieldWidth)
        place(count,w-268,91)
        place(matchCase,w-177,41); place(word,w-136,39)
        place(up,w-94,28); place(down,w-65,28); place(close,w-35,28)
        place(replacement,35,fieldWidth,40)
        place(one,w-262,92,40); place(all,w-168,112,40)
#endif
    }
    private func showReplace(_ on:Bool) {
        for v in [replacement,one,all] as [NSView] { v.isHidden = !on }
        toggle.image = NSImage(systemSymbolName:on ? "chevron.down":"chevron.right",accessibilityDescription:"Replace")
        needsLayout = true
    }
    @objc func expand() {
        showReplace(replacement.isHidden)
        app.arrange()
        app.window.makeFirstResponder(replacement.isHidden ? query:replacement)
    }
    func show(replace:Bool) {
        guard let e = app.active?.editor else { return }
        if app.mode == .read { app.setMode(.write) }
        if e.hasMarkedText() { e.unmarkText() }
        let range = e.selectedRange()
        if range.length > 0 && range.length <= 512 {
            let selected = e.buffer.text(range)
            if !selected.contains(where:{ $0.isNewline }) { query.stringValue = selected }
        }
        showReplace(replace)
        isHidden = false
        app.arrange()
        app.window.makeFirstResponder(query)
        query.selectText(nil)
        search(select:true)
    }
    @objc func dismiss() {
        guard !isHidden else { return }
        noteWillChange()
        isHidden = true
        app.arrange()
        app.takeFocus()
    }
    func noteWillChange() {
        timer?.invalidate()
        request += 1
        pendingDirection = 0
        nextAfterUpdate = false
        if !isHidden { app.active?.editor.matches = [] }
    }
    func noteDidChange() { if !isHidden { search(select:false) } }
    func textEdited() {
        let select = nextAfterUpdate
        nextAfterUpdate = false
        search(select:select,delay:select ? 0:0.14)
    }
    @objc func options() {
#if DESIGN
        restyle()
#endif
        search(select:true)
    }
    func controlTextDidChange(_ obj:Notification) { if obj.object as? NSTextField === query { search(select:true) } }
    func control(_ control:NSControl,textView:NSTextView,doCommandBy cmd:Selector) -> Bool {
        switch NSStringFromSelector(cmd) {
        case "cancelOperation:": dismiss()
        case "insertNewline:","insertLineBreak:":
            if control === replacement { replaceOne() }
            else { step(NSApp.currentEvent?.modifierFlags.contains(.shift) == true ? -1:1) }
        case "moveDown:": next()
        case "moveUp:": previous()
        case "insertTab:","insertBacktab:":
            if replacement.isHidden { expand() }
            else { app.window.makeFirstResponder(control === query ? replacement:query) }
        default: return false
        }
        return true
    }
    private func search(select:Bool,delay:Double = 0.045) {
        timer?.invalidate()
        request += 1
        pendingDirection = 0
        guard let note = app.active else { return }
        note.editor.matches = []
        let q = NoteQuery(text:query.stringValue,exactCase:matchCase.state == .on,whole:word.state == .on)
        count.stringValue = q.text.isEmpty ? "":"…"
        for b in [one,all,up,down] { b.isEnabled = false }
#if DESIGN
        restyle()
#endif
        guard !q.text.isEmpty else { return }
        let ticket = request, revision = note.revision
        timer = Timer.scheduledTimer(withTimeInterval:delay,repeats:false) { [weak self,weak note] _ in
            guard let self,let note,self.request == ticket else { return }
            let text = note.editor.string
            self.queue.async { [weak self,weak note] in
                let matches = q.ranges(in:text)
                DispatchQueue.main.async { [weak self,weak note] in
                    guard let self,let note, self.request == ticket, self.app.active === note,
                          note.revision == revision, !note.editor.hasMarkedText() else { return }
                    note.editor.matches = matches
                    for b in [self.one,self.all,self.up,self.down] { b.isEnabled = !matches.isEmpty }
#if DESIGN
                    self.restyle()
#endif
                    if matches.isEmpty { self.count.stringValue = "No results" }
                    else if self.pendingDirection != 0 { self.step(self.pendingDirection) }
                    else if select { self.step(0) }
                    else { self.count.stringValue = "\(matches.count) found" }
                }
            }
        }
    }
    @objc func previous() { step(-1) }
    @objc func next() { step(1) }
    func step(_ direction:Int) {
        if isHidden { show(replace:false); pendingDirection = direction; return }
        guard let e = app.active?.editor,!e.hasMarkedText() else { return }
        let hits = e.matches, selection = e.selectedRange()
        if hits.isEmpty { pendingDirection = direction; return }
        let i:Int
        if direction < 0 { i = hits.lastIndex { $0.location < selection.location } ?? hits.count-1 }
        else {
            let from = direction == 0 ? selection.location:NSMaxRange(selection)
            i = hits.firstIndex { $0.location >= from } ?? 0
        }
        e.setSelectedRange(hits[i])
        count.stringValue = "\(i+1) of \(hits.count)"
    }
    @objc func replaceOne() {
        guard let e = app.active?.editor,!e.hasMarkedText() else { return }
        let range = e.selectedRange()
        guard e.matches.contains(range) else { step(0); return }
        nextAfterUpdate = true
        e.write(replacement.stringValue,over:range)
    }
    @objc func replaceAll() {
        guard let e = app.active?.editor,!e.hasMarkedText(), let first = e.matches.first,let last = e.matches.last else { return }
        // One undoable edit, using the original ranges even if the replacement
        // itself contains the query. Replacement text is always literal.
        let range = NSUnionRange(first,last), value = replacement.stringValue
        let original = e.buffer.text(range) as NSString
        var result = "", start = 0
        for hit in e.matches {
            let end = hit.location-range.location
            result += original.substring(with:NSRange(location:start,length:end-start))
            result += value
            start = end+hit.length
        }
        e.write(result,over:range,select:NSRange(location:first.location,length:value.utf16.count))
    }
}

extension App {
    @objc func findInNote() {
        if let currentPage { currentPage.focusSearch() }
        else { findBar.show(replace:false) }
    }
    @objc func findAndReplace() {
        if let currentPage { currentPage.focusSearch() }
        else { findBar.show(replace:true) }
    }
    @objc func findNextMatch() { if !showingPage { findBar.step(1) } }
    @objc func findPreviousMatch() { if !showingPage { findBar.step(-1) } }
}
#endif
