#if !BLIND
import AppKit

struct Caret: Equatable {
    var anchor:Int, head:Int
    var range:NSRange { NSRange(location:min(anchor,head),length:abs(head-anchor)) }
}
// An edit requested by one cursor while a command runs for every cursor.
struct Captured {
    var range:NSRange
    var text:String
    var select:NSRange?
}
// One undo step that grows while typing continues.
final class TypingRun {
    var range:NSRange, undo:String
    let deleting:Bool
    var time:Double, afterSpace = false
    init(_ range:NSRange,_ undo:String,deleting:Bool,time:Double) {
        self.range = range; self.undo = undo; self.deleting = deleting; self.time = time
    }
}

extension Editor {
    // Every selection in document order. The flag marks the primary one.
    func sortedCarets() -> [Caret] { caretList().map(\.caret) }
    private func caretList() -> [(caret:Caret,main:Bool)] {
        var list = extras.map { (caret:$0,main:false) }
        list.append((Caret(anchor:anchor,head:head),true))
        return list.sorted { $0.caret.range.location < $1.caret.range.location }
    }
    // Clamp, merge overlapping selections and install them.
    func setCarets(_ list:[Caret],main:Int) {
        var merged = [(caret:Caret,main:Bool)]()
        let ordered = list.enumerated().map { (caret:Caret(anchor:buffer.clamp($0.element.anchor),head:buffer.clamp($0.element.head)),main:$0.offset == main) }
            .sorted { $0.caret.range.location < $1.caret.range.location }
        for item in ordered {
            if let last = merged.last, item.caret.range.location < NSMaxRange(last.caret.range) || item.caret.range.location == last.caret.range.location {
                let a = last.caret.range.location, b = max(NSMaxRange(last.caret.range),NSMaxRange(item.caret.range))
                let forward = last.caret.head >= last.caret.anchor
                merged[merged.count-1] = (Caret(anchor:forward ? a:b,head:forward ? b:a),last.main || item.main)
            } else { merged.append(item) }
        }
        let primary = merged.first(where:{ $0.main }) ?? merged[merged.count-1]
        extras = merged.filter { $0.caret != primary.caret }.map(\.caret)
        anchor = primary.caret.anchor
        head = primary.caret.head
        scrollRangeToVisible(selectedRange())
        drawFrame()
    }
    @discardableResult func collapseCarets() -> Bool {
        guard !extras.isEmpty else { return false }
        extras.removeAll()
        drawFrame()
        return true
    }
    // Run a single-cursor command once per cursor against the unchanged
    // buffer, then apply every requested edit as one undoable replacement.
    func multi(_ body:()->Void) {
        let before = caretList()
        typing = nil
        batching = true
        capture = []
        var out = [(edit:Captured?,caret:Caret)]()
        for item in before {
            head = item.caret.head
            anchor = item.caret.anchor
            desiredX = nil
            let n = capture!.count
            body()
            out.append((capture!.count > n ? capture![n]:nil,Caret(anchor:anchor,head:head)))
        }
        capture = nil
        let main = before.firstIndex { $0.main } ?? 0
        guard let first = out.first(where:{ $0.edit != nil })?.edit else {
            batching = false
            setCarets(out.map(\.caret),main:main)
            return
        }
        var cursor = first.range.location, delta = 0, result = ""
        let start = cursor
        var carets = [Caret]()
        for item in out {
            guard var e = item.edit else {
                carets.append(Caret(anchor:item.caret.anchor+delta,head:item.caret.head+delta))
                continue
            }
            if e.range.location < cursor {
                let end = max(cursor,NSMaxRange(e.range))
                e.range = NSRange(location:cursor,length:end-cursor)
            }
            result += buffer.text(NSRange(location:cursor,length:e.range.location-cursor))+e.text
            if let s = e.select { carets.append(Caret(anchor:s.location+delta,head:NSMaxRange(s)+delta)) }
            else {
                let at = e.range.location+delta+e.text.utf16.count
                carets.append(Caret(anchor:at,head:at))
            }
            delta += e.text.utf16.count-e.range.length
            cursor = NSMaxRange(e.range)
        }
        extras.removeAll()
        let span = NSRange(location:start,length:cursor-start)
        let changed = span.length > 0 || !result.isEmpty
        if changed { write(result,over:span) }
        batching = false
        setCarets(carets,main:main)
        if changed { onChange?() }
    }
    // ⌘D: select the word under the cursor, then add the next occurrence.
    // Letter case is ignored unless the setting is off.
    @objc func selectNextOccurrence(_ sender:Any?) {
        guard !hasMarkedText() else { return }
        typing = nil
        if head == anchor {
            guard extras.isEmpty else { return }
            let i = buffer.offsets.index(head), start = buffer.offsets.before(i), line = buffer.lines[i].body
            guard line.length > 0 else { return }
            let k = min(line.length-1,head-start)
            if let w = word(at:k,in:line) ?? (k > 0 ? word(at:k-1,in:line):nil) {
                setSelectedRange(NSRange(location:start+w.location,length:w.length))
            }
            return
        }
        let needle = buffer.text(selectedRange()), text = string as NSString
        let how:NSString.CompareOptions = style.ignoreCase ? .caseInsensitive:.literal
        let taken = sortedCarets().map(\.range)
        var from = NSMaxRange(selectedRange()), wrapped = false
        while true {
            var r = text.range(of:needle,options:how,range:NSRange(location:from,length:text.length-from))
            if r.location == NSNotFound {
                if wrapped { break }
                wrapped = true
                r = text.range(of:needle,options:how)
                if r.location == NSNotFound { break }
            }
            if taken.contains(r) {
                if r == selectedRange() && wrapped { break }
                from = NSMaxRange(r)
                if from >= text.length { if wrapped { break }; wrapped = true; from = 0 }
                continue
            }
            extras.append(Caret(anchor:anchor,head:head))
            anchor = r.location
            head = NSMaxRange(r)
            scrollRangeToVisible(selectedRange())
            drawFrame()
            return
        }
        NSSound.beep()
    }
    // Option-click: add a cursor, or remove the one that is already there.
    func toggleCaret(at position:Int) {
        let pos = buffer.clamp(position)
        if let i = extras.firstIndex(where:{ NSLocationInRange(pos,$0.range) || $0.head == pos }) {
            extras.remove(at:i)
        } else if head == pos && anchor == pos {
            guard let last = extras.popLast() else { return }
            anchor = last.anchor; head = last.head
        } else {
            extras.append(Caret(anchor:anchor,head:head))
            anchor = pos; head = pos
        }
        desiredX = nil
        drawFrame()
    }
}
#endif
