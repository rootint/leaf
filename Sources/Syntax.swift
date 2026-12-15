import AppKit

// Display-only Markdown roles for one source line. Both editors colour the
// spans; the Metal editor also applies bold and italic faces when the theme
// asks for them. Later spans override earlier ones, so code wins.
enum Role: Int {
    case h1, h2, h3, h4, h5, h6, headingMark
    case bold, italic, boldItalic, emphasisMark, strike
    case code, codeMark, fenceMark, fenceLang, fenceBody
    case linkText, linkURL, linkPunct, linkTitle, image, refName, footnote
    case bullet, checkBox, checkMark
    case quoteMark, quoteText, alertNote, alertTip, alertImportant, alertWarning, alertCaution
    case tablePipe, rule, escape, math, tag
}
enum Fence { case none, line, body }

enum Markdown {
    typealias Span = (range:NSRange, role:Role)
    private static func rx(_ p:String) -> NSRegularExpression { try! NSRegularExpression(pattern:p) }
    private static let heading = rx(#"^(#{1,6})(?=[ \t]|$)(.*?)([ \t]+#+[ \t]*)?$"#)
    private static let rule = rx(#"^([-*_])(?:[ \t]*\1){2,}[ \t]*$|^=+[ \t]*$"#)
    private static let quote = rx(#"^(?: {0,3}>[ \t]?)+"#)
    private static let alert = rx(#"^\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]"#)
    private static let list = rx(#"^([ \t]*)([-*+]|\d{1,9}[.)])([ \t]+)(\[([ xX])\](?=[ \t]|$))?"#)
    private static let footDef = rx(#"^ {0,3}\[\^[^\]]+\]:"#)
    private static let refDef = rx(#"^ {0,3}(\[)([^\]^][^\]]*)(\]):[ \t]*(\S+)([ \t]+(?:"[^"]*"|'[^']*'|\([^)]*\)))?[ \t]*$"#)
    private static let tableRule = rx(#"^[ \t]*\|?[ \t]*:?-+:?[ \t]*(\|[ \t]*:?-+:?[ \t]*)+\|?[ \t]*$"#)
    private static let fenceOpen = rx(#"^([ \t]*)(`{3,}|~{3,})[ \t]*([^`\s]*)(.*)$"#)
    private static let code = rx(#"(`+)(?!`)(.+?)(?<!`)\1(?!`)"#)
    private static let escape = rx(#"\\[!-/:-@\[-`{-~]"#)
    private static let autolink = rx(#"(<)((?:https?://|mailto:)[^>\s]+)(>)"#)
    private static let tag = rx(#"</?[A-Za-z][A-Za-z0-9-]*(?:\s[^<>]*)?/?>"#)
    private static let bare = rx(#"(?<![<(\w])(?:https?://|www\.)[^\s<>()]+[^\s<>().,;:!?'"]"#)
    private static let image = rx(#"(!\[)([^\]\n]*)(\])(\()([^)\s]*)((?:[ \t]+"[^"]*")?)(\))"#)
    private static let link = rx(#"(?<!!)(\[)([^\]\n]*)(\])(\()([^)\s]*)((?:[ \t]+"[^"]*")?)(\))"#)
    private static let refLink = rx(#"(?<![!\]])(\[)([^\]\n^]+)(\])(\[)([^\]\n]*)(\])"#)
    private static let footRef = rx(#"\[\^[^\]\s]+\]"#)
    private static let boldItalic = rx(#"(?<!\\)(\*\*\*|___)(?=\S)(.+?)(?<=\S)\1"#)
    private static let bold = rx(#"(?<![*_\\])(\*\*|__)(?=[^\s*_])(.+?)(?<=[^\s])\1"#)
    private static let italic = rx(#"(?<![*\w\\])(\*)(?=[^\s*])(.+?)(?<=[^\s*])\*(?![*\w])|(?<![_\w\\])(_)(?=[^\s_])(.+?)(?<=[^\s_])_(?![_\w])"#)
    private static let strike = rx(#"(?<!\\)(~~)(?=\S)(.+?)(?<=\S)~~"#)
    private static let math = rx(#"\$(?=[^\s$])[^$\n]+?(?<=[^\s$])\$"#)

    static func spans(_ line:NSString,_ fence:Fence) -> [Span] {
        var out = [Span]()
        let all = NSRange(location:0,length:line.length)
        if fence == .body { out.append((all,.fenceBody)); return out }
        if fence == .line {
            if let m = fenceOpen.firstMatch(in:line as String,range:all) {
                out.append((m.range(at:2),.fenceMark))
                if m.range(at:3).length > 0 { out.append((m.range(at:3),.fenceLang)) }
                if m.range(at:4).length > 0 { out.append((m.range(at:4),.fenceLang)) }
            } else { out.append((all,.fenceBody)) }
            return out
        }
        guard line.length > 0 else { return out }
        let s = line as String
        var start = 0
        // Blockquote prefix, then the rest of the line is parsed as a block.
        if let q = quote.firstMatch(in:s,range:all) {
            var i = q.range.location
            while i < NSMaxRange(q.range) {
                if line.character(at:i) == 62 { out.append((NSRange(location:i,length:1),.quoteMark)) }
                i += 1
            }
            start = NSMaxRange(q.range)
            out.append((NSRange(location:start,length:line.length-start),.quoteText))
            let rest = NSRange(location:start,length:line.length-start)
            if let a = alert.firstMatch(in:s,range:rest) {
                let roles:[String:Role] = ["NOTE":.alertNote,"TIP":.alertTip,"IMPORTANT":.alertImportant,"WARNING":.alertWarning,"CAUTION":.alertCaution]
                out.append((a.range,roles[line.substring(with:a.range(at:1))] ?? .alertNote))
                return out
            }
        }
        var body = NSRange(location:start,length:line.length-start)
        // Up to three spaces of indentation before a heading or rule.
        var lead = start
        while lead < line.length && lead-start < 3 && line.character(at:lead) == 32 { lead += 1 }
        let block = NSRange(location:lead,length:line.length-lead)
        if let h = heading.firstMatch(in:s,range:block) {
            let level = h.range(at:1).length
            out.append((h.range(at:1),.headingMark))
            out.append((h.range(at:2),Role(rawValue:level-1)!))
            if h.range(at:3).location != NSNotFound { out.append((h.range(at:3),.headingMark)) }
            body = h.range(at:2)
        } else if let r = rule.firstMatch(in:s,range:block) {
            out.append((r.range,.rule))
            return out
        } else if footDef.firstMatch(in:s,range:body) != nil, let f = footRef.firstMatch(in:s,range:body) {
            out.append((NSRange(location:f.range.location,length:f.range.length+1),.footnote))
            body = NSRange(location:NSMaxRange(f.range)+1,length:max(0,NSMaxRange(body)-NSMaxRange(f.range)-1))
        } else if let d = refDef.firstMatch(in:s,range:body) {
            out.append((d.range(at:1),.linkPunct)); out.append((d.range(at:2),.refName)); out.append((d.range(at:3),.linkPunct))
            out.append((d.range(at:4),.linkURL))
            if d.range(at:5).location != NSNotFound { out.append((d.range(at:5),.linkTitle)) }
            return out
        } else if tableRule.firstMatch(in:s,range:body) != nil {
            out.append((body,.tablePipe))
            return out
        } else if let l = list.firstMatch(in:s,range:body) {
            out.append((l.range(at:2),.bullet))
            if l.range(at:4).location != NSNotFound {
                let box = l.range(at:4)
                out.append((NSRange(location:box.location,length:1),.checkBox))
                out.append((l.range(at:5),.checkMark))
                out.append((NSRange(location:NSMaxRange(box)-1,length:1),.checkBox))
            }
            body = NSRange(location:NSMaxRange(l.range),length:NSMaxRange(body)-NSMaxRange(l.range))
        }
        inline(line,body,&out)
        return out
    }

    private static func inline(_ line:NSString,_ range:NSRange,_ out:inout [Span]) {
        guard range.length > 0 else { return }
        let s = line as String
        let codes = code.matches(in:s,range:range)
        func free(_ r:NSRange) -> Bool { !codes.contains { NSIntersectionRange($0.range,r).length > 0 } }
        func each(_ e:NSRegularExpression,_ body:(NSTextCheckingResult)->Void) {
            for m in e.matches(in:s,range:range) where free(m.range) { body(m) }
        }
        func add(_ r:NSRange,_ role:Role) { if r.location != NSNotFound && r.length > 0 { out.append((r,role)) } }
        // Table cell separators, unless escaped.
        if line.range(of:"|",options:[],range:range).location != NSNotFound {
            var i = range.location
            while i < NSMaxRange(range) {
                if line.character(at:i) == 124 && (i == 0 || line.character(at:i-1) != 92) && free(NSRange(location:i,length:1)) {
                    add(NSRange(location:i,length:1),.tablePipe)
                }
                i += 1
            }
        }
        each(tag) { add($0.range,.tag) }
        each(bare) { add($0.range,.linkURL) }
        each(math) { add($0.range,.math) }
        each(autolink) { add($0.range(at:1),.linkPunct); add($0.range(at:2),.linkURL); add($0.range(at:3),.linkPunct) }
        for (e,text,url) in [(image,Role.image,Role.image),(link,Role.linkText,Role.linkURL)] {
            each(e) { m in
                add(m.range(at:1),.linkPunct); add(m.range(at:2),text); add(m.range(at:3),.linkPunct)
                add(m.range(at:4),.linkPunct); add(m.range(at:5),url); add(m.range(at:6),.linkTitle); add(m.range(at:7),.linkPunct)
            }
        }
        each(refLink) { m in
            add(m.range(at:1),.linkPunct); add(m.range(at:2),.linkText); add(m.range(at:3),.linkPunct)
            add(m.range(at:4),.linkPunct); add(m.range(at:5),.refName); add(m.range(at:6),.linkPunct)
        }
        each(footRef) { add($0.range,.footnote) }
        func emphasis(_ m:NSTextCheckingResult,_ mark:Int,_ role:Role) {
            let r = m.range(at:mark)
            guard r.location != NSNotFound else { return }
            add(m.range,role)
            add(r,.emphasisMark)
            add(NSRange(location:NSMaxRange(m.range)-r.length,length:r.length),.emphasisMark)
        }
        // Outer emphasis first, so nested emphasis keeps its own colour.
        var marks = [(m:NSTextCheckingResult,mark:Int,role:Role)]()
        each(strike) { marks.append(($0,1,.strike)) }
        each(italic) { m in marks.append((m,m.range(at:1).location != NSNotFound ? 1:3,.italic)) }
        each(bold) { marks.append(($0,1,.bold)) }
        each(boldItalic) { marks.append(($0,1,.boldItalic)) }
        for e in marks.sorted(by:{ $0.m.range.length > $1.m.range.length }) { emphasis(e.m,e.mark,e.role) }
        each(escape) { add($0.range,.escape) }
        for m in codes {
            let ticks = m.range(at:1).length
            add(NSRange(location:m.range.location,length:ticks),.codeMark)
            add(m.range(at:2),.code)
            add(NSRange(location:NSMaxRange(m.range)-ticks,length:ticks),.codeMark)
        }
    }
}
