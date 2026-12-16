#if !BLIND
import AppKit

enum WritingCommand:Int,CaseIterable {
    case bold, italic, strike, code, link, fence, heading, quote, bullet, ordered, task, check, indent, outdent, table, image
    var binding:(String,String,NSEvent.ModifierFlags) {
        switch self {
        case .bold: return ("Bold","b",[.command,.option])
        case .italic: return ("Italic","i",.command)
        case .strike: return ("Strikethrough","x",[.command,.shift])
        case .code: return ("Inline Code","e",[.command,.option])
        case .link: return ("Insert Link","k",[.command,.option])
        case .fence: return ("Code Block","c",[.command,.option])
        case .heading: return ("Cycle Heading","h",[.command,.shift])
        case .quote: return ("Block Quote","u",[.command,.option])
        case .bullet: return ("Bullet List","8",[.command,.shift])
        case .ordered: return ("Numbered List","7",[.command,.shift])
        case .task: return ("Task List","9",[.command,.shift])
        case .check: return ("Toggle Checkbox","\r",.command)
        case .indent: return ("Indent","]",.command)
        case .outdent: return ("Outdent","[",.command)
        case .table: return ("Insert Table","t",[.command,.option])
        case .image: return ("Paste Image","v",[.command,.control])
        }
    }
    static func fill(_ menu:NSMenu,editor:Editor? = nil) {
        for cmd in allCases {
            if [.heading,.indent,.table].contains(cmd) { menu.addItem(.separator()) }
            let (title,key,flags) = cmd.binding
            let item = menu.addItem(withTitle:title,action:#selector(Editor.markdown(_:)),keyEquivalent:editor == nil ? key:"")
            item.keyEquivalentModifierMask = flags
            item.tag = cmd.rawValue
            item.target = editor
        }
    }
}

extension Editor {
    private static let leader = try! NSRegularExpression(pattern:#"^([ \t]*)((?:>[ \t]?)*)(?:([-+*]|[0-9]{1,9}[.)])([ \t]+)(\[[ xX]\][ \t]+)?)?"#)
    private static let headingMark = try! NSRegularExpression(pattern:#"^#{1,6}[ \t]+"#)
    private static let pairs:[String:String] = ["(":")","[":"]","{":"}","\"":"\"","`":"`"]
    func write(_ text:String,over range:NSRange,select:NSRange? = nil) {
        let wasHandling = handlingKey
        handlingKey = false
        defer { handlingKey = wasHandling }
        if capture != nil {
            let n = capture!.count
            insertText(text,replacementRange:range)
            if capture!.count > n { capture![n].select = select }
            return
        }
        insertText(text,replacementRange:range)
        if let select { setSelectedRange(select) }
    }
    // Called only for single physical key input. Paste and composition take
    // the literal insertion path even if they happen to contain one bracket.
    func pairedKey(_ key:String) -> Bool {
        guard !hasMarkedText(),key.utf16.count == 1 else { return false }
        let r = selectedRange(), i = buffer.offsets.index(r.location)
        let line = buffer.lines[i].body, k = r.location-buffer.offsets.before(i)
        let right = k < line.length ? line.substring(with:NSRange(location:k,length:1)):""
        if k > 0 && line.character(at:k-1) == 92 { return false }
        if r.length == 0 && right == key && Self.pairs.values.contains(key) {
            move(to:head+1); return true
        }
        guard let close = Self.pairs[key] else { return false }
        if r.length == 0 {
            if !right.isEmpty && !right.trimmingCharacters(in:.whitespaces).isEmpty && !")]}.,;:!?".contains(right) { return false }
            if key == "`" && k > 0 && line.character(at:k-1) == 96 { return false }
            if key == "\"", k > 0, let scalar = UnicodeScalar(line.character(at:k-1)), CharacterSet.alphanumerics.contains(scalar) { return false }
        }
        write(key+buffer.text(r)+close,over:r,select:NSRange(location:r.location+1,length:r.length))
        return true
    }
    func removePair() -> Bool {
        guard head == anchor, !hasMarkedText() else { return false }
        let i = buffer.offsets.index(head), line = buffer.lines[i].body, k = head-buffer.offsets.before(i)
        guard k > 0, k < line.length, let close = Self.pairs[line.substring(with:NSRange(location:k-1,length:1))],
              line.substring(with:NSRange(location:k,length:1)) == close else { return false }
        write("",over:NSRange(location:head-1,length:2))
        return true
    }
    func continueLine() {
        let r = selectedRange(), i = buffer.offsets.index(r.location), p = buffer.lines[i]
        let start = buffer.offsets.before(i), k = r.location-start, s = p.body
        let newline = buffer.lineEnding
        guard !hasMarkedText(),r.length == 0, k > 0,
              let m = Self.leader.firstMatch(in:s as String,range:NSRange(location:0,length:s.length)) else {
            write(newline,over:r); return
        }
        func part(_ index:Int) -> String {
            let range = m.range(at:index)
            return range.location == NSNotFound ? "":s.substring(with:range)
        }
        let indent = part(1), quote = part(2)
        var marker = part(3)
        if p.inputFence != 0 || p.outputFence != 0 || k < m.range.length {
            write(newline+String(indent.prefix(k)),over:r); return
        }
        if (!marker.isEmpty || !quote.isEmpty) && s.substring(from:m.range.length).trimmingCharacters(in:.whitespaces).isEmpty {
            let prefix = marker.isEmpty ? String(quote.dropLast(quote.last == ">" ? 1:2)):quote
            write(indent+prefix,over:NSRange(location:start,length:s.length))
            return
        }
        if let n = Int(marker.dropLast()), let tail = marker.last {
            let next = String(n+1)
            marker = String(repeating:"0",count:max(0,marker.count-1-next.count))+next+String(tail)
        }
        write(newline+indent+quote+marker+part(4)+(part(5).isEmpty ? "":"[ ] "),over:r)
    }
    func smartTab(back:Bool) {
        let i = buffer.offsets.index(head), p = buffer.lines[i]
        if p.inputFence == 0 && p.outputFence == 0, moveTableCell(i,back:back) { return }
        let leader = Self.leader.firstMatch(in:p.body as String,range:NSRange(location:0,length:p.body.length))
        let list = p.inputFence == 0 && (leader?.range(at:3).location ?? NSNotFound) != NSNotFound
        if back || head != anchor || list { changeLines(back ? .outdent:.indent) }
        else { write("\t",over:selectedRange()) }
    }
    // Tab through pipe-delimited cells, bypassing the alignment rule.
    // Only extend tables whose header and delimiter agree on the column count.
    private func moveTableCell(_ index:Int,back:Bool) -> Bool {
        func cells(_ line:Int) -> [NSRange] {
            guard buffer.lines.indices.contains(line) else { return [] }
            let p = buffer.lines[line], s = p.body
            guard p.inputFence == 0,s.hasPrefix("|"),s.hasSuffix("|") else { return [] }
            var bars = [Int](), escaped = false
            for i in 0..<s.length {
                let c = s.character(at:i)
                if c == 124 && !escaped { bars.append(i) }
                escaped = c == 92 && !escaped
            }
            guard bars.last == s.length-1 else { return [] }
            let offset = buffer.offsets.before(line)
            return zip(bars,bars.dropFirst()).map { a,b in
                var start = a+1, end = b
                if start < end && s.character(at:start) == 32 { start += 1 }
                while end > start && s.character(at:end-1) == 32 { end -= 1 }
                return NSRange(location:offset+start,length:end-start)
            }
        }
        let current = cells(index), r = selectedRange()
        guard !current.isEmpty, r.location >= buffer.offsets.before(index) else { return false }
        var header = index
        while header > 0 && buffer.lines[header-1].body.hasPrefix("|") { header -= 1 }
        let rule = cells(header+1)
        guard rule.count == current.count,cells(header).count == rule.count,
              rule.allSatisfy({ buffer.text($0).range(of:"^:?-+:?$",options:.regularExpression) != nil }) else { return false }
        let column = current.lastIndex { $0.location <= r.location } ?? 0
        let next = column + (back ? -1:1)
        if index != header+1 && current.indices.contains(next) {
            setSelectedRange(current[next]); return true
        }
        let line = back ? (index <= header+2 ? header:index-1) : (index <= header+1 ? header+2:index+1)
        if back && index == header { setSelectedRange(current[0]); return true }
        let other = cells(line)
        if other.count == current.count {
            setSelectedRange(other[back ? other.count-1:0])
        } else if !back && other.isEmpty {
            let at = buffer.offsets.before(line-1)+buffer.lines[line-1].body.length
            let nl = buffer.lineEnding
            write(nl+"|"+String(repeating:"   |",count:current.count),over:NSRange(location:at,length:0),
                  select:NSRange(location:at+nl.utf16.count+2,length:0))
        }
        return true
    }
    private func wrap(_ left:String,_ right:String) {
        let r = selectedRange(), text = buffer.text(r)
        let a = left.utf16.count,b = right.utf16.count
        if r.location >= a, NSMaxRange(r)+b <= buffer.count,
           buffer.clamp(r.location-a) == r.location-a, buffer.clamp(NSMaxRange(r)+b) == NSMaxRange(r)+b,
           buffer.text(NSRange(location:r.location-a,length:a)) == left,
           buffer.text(NSRange(location:NSMaxRange(r),length:b)) == right {
            let outer = NSRange(location:r.location-a,length:r.length+a+b)
            write(text,over:outer,select:NSRange(location:outer.location,length:r.length))
        } else if r.length >= a+b && text.hasPrefix(left) && text.hasSuffix(right) {
            let inner = (text as NSString).substring(with:NSRange(location:a,length:r.length-a-b))
            write(inner,over:r,select:NSRange(location:r.location,length:r.length-a-b))
        } else {
            write(left+text+right,over:r,select:NSRange(location:r.location+a,length:r.length))
        }
    }
    private func changeLines(_ cmd:WritingCommand) {
        let r = selectedRange()
        let first = buffer.offsets.index(r.location), last = buffer.offsets.index(max(r.location,NSMaxRange(r)-1))
        let start = buffer.offsets.before(first)
        let range = NSRange(location:start,length:buffer.offsets.before(last)+buffer.lines[last].body.length-start)
        var result = "", cursor = r.location
        for i in first...last {
            let p = buffer.lines[i], line = p.body, full = NSRange(location:0,length:line.length)
            let m = Self.leader.firstMatch(in:line as String,range:full)!
            let pad = m.range(at:1).length, base = NSMaxRange(m.range(at:2))
            let marker = m.range(at:3), task = m.range(at:5)
            var replace = NSRange(location:base,length:m.range.length-base)
            var prefix = ""
            switch cmd {
            case .indent: replace = NSRange(location:0,length:0); prefix = "  "
            case .outdent:
                let n = line.hasPrefix("  ") ? 2:pad > 0 ? 1:0
                replace = NSRange(location:0,length:n)
            case .quote:
                let has = base > pad
                replace = NSRange(location:pad,length:has ? (line.substring(from:pad).hasPrefix("> ") ? 2:1):0)
                prefix = has ? "":"> "
            case .heading:
                let h = Self.headingMark.firstMatch(in:line.substring(from:base),range:NSRange(location:0,length:line.length-base))?.range.length ?? 0
                replace.length = h
                let level = line.substring(from:base).prefix { $0 == "#" }.count
                prefix = h == 0 ? "# ":level >= 6 ? "":String(repeating:"#",count:level+1)+" "
            case .check where task.location != NSNotFound:
                replace = NSRange(location:task.location+1,length:1)
                prefix = line.character(at:replace.location) == 32 ? "x":" "
            case .check,.task: prefix = task.location != NSNotFound ? "":"- [ ] "
            case .ordered: prefix = marker.length > 1 && task.length == 0 ? "":"\(i-first+1). "
            case .bullet: prefix = marker.length == 1 && task.length == 0 ? "":"- "
            default:return
            }
            result += line.replacingCharacters(in:replace,with:prefix)
            if i < last { result += p.ending }
            if r.length == 0 && cursor >= start+replace.location {
                cursor = max(start+replace.location+prefix.utf16.count,cursor+prefix.utf16.count-replace.length)
            }
        }
        if (result as NSString).isEqual(to:buffer.text(range)) { return }
        let selection = r.length > 0 ? NSRange(location:start,length:result.utf16.count):NSRange(location:cursor,length:0)
        write(result,over:range,select:selection)
    }
    @objc func markdown(_ sender:NSMenuItem) {
        guard let cmd = WritingCommand(rawValue:sender.tag) else { return }
        unmarkText()
        if !extras.isEmpty && !batching && cmd != .image {
            multi { self.markdown(sender) }
            return
        }
        let r = selectedRange(), nl = buffer.lineEnding
        switch cmd {
        case .bold: wrap("**","**")
        case .italic: wrap("*","*")
        case .strike: wrap("~~","~~")
        case .code: wrap("`","`")
        case .link:
            let label = buffer.text(r)
            let pasted = NSPasteboard.general.string(forType:.string) ?? ""
            let url = pasted.hasPrefix("https://") || pasted.hasPrefix("http://") ? (URL(string:pasted)?.absoluteString ?? ""):""
            write("[\(label)](\(url))",over:r,select:NSRange(location:r.location+(r.length == 0 ? 1:r.length+3),length:r.length == 0 ? 0:url.utf16.count))
        case .fence,.table:
            let i = buffer.offsets.index(r.location), end = NSMaxRange(r), j = buffer.offsets.index(end)
            let before = r.location == buffer.offsets.before(i) ? "":nl
            let after = end == buffer.offsets.before(j)+buffer.lines[j].body.length ? "":nl
            if cmd == .fence {
                let text = buffer.text(r), fence = text.contains("```") ? "~~~~":"```"
                let left = before+fence+nl
                write(left+text+(text.hasSuffix(nl) ? "":nl)+fence+after,over:r,select:NSRange(location:r.location+left.utf16.count,length:r.length))
            } else {
                let value = ["| Column 1 | Column 2 |","| --- | --- |","|   |   |"].joined(separator:nl)
                write(before+value+after,over:r,select:NSRange(location:r.location+before.utf16.count+2,length:8))
            }
        case .image: if !pasteImage() { NSSound.beep() }
        default: changeLines(cmd)
        }
    }
    @discardableResult func pasteImage(from board:NSPasteboard = .general) -> Bool {
        guard let note else { return false }
        let bytes = board.data(forType:.png) ?? board.data(forType:.tiff).flatMap {
            NSBitmapImageRep(data:$0)?.representation(using:.png,properties:[:])
        }
        guard let bytes, NSBitmapImageRep(data:bytes) != nil else { return false }
        let folder = note.deletingLastPathComponent().appendingPathComponent("assets",isDirectory:true)
        let name = "image-"+UUID().uuidString.lowercased()+".png"
        do {
            try fm.createDirectory(at:folder,withIntermediateDirectories:true)
            try bytes.write(to:folder.appendingPathComponent(name),options:.withoutOverwriting)
            (window?.delegate as? App)?.book.stale = true     // the assets folder may be new
            write("![Image](assets/\(name))",over:selectedRange())
        } catch { window?.presentError(error) }
        return true
    }
}
#endif
