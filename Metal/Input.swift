import AppKit

extension Editor {
    func selectedRange() -> NSRange { NSRange(location:min(head,anchor),length:abs(head-anchor)) }
    func setSelectedRange(_ range:NSRange) {
        let r = buffer.valid(range)
        anchor = r.location
        move(to:NSMaxRange(r),extend:true)
    }
    func move(to position:Int,extend:Bool = false,vertical:Bool = false) {
        if !vertical { desiredX = nil }
        head = buffer.clamp(position)
        if !extend { anchor = head }
#if !BLIND
        if batching { return }
        extras.removeAll()
#endif
        scrollRangeToVisible(selectedRange())
        drawFrame()
    }
    func markedRange() -> NSRange { marked }
    func hasMarkedText() -> Bool { marked.location != NSNotFound }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [.underlineStyle,.markedClauseSegment] }
    private func plain(_ value:Any) -> String { (value as? NSAttributedString)?.string ?? (value as? String ?? "") }
    private func replacement(_ r:NSRange) -> NSRange {
        if r.location != NSNotFound { return buffer.valid(r) }
        return hasMarkedText() ? marked : selectedRange()
    }
    private func record(_ range:NSRange, undo:String) {
        undoStack.registerUndo(withTarget:self) { editor in
            editor.edit(range,undo)
        }
    }
    func edit(_ range:NSRange,_ text:String,original:String? = nil,select:NSRange? = nil) {
#if !BLIND
        if capture != nil { capture!.append(Captured(range:range,text:text,select:select)); return }
#endif
        let removed = original ?? buffer.text(range)
        let inserted = NSRange(location:range.location,length:text.utf16.count)
#if !BLIND
        if !extendTyping(range,text,removed:removed,composed:original != nil) { record(inserted,undo:removed) }
#else
        record(inserted,undo:removed)
#endif
        buffer.replace(range,with:text)
        marked = NSRange(location:NSNotFound,length:0)
        composition = nil
#if !BLIND
        if batching { return } // multi installs all carets and notifies once.
#endif
        // Install the final selection before scrolling, drawing or notifying observers.
        // Paired delimiters should never show the caret after the closing character.
        if let select { setSelectedRange(select) }
        else { move(to:buffer.clamp(NSMaxRange(inserted),forward:true)) }
        onChange?()
    }
    func insertText(_ value:Any,replacementRange:NSRange) {
        insertText(value,replacementRange:replacementRange,select:nil)
    }
    func insertText(_ value:Any,replacementRange:NSRange,select:NSRange?) {
#if !BLIND
        // Typed input goes to every cursor. An edit of an explicit range,
        // such as replace or a line command, belongs to that range alone.
        if !extras.isEmpty && !batching && capture == nil && replacementRange.location != NSNotFound && replacementRange != selectedRange() { extras.removeAll() }
        if !extras.isEmpty && !batching && capture == nil {
            multi { self.insertText(value,replacementRange:NSRange(location:NSNotFound,length:0)) }
            return
        }
#endif
        let r = replacement(replacementRange)
        let saved = composition
#if !BLIND
        if handlingKey && saved == nil && r == selectedRange() && pairedKey(plain(value)) { return }
#endif
        edit(r,plain(value),original:saved?.position == r.location ? saved?.original:nil,select:select)
    }
    func setMarkedText(_ value:Any,selectedRange:NSRange,replacementRange:NSRange) {
#if !BLIND
        collapseCarets()
        typing = nil
#endif
        let r = replacement(replacementRange)
        if composition == nil { composition = (r.location,buffer.text(r)) }
        let text = plain(value)
        buffer.replace(r,with:text)
        marked = NSRange(location:r.location,length:text.utf16.count)
        let local = min(marked.length,selectedRange.location)
        anchor = marked.location+local
        move(to:marked.location+min(marked.length,local+min(marked.length,selectedRange.length)),extend:true)
        if text.isEmpty { unmarkText() }
    }
    func unmarkText() {
        guard let c = composition else { return }
        record(marked,undo:c.original)
        composition = nil
        marked = NSRange(location:NSNotFound,length:0)
        drawFrame()
        onChange?()
    }
    func attributedSubstring(forProposedRange range:NSRange,actualRange:NSRangePointer?) -> NSAttributedString? {
        guard range.location <= buffer.count else { return nil }
        let r = buffer.valid(range)
        actualRange?.pointee = r
        return NSAttributedString(string:buffer.text(r),attributes:style.text)
    }
    func firstRect(forCharacterRange range:NSRange,actualRange:NSRangePointer?) -> NSRect {
        guard let window else { return .zero }
        let r = buffer.valid(range)
        let pos = layoutEngine.locate(r.location)
        let start = buffer.offsets.before(pos.line)
        let end = min(NSMaxRange(r),start+NSMaxRange(pos.row.range))
        actualRange?.pointee = NSRange(location:r.location,length:max(0,end-r.location))
        let rect = NSRect(x:textX+pos.x,y:padY+CGFloat(pos.visual)*lineH-scrollY,width:max(1,pos.row.x(end-start)-pos.x),height:lineH)
        return window.convertToScreen(convert(rect,to:nil))
    }
    func characterIndex(for point:NSPoint) -> Int {
        guard let window else { return NSNotFound }
        return characterIndexForInsertion(at:convert(window.convertPoint(fromScreen:point),from:nil))
    }
    @objc func copy(_ sender:Any?) {
#if !BLIND
        if !extras.isEmpty {
            let parts = sortedCarets().map(\.range).filter { $0.length > 0 }.map { buffer.text($0) }
            guard !parts.isEmpty else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(parts.joined(separator:buffer.lineEnding),forType:.string)
            return
        }
#endif
        guard head != anchor else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(buffer.text(selectedRange()),forType:.string)
    }
    @objc func cut(_ sender:Any?) {
#if !BLIND
        if !extras.isEmpty {
            copy(sender)
            multi { if self.head != self.anchor { self.edit(self.selectedRange(),"") } }
            return
        }
#endif
        guard head != anchor else { return }
        copy(sender)
        edit(selectedRange(),"")
    }
    @objc func paste(_ sender:Any?) {
#if !BLIND
        if NSPasteboard.general.string(forType:.string) == nil && pasteImage() { return }
        if !extras.isEmpty, let text = NSPasteboard.general.string(forType:.string) {
            // One clipboard line per cursor when the counts match.
            var parts = text.components(separatedBy:.newlines)
            if parts.last == "" { parts.removeLast() }
            let split = parts.count == extras.count+1
            var k = 0
            multi {
                self.edit(self.selectedRange(),split ? parts[k]:text)
                k += 1
            }
            return
        }
#endif
        if let text = NSPasteboard.general.string(forType:.string) {
            insertText(text,replacementRange:NSRange(location:NSNotFound,length:0))
        }
    }
    @objc func undo(_ sender:Any?) { if undoStack.canUndo { undoStack.undo() } }
    @objc func redo(_ sender:Any?) { if undoStack.canRedo { undoStack.redo() } }
#if !BLIND
    // Group a run of typed characters, or a run of deletions, into one undo
    // step. A run ends at a pause, a new word, a cursor move or any other edit.
    private func extendTyping(_ range:NSRange,_ text:String,removed:String,composed:Bool) -> Bool {
        guard handlingKey, !composed, !undoStack.isUndoing, !undoStack.isRedoing,
              text.rangeOfCharacter(from:.newlines) == nil, text.utf16.count <= 2 else { typing = nil; return false }
        let now = CACurrentMediaTime(), space = text == " " || text == "\t"
        if let run = typing, now-run.time < 2.5 {
            if !run.deleting, !text.isEmpty, range.length == 0, range.location == NSMaxRange(run.range), !(run.afterSpace && !space) {
                run.range.length += text.utf16.count
                run.time = now; run.afterSpace = space
                return true
            }
            if run.deleting, text.isEmpty, range.length > 0 {
                if NSMaxRange(range) == run.range.location { run.undo = removed+run.undo; run.range.location = range.location; run.time = now; return true }
                if range.location == run.range.location { run.undo += removed; run.time = now; return true }
            }
        }
        let run = TypingRun(NSRange(location:range.location,length:text.utf16.count),removed,deleting:text.isEmpty,time:now)
        run.afterSpace = space
        typing = run
        undoStack.registerUndo(withTarget:self) { editor in editor.edit(run.range,run.undo) }
        return true
    }
#endif
#if BLIND
    override func performTextFinderAction(_ sender:Any?) {
        let alert = NSAlert()
        alert.messageText = "Find in note"
        let field = NSTextField(frame:NSRect(x:0,y:0,width:300,height:26))
        field.stringValue = selectedRange().length > 0 ? buffer.text(selectedRange()):searchString
        alert.accessoryView = field
        alert.addButton(withTitle:"Find Next")
        alert.addButton(withTitle:"Cancel")
        alert.window.initialFirstResponder = field
        if alert.runModal() == .alertFirstButtonReturn {
            searchString = field.stringValue
            findNext(sender)
        }
    }
    @objc func findNext(_ sender:Any?) {
        guard !searchString.isEmpty else { return }
        let s = string as NSString
        let from = NSMaxRange(selectedRange())
        var r = s.range(of:searchString,options:.caseInsensitive,range:NSRange(location:from,length:s.length-from))
        if r.location == NSNotFound { r = s.range(of:searchString,options:.caseInsensitive) }
        if r.location != NSNotFound { setSelectedRange(r) } else { NSSound.beep() }
    }

#endif
    private static let words = try! NSRegularExpression(pattern:#"[\p{L}\p{M}\p{N}_]+"#)
    func word(at k:Int,in text:NSString) -> NSRange? {
        let all = Self.words.matches(in:text as String,range:NSRange(location:0,length:text.length))
        return all.first(where:{ NSLocationInRange(k,$0.range) })?.range
    }
    private func acrossWord(_ direction:Int) -> Int {
        let i = buffer.offsets.index(head)
        let base = buffer.offsets.before(i)
        let text = buffer.lines[i].body
        let all = Self.words.matches(in:text as String,range:NSRange(location:0,length:text.length))
        if direction < 0 {
            if let m = all.last(where:{ $0.range.location < head-base }) { return base+m.range.location }
            return head == base ? buffer.clamp(head-1):base
        }
        if let m = all.first(where:{ NSMaxRange($0.range) > head-base }) { return base+NSMaxRange(m.range) }
        return head == base+text.length ? buffer.clamp(head+1,forward:true):base+text.length
    }
    func erase(_ direction:Int,target:Int? = nil) {
#if !BLIND
        if direction == -1 && target == nil && removePair() { return }
#endif
        var r = selectedRange()
        if r.length == 0 {
            let p = target ?? buffer.clamp(head+direction,forward:direction>0)
            r = NSRange(location:min(p,head),length:abs(p-head))
        }
        if r.length > 0 { edit(r,"") }
    }
    func handle(_ action:String) -> Bool {
        let extend = action.contains("AndModifySelection")
        let command = action.replacingOccurrences(of:"AndModifySelection",with:"")
#if !BLIND
        let editing = command.hasPrefix("delete") || command.hasPrefix("insert")
        if !editing { typing = nil }
        if !extras.isEmpty && !batching && (editing || command.hasPrefix("move") || command.hasPrefix("page")) {
            multi { _ = self.handle(action) }
            return true
        }
#endif
        let i = buffer.offsets.index(head)
        let start = buffer.offsets.before(i), end = start+buffer.lines[i].body.length
        switch command {
        case "moveLeft:","moveBackward:":
            move(to:(!extend && head != anchor) ? min(head,anchor):buffer.clamp(head-1),extend:extend)
        case "moveRight:","moveForward:":
            move(to:(!extend && head != anchor) ? max(head,anchor):buffer.clamp(head+1,forward:true),extend:extend)
        case "moveUp:","moveDown:","pageUp:","pageDown:":
            let pos = layoutEngine.locate(head)
            let x = desiredX ?? pos.x
            desiredX = x
            let count = command.hasPrefix("page") ? max(1,Int(bounds.height/lineH)-1):1
            let direction = command.contains("Up") ? -1:1
            move(to:layoutEngine.position(pos.visual+count*direction,x:x),extend:extend,vertical:true)
        case "moveToBeginningOfParagraph:": move(to:start,extend:extend)
        case "moveToEndOfParagraph:": move(to:end,extend:extend)
        case "moveParagraphBackward:": move(to:head == start && i > 0 ? buffer.offsets.before(i-1):start,extend:extend)
        case "moveParagraphForward:": move(to:head == end && i+1 < buffer.lines.count ? end+buffer.lines[i].ending.utf16.count+buffer.lines[i+1].body.length:end,extend:extend)
        case "moveToLeftEndOfLine:","moveToBeginningOfLine:":
            move(to:start+layoutEngine.locate(head).row.range.location,extend:extend)
        case "moveToRightEndOfLine:","moveToEndOfLine:":
            let last = start+NSMaxRange(layoutEngine.locate(head).row.range)
            move(to:last == end ? end:max(start,last-1),extend:extend)
        case "moveToBeginningOfDocument:": move(to:0,extend:extend)
        case "moveToEndOfDocument:": move(to:buffer.count,extend:extend)
        case "moveWordLeft:","moveWordBackward:": move(to:acrossWord(-1),extend:extend)
        case "moveWordRight:","moveWordForward:": move(to:acrossWord(1),extend:extend)
        case "deleteWordBackward:": erase(-1,target:acrossWord(-1))
        case "deleteWordForward:": erase(1,target:acrossWord(1))
        case "deleteToBeginningOfLine:","deleteToBeginningOfParagraph:": erase(-1,target:start)
        case "deleteToEndOfLine:","deleteToEndOfParagraph:": erase(1,target:end)
        case "deleteBackward:","deleteBackwardByDecomposingPreviousCharacter:": erase(-1)
        case "deleteForward:": erase(1)
        case "insertNewline:": insertNewline(nil)
        case "insertNewlineIgnoringFieldEditor:","insertLineBreak:": insertText(buffer.lineEnding,replacementRange:selectedRange())
#if !BLIND
        case "insertBacktab:": insertBacktab(nil)
#endif
        case "insertTab:","insertTabIgnoringFieldEditor:": insertTab(nil)
        case "scrollToBeginningOfDocument:": scrollTo(0)
        case "scrollToEndOfDocument:": scrollTo(maxY)
        case "scrollPageDown:": scrollTo(scrollY+bounds.height-lineH)
        case "scrollPageUp:": scrollTo(scrollY-bounds.height+lineH)
        case "cancelOperation:": onEscape?()
        default:return false
        }
        return true
    }
}
