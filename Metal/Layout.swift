import AppKit

// One shaped, wrapped line. Store tiles relative to its baseline, not its
// document position. Scrolling and edits above the line can reuse the batch.
final class Row {
    let line:CTLine
    let range:NSRange
    let width:CGFloat
    private var generation = -1
    private var tiles = [Tile]()
    init(_ line:CTLine) {
        self.line = line
        let r = CTLineGetStringRange(line)
        range = NSRange(location:r.location,length:r.length)
        width = CGFloat(CTLineGetTypographicBounds(line,nil,nil,nil))
    }
    func x(_ index:Int) -> CGFloat {
        guard range.length > 0 else { return 0 }
        return CTLineGetOffsetForStringIndex(line,min(max(index,range.location),NSMaxRange(range)),nil)
    }
    func offset(_ x:CGFloat) -> Int {
        guard range.length > 0 else { return 0 }
        let n = CTLineGetStringIndexForPosition(line,CGPoint(x:x,y:0))
        return n == kCFNotFound ? NSMaxRange(range):n
    }
    func emit(_ atlas:Atlas, origin:SIMD2<Float>,into result:inout [Tile]) {
        if generation != atlas.generation {
            tiles.removeAll(keepingCapacity:true)
            for run in CTLineGetGlyphRuns(line) as! [CTRun] {
                let attrs = CTRunGetAttributes(run) as NSDictionary
                guard let font = attrs[NSAttributedString.Key.font] as? NSFont else { continue }
                let color = (attrs[NSAttributedString.Key.foregroundColor] as? NSColor ?? .white).rgba
                let n = CTRunGetGlyphCount(run)
                var ids = [CGGlyph](repeating:0,count:n)
                var positions = [CGPoint](repeating:.zero,count:n)
                CTRunGetGlyphs(run,CFRange(),&ids)
                CTRunGetPositions(run,CFRange(),&positions)
                for j in 0..<n {
                    guard let stamp = atlas.glyph(ids[j],font:font),stamp.uv.z > 0 else { continue }
                    let x = Float((positions[j].x*atlas.scale).rounded()) + stamp.dx
                    let y = Float((-positions[j].y*atlas.scale).rounded()) + stamp.dy
                    tiles.append(Tile(x,y,stamp.uv.z,stamp.uv.w,stamp.colored ? Vec4(repeating:1):color,uv:stamp.uv))
                }
            }
            generation = atlas.generation
        }
        for var t in tiles {
            t.rect.x += origin.x
            t.rect.y += origin.y
            result.append(t)
        }
    }
}

final class Typesetter {
    let buffer:LineBuffer
    var style:Style
    private var attributes:[NSAttributedString.Key:Any]
    private var faces = [UInt:NSFont]()
    private(set) var height:CGFloat = 24, baseline:CGFloat = 18, advance:CGFloat = 10
    private(set) var width:CGFloat = 0
    var builds = 0
    private var retained = [Paragraph]()
    private var numbers = [Int:Row]()
    init(_ buffer:LineBuffer,_ style:Style) {
        self.buffer = buffer
        self.style = style
        attributes = style.text
        let font = style.font
        let ct = font as CTFont
        height = ceil(CTFontGetAscent(ct)+CTFontGetDescent(ct)+CTFontGetLeading(ct)+style.spacing)
        baseline = ceil(CTFontGetAscent(ct)+style.spacing/2)
        advance = max(1,("M" as NSString).size(withAttributes:attributes).width)
        resize(700)
    }
    func resize(_ value:CGFloat) {
        let w = max(20,floor(value))
        if w == width { return }
        width = w
        retained.removeAll()
        buffer.resetLayout(columns:Int(w/advance))
    }
    func rows(_ index:Int) -> [Row] {
        let p = buffer.lines[index]
        if let cache = p.layout { return cache }
        builds += 1
        let str = p.body as String
        let content = NSMutableAttributedString(string:str,attributes:attributes)
        let range = NSRange(location:0,length:p.body.length)
        let fence:Fence = p.inputFence == 0 && p.outputFence == 0 ? .none : p.inputFence != 0 && p.outputFence != 0 ? .body : .line
        if range.length > 0 && range.length < 16384 {
            for (r,role) in Markdown.spans(p.body,fence) where r.length > 0 && NSMaxRange(r) <= range.length {
                if role == .emphasisMark && !style.styledSyntax { continue }
                content.addAttribute(.foregroundColor,value:style.color(role),range:r)
                let traits = style.traits(role)
                if !traits.isEmpty { content.addAttribute(.font,value:face(traits),range:r) }
            }
        } else if fence != .none {
            content.addAttribute(.foregroundColor,value:style.color(.fenceBody),range:range)
        }
        var rows = [Row]()
        if content.length == 0 {
            rows.append(Row(CTLineCreateWithAttributedString(content)))
        } else {
            let setter = CTTypesetterCreateWithAttributedString(content)
            var k = 0
            while k < content.length {
                var count = CTTypesetterSuggestLineBreak(setter,k,width)
                if count <= 0 { count = NSMaxRange(p.body.rangeOfComposedCharacterSequence(at:k))-k }
                rows.append(Row(CTTypesetterCreateLine(setter,CFRange(location:k,length:count))))
                k += count
            }
        }
        buffer.visual.add(index,rows.count-p.rows)
        p.rows = rows.count
        p.layout = rows
        if retained.last !== p {
            retained.append(p)
            if retained.count > 384 {
                let expired = retained.prefix(128)
                for q in expired where q !== p { q.layout = nil }
                retained.removeFirst(128)
            }
        }
        return rows
    }
    // Bold and italic members of the editor font, for styled themes.
    private func face(_ traits:NSFontTraitMask) -> NSFont {
        if let f = faces[traits.rawValue] { return f }
        var f = style.font
        if traits.contains(.boldFontMask) { f = NSFontManager.shared.convert(f,toHaveTrait:.boldFontMask) }
        if traits.contains(.italicFontMask) { f = NSFontManager.shared.convert(f,toHaveTrait:.italicFontMask) }
        faces[traits.rawValue] = f
        return f
    }
    // Shaped line number for the gutter. The current line is drawn brighter.
    func number(_ n:Int,current:Bool) -> Row {
        let key = n*2+(current ? 1:0)
        if let row = numbers[key] { return row }
        if numbers.count > 2048 { numbers.removeAll(keepingCapacity:true) }
        let font = style.font
        let color = current ? style.gutterCurrent : style.gutter
        let row = Row(CTLineCreateWithAttributedString(NSAttributedString(string:String(n),attributes:[.font:font,.foregroundColor:color,.ligature:0])))
        numbers[key] = row
        return row
    }
    func locate(_ offset:Int) -> (line:Int,sub:Int,row:Row,visual:Int,x:CGFloat) {
        let i = buffer.offsets.index(offset)
        let local = offset-buffer.offsets.before(i)
        let r = rows(i)
        let sub = r.lastIndex(where:{ $0.range.location <= local }) ?? 0
        return (i,sub,r[sub],buffer.visual.before(i)+sub,r[sub].x(local))
    }
    func position(_ index:Int,x:CGFloat) -> Int {
        if index < 0 { return 0 }
        if index >= buffer.visual.total { return buffer.count }
        let i = buffer.visual.index(index)
        let rs = rows(i)
        let sub = min(rs.count-1,index-buffer.visual.before(i))
        let row = rs[sub]
        var pos = row.offset(x)
        if sub+1 < rs.count && pos >= NSMaxRange(row.range) { pos = max(row.range.location,pos-1) }
        return buffer.clamp(buffer.offsets.before(i)+pos)
    }
}
