#if !BLIND
import AppKit

enum LineCommand:Int,CaseIterable {
    case up, down, duplicate, delete, select
    var binding:(String,String,NSEvent.ModifierFlags) {
        switch self {
        case .up: return ("Move Line Up","\u{F700}",[.command,.control])
        case .down: return ("Move Line Down","\u{F701}",[.command,.control])
        case .duplicate: return ("Duplicate Line","d",[.command,.shift])
        case .delete: return ("Delete Line","k",[.command,.shift])
        case .select: return ("Select Line","l",.command)
        }
    }
    static func fill(_ menu:NSMenu) {
        for cmd in allCases {
            let (title,key,flags) = cmd.binding
            let item = menu.addItem(withTitle:title,action:#selector(Editor.lineCommand(_:)),keyEquivalent:key)
            item.keyEquivalentModifierMask = flags
            item.tag = cmd.rawValue
        }
    }
}

extension Editor {
    // Paragraphs touched by the selection. A selection that ends at the
    // start of a line does not include that line.
    private func selectedLines() -> ClosedRange<Int> {
        let r = selectedRange()
        let first = buffer.offsets.index(r.location)
        return first...max(first,buffer.offsets.index(max(r.location,NSMaxRange(r)-1)))
    }
    @objc func lineCommand(_ sender:NSMenuItem) {
        guard let cmd = LineCommand(rawValue:sender.tag) else { return }
        run(cmd)
    }
    func run(_ cmd:LineCommand) {
        unmarkText()
        collapseCarets()
        typing = nil
        let r = selectedRange(), lines = selectedLines()
        let first = lines.lowerBound, last = lines.upperBound
        let start = buffer.offsets.before(first)
        let bodyEnd = buffer.offsets.before(last)+buffer.lines[last].body.length
        switch cmd {
        case .up,.down:
            // Reorder the line bodies. Line endings stay where they are, so a
            // final line without a newline keeps that property.
            let other = cmd == .up ? first-1:last+1
            guard buffer.lines.indices.contains(other) else { NSSound.beep(); return }
            let a = min(other,first), b = max(other,last)
            var bodies = (a...b).map { buffer.lines[$0].body as String }
            let endings = (a...b).map { buffer.lines[$0].ending }
            if cmd == .up { bodies.append(bodies.removeFirst()) } else { bodies.insert(bodies.removeLast(),at:0) }
            var text = ""
            for i in bodies.indices { text += bodies[i]; if i+1 < bodies.count { text += endings[i] } }
            let from = buffer.offsets.before(a)
            let range = NSRange(location:from,length:buffer.offsets.before(b)+buffer.lines[b].body.length-from)
            let shift = cmd == .up ? from-start : bodies[0].utf16.count+endings[0].utf16.count
            write(text,over:range,select:NSRange(location:r.location+shift,length:r.length))
        case .duplicate:
            if r.length > 0 {
                let text = buffer.text(r)
                write(text,over:NSRange(location:NSMaxRange(r),length:0),select:NSRange(location:NSMaxRange(r),length:r.length))
            } else {
                let body = buffer.lines[first].body as String, nl = buffer.lineEnding
                write(nl+body,over:NSRange(location:bodyEnd,length:0),select:NSRange(location:r.location+body.utf16.count+nl.utf16.count,length:0))
            }
        case .delete:
            var from = start, to = bodyEnd+buffer.lines[last].ending.utf16.count
            if last == buffer.lines.count-1 && first > 0 { from -= buffer.lines[first-1].ending.utf16.count }
            if to == from { to = bodyEnd }
            guard to > from else { return }
            write("",over:NSRange(location:from,length:to-from),select:NSRange(location:min(start,from),length:0))
            let i = buffer.offsets.index(head)
            move(to:buffer.offsets.before(i))
        case .select:
            let end = bodyEnd+buffer.lines[last].ending.utf16.count
            var range = NSRange(location:start,length:end-start)
            // Already whole lines: extend by the next line.
            if range == r, last+1 < buffer.lines.count { range.length += buffer.lines[last+1].count }
            anchor = range.location
            head = buffer.clamp(NSMaxRange(range))
            desiredX = nil
            scrollRangeToVisible(NSRange(location:head,length:0))
            drawFrame()
        }
    }
    // Accepts "12" or "12:5". Lines and columns start at 1.
    @discardableResult func goToLine(_ input:String) -> Bool {
        let parts = input.trimmingCharacters(in:.whitespaces).split(separator:":",omittingEmptySubsequences:false)
        guard let first = parts.first, let line = Int(first.trimmingCharacters(in:.whitespaces)), line >= 1 else { return false }
        let column = parts.count > 1 ? Int(parts[1].trimmingCharacters(in:.whitespaces)) ?? 1:1
        let i = min(line,buffer.lines.count)-1
        let length = buffer.lines[i].body.length
        collapseCarets()
        typing = nil
        move(to:buffer.offsets.before(i)+min(max(0,column-1),length))
        if style.typewriter { return true }
        // Centre the target instead of leaving it at the edge of the view.
        let y = padY+CGFloat(layoutEngine.locate(head).visual)*lineH
        scrollTo(y-bounds.height/2+lineH/2)
        return true
    }
}

extension App {
    @objc func goToLine() {
        guard !showingPage, let e = active?.editor else { NSSound.beep(); return }
        if mode == .read { setMode(.write) }
        let alert = NSAlert()
        alert.messageText = "Go to Line"
        alert.informativeText = "Line number, or line:column. This note has \(e.buffer.lines.count) lines."
        let field = NSTextField(frame:NSRect(x:0,y:0,width:220,height:24))
        field.stringValue = String(e.buffer.offsets.index(e.head)+1)
        alert.accessoryView = field
        alert.addButton(withTitle:"Go")
        alert.addButton(withTitle:"Cancel")
        alert.window.initialFirstResponder = field
        alert.window.appearance = window.appearance
        guard alert.runModal() == .alertFirstButtonReturn else { takeFocus(); return }
        if !e.goToLine(field.stringValue) { NSSound.beep() }
        takeFocus()
    }
}
#endif
