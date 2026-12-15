import AppKit

// Two indexes map UTF-16 offsets and visual row numbers to logical lines.
// An edit confined to one paragraph only changes logarithmically many sums.
struct Sums {
    private var tree: [Int] = [0]
    private(set) var total = 0

    init(_ values: [Int] = []) {
        tree += values
        for i in values.indices {
            let k = i+1, p = k + (k & -k)
            if p < tree.count { tree[p] += tree[k] }
            total += values[i]
        }
    }
    mutating func add(_ i: Int, _ delta: Int) {
        guard delta != 0 else { return }
        var k = i+1
        total += delta
        while k < tree.count { tree[k] += delta; k += k & -k }
    }
    func before(_ i: Int) -> Int {
        var k = i, sum = 0
        while k > 0 { sum += tree[k]; k -= k & -k }
        return sum
    }
    func index(_ offset: Int) -> Int {
        var k = 0, target = max(0,offset), step = 1
        while step < tree.count { step <<= 1 }
        while step != 0 {
            let candidate = k+step
            if candidate < tree.count && tree[candidate] <= target {
                k = candidate
                target -= tree[k]
            }
            step >>= 1
        }
        return max(0,min(k,tree.count-2))
    }
}
final class Paragraph {
    var body:NSString
    let ending:String
    var count:Int { body.length + ending.utf16.count }
    var rows = 1
    var inputFence = 0, outputFence = 0
    var layout: [Row]?
    init(_ text: NSString,_ ending: String) { self.body = text; self.ending = ending }
    func lex(after state:Int) {
        inputFence = state
        outputFence = state
        var i = 0
        while i < min(body.length,3) && body.character(at:i) == 32 { i += 1 }
        guard i + 2 < body.length else { return }
        let ch = body.character(at:i)
        guard ch == 96 || ch == 126 else { return }
        var j = i
        while j < body.length && body.character(at:j) == ch { j += 1 }
        let count = j-i
        guard count >= 3 else { return }
        let marker = ch == 96 ? count : -count
        if state == 0 { outputFence = marker }
        else if state.signum() == marker.signum() && count >= abs(state) &&
            body.substring(from:j).trimmingCharacters(in:.whitespaces).isEmpty { outputFence = 0 }
    }
}

final class LineBuffer {
    private(set) var lines = [Paragraph]()
    var offsets = Sums(), visual = Sums()
    var columns = 80
    var count: Int { offsets.total }
    var lineEnding = "\n"
    var string: String {
        var s = ""
        s.reserveCapacity(count)
        for l in lines { s += l.body as String; s += l.ending }
        return s
    }
    init(_ source:String) {
        lines = Self.split(source as NSString,last:"")
        if lines.count > 1 { lineEnding = lines[0].ending }
        updateFences(0,through:lines.count-1)
        reindex()
    }
    private static func split(_ source:NSString,last:String) -> [Paragraph] {
        var result = [Paragraph](), start = 0
        while start < source.length {
            var end = 0, contents = 0
            source.getLineStart(nil,end:&end,contentsEnd:&contents,for:NSRange(location:start,length:0))
            if contents == end { break }
            let part = source.substring(with:NSRange(location:start,length:contents-start))
            let eol = source.substring(with:NSRange(location:contents,length:end-contents))
            result.append(Paragraph(part as NSString,eol))
            start = end
        }
        result.append(Paragraph(source.substring(from:start) as NSString,last))
        return result
    }
    private func reindex() {
        offsets = Sums(lines.map(\.count))
        visual = Sums(lines.map(\.rows))
    }
    func resetLayout(columns:Int) {
        self.columns = max(1,columns)
        for line in lines {
            line.layout = nil
            line.rows = estimate(line)
        }
        visual = Sums(lines.map(\.rows))
    }
    private func estimate(_ line:Paragraph) -> Int { max(1,(line.body.length+columns-1)/columns) }
    private func updateFences(_ from:Int,through:Int) {
        var state = from == 0 ? 0:lines[from-1].outputFence
        for i in from..<lines.count {
            let l = lines[i]
            if i > through && l.inputFence == state { break }
            l.layout = nil
            l.lex(after:state)
            state = l.outputFence
        }
    }
    func text(_ r:NSRange) -> String {
        if r.length == 0 { return "" }
        let a = offsets.index(r.location), b = offsets.index(NSMaxRange(r))
        let start = r.location-offsets.before(a)
        let end = NSMaxRange(r)-offsets.before(b)
        if a == b { return lines[a].body.substring(with:NSRange(location:start,length:end-start)) }
        var s = lines[a].body.substring(from:start)+lines[a].ending
        for i in (a+1)..<b { s += lines[i].body as String; s += lines[i].ending }
        return s+lines[b].body.substring(to:end)
    }
    func clamp(_ position:Int,forward:Bool = false) -> Int {
        let p = min(count,max(0,position))
        let i = offsets.index(p), start = offsets.before(i), line = lines[i]
        let n = p-start
        if n > line.body.length { return start+(forward ? line.count:line.body.length) }
        guard n > 0 && n < line.body.length else { return p }
        let group = line.body.rangeOfComposedCharacterSequence(at:n)
        if n == group.location { return p }
        return start+(forward ? NSMaxRange(group):group.location)
    }
    func valid(_ r:NSRange) -> NSRange {
        let start = clamp(r.location)
        let end = r.length == 0 ? start:clamp(min(r.location,count)+min(r.length,count),forward:true)
        return NSRange(location:start,length:max(0,end-start))
    }
    func replace(_ r:NSRange,with inserted:String) {
        let a = offsets.index(r.location), b = offsets.index(NSMaxRange(r))
        let start = r.location-offsets.before(a)
        let end = NSMaxRange(r)-offsets.before(b)
        let first = lines[a], last = lines[b]
        let newText = first.body.substring(to:start)+inserted+last.body.substring(from:end)
        if a == b && inserted.rangeOfCharacter(from:.newlines) == nil {
            let previous = first.count
            first.body = newText as NSString
            offsets.add(a,first.count-previous)
            updateFences(a,through:a)
        } else {
            let parts = Self.split(newText as NSString,last:last.ending)
            for p in parts { p.rows = estimate(p) }
            lines.replaceSubrange(a...b,with:parts)
            updateFences(a,through:a+parts.count-1)
            reindex()
        }
    }
}
