import AppKit
import ImageIO

// Keep only the block keys and output lengths between updates. The text view
// owns the attributed content, including the native table and image objects.
struct PreviewBlock {
    var key = Data()
    var length = 0
    var imageBytes = 0
    var hasImage = false
    var hasTable = false
    var tableLine:Int?
}

struct PreviewChange {
    let blocks:[PreviewBlock]
    let range:NSRange?  // nil on first display, note switches and style changes
    let content:NSAttributedString
    let hasTables:Bool

    func apply(to storage:NSTextStorage) {
        if let range {
            if range.length != 0 || content.length != 0 {
                storage.replaceCharacters(in:range,with:content)
            }
        } else {
            storage.setAttributedString(content)
        }
    }
}

// Only accessed from the serial preview queue.
final class Renderer {
    typealias Attrs = [NSAttributedString.Key:Any]
    typealias Node = OpaquePointer
    let cache = NSCache<NSString,NSImage>()
#if METAL_EDITOR && !BLIND
    let tokens = PreviewTokens()
#endif
    private var style = Style()
    private var output = NSMutableAttributedString()
    private var folder = URL(fileURLWithPath:"/")
    private var width: CGFloat = 600
    private var remaining = 0
    private var body: NSFont { .systemFont(ofSize:style.size) }

    init() {
        cmark_gfm_core_extensions_ensure_registered()
        cache.totalCostLimit = 12 * 1024 * 1024
    }
    func render(_ source:String, file:URL, style:Style, width:CGFloat, previous:[PreviewBlock]? = nil) -> PreviewChange {
        self.style = style
        self.width = max(width,140)
        folder = file.deletingLastPathComponent()
        remaining = 24 * 1024 * 1024
        output = NSMutableAttributedString()
        defer { output = NSMutableAttributedString() }
        let parser = cmark_parser_new(0)!
        defer { cmark_parser_free(parser) }
        for ext in ["table","strikethrough","tasklist","autolink"] {
            if let e = cmark_find_syntax_extension(ext) { _ = cmark_parser_attach_syntax_extension(parser,e) }
        }
#if METAL_EDITOR && !BLIND
        let parsed = tokens.prepare(source,style:style,width:self.width)
#else
        let parsed = source
#endif
        parsed.withCString { cmark_parser_feed(parser,$0,parsed.utf8.count) }
        guard let root = cmark_parser_finish(parser) else {
            let plain = NSAttributedString(string:source)
            return PreviewChange(blocks:[PreviewBlock(length:plain.length)],range:nil,content:plain,hasTables:false)
        }
        defer { cmark_node_free(root) }

        // Reparse globally so a fence or a reference definition can change
        // earlier blocks. Only typeset the changed span of top-level blocks.
        var nodes = [Node](), blocks = [PreviewBlock]()
        children(root) { node in
            var block = PreviewBlock()
            block.key.append(nodes.isEmpty ? 1:0) // first heading has no top margin
            describe(node,&block,0)
            blocks.append(block)
            nodes.append(node)
        }
        let old = previous ?? []
        var first = 0, start = 0
        while first < min(old.count,blocks.count), old[first].key == blocks[first].key {
            blocks[first].length = old[first].length
            blocks[first].imageBytes = old[first].imageBytes
            start += old[first].length
            remaining -= old[first].imageBytes
            first += 1
        }
        var end = blocks.count, oldEnd = old.count
        while end > first, oldEnd > first, blocks[end-1].key == old[oldEnd-1].key {
            end -= 1
            oldEnd -= 1
            blocks[end].length = old[oldEnd].length
            blocks[end].imageBytes = old[oldEnd].imageBytes
        }
        // A modified image can change how much of the decode budget is left
        // for later images. Re-evaluate those too, keeping the rest intact.
        if blocks[first..<end].contains(where:{ $0.hasImage }) || old[first..<oldEnd].contains(where:{ $0.hasImage }) {
            if let last = blocks[end...].lastIndex(where:{ $0.hasImage }) {
                oldEnd += last+1-end
                end = last+1
            }
        }
        for i in first..<end {
            let before = output.length, budget = remaining
            block(nodes[i],depth:0,prefix:"",quote:false,atStart:start+before == 0)
            blocks[i].length = output.length-before
            blocks[i].imageBytes = budget-remaining
        }
        let removed = old[first..<oldEnd].reduce(0) { $0 + $1.length }
        return PreviewChange(blocks:blocks,range:previous == nil ? nil:NSRange(location:start,length:removed),
                             content:output,hasTables:blocks.contains { $0.hasTable })
    }

    // Exact, delimited UTF-8 rather than Swift String equality, which can
    // consider different UTF-16 lengths equivalent. Include resolved link
    // targets, list state and formatting even when visible text is unchanged.
    private func describe(_ node:Node,_ block:inout PreviewBlock,_ depth:Int) {
        guard depth < 128 else { return }
        let type = kind(node)
        func field(_ value:String) {
            block.key.append(contentsOf:value.utf8)
            block.key.append(0)
        }
        field(type)
        switch type {
#if METAL_EDITOR && !BLIND
        case "text":
            tokens.parts(literal(node)) { text,token in
                field(text)
                if let token { field(tokens.image(token) == nil ? "source":"equation") }
            }
#else
        case "text": field(literal(node))
#endif
        case "code","code_block","html_block","html_inline": field(literal(node))
        case "heading": field(String(cmark_node_get_heading_level(node)))
        case "list": field(String(cmark_node_get_list_type(node))); field(String(cmark_node_get_list_start(node)))
        case "tasklist": field(cmark_gfm_extensions_get_tasklist_item_checked(node) ? "1":"0")
        case "table":
            if depth == 0 { block.tableLine = Int(cmark_node_get_start_line(node))-1 }
            block.hasTable = true
            field(String(cmark_gfm_extensions_get_table_columns(node)))
        case "link": field(target(node))
        case "image":
            block.hasImage = true
            let path = target(node)
            field(path)
            field(imageInfo(path)?.key as String? ?? "")
        default: break
        }
        children(node) { describe($0,&block,depth+1) }
        block.key.append(0)
    }
    private func kind(_ n: Node) -> String { String(cString:cmark_node_get_type_string(n)) }
    private func literal(_ n: Node) -> String { cmark_node_get_literal(n).map { String(cString:$0) } ?? "" }
    private func target(_ n: Node) -> String { cmark_node_get_url(n).map { String(cString:$0) } ?? "" }
    private func append(_ s:String,_ a:Attrs) { output.append(NSAttributedString(string:s,attributes:a)) }
    private func children(_ n:Node,_ body:(Node)->Void) {
        var item = cmark_node_first_child(n)
        while let child = item { body(child); item = cmark_node_next(child) }
    }
    private func inline(_ parent:Node,_ attributes:Attrs,_ level:Int = 0) {
        guard level < 64 else { return }
        children(parent) { n in
            var a = attributes
            let type = kind(n)
            switch type {
            case "text":
#if METAL_EDITOR && !BLIND
                tokens.parts(literal(n)) { text,token in
                    guard let token else { append(text,a); return }
                    var attrs = a
                    if let link = token.link {
                        let parts = link.split(separator:"|",maxSplits:1,omittingEmptySubsequences:false)
                        let name = String(parts[0])
                        attrs[.link] = "leafwiki:"+name
                        attrs[.foregroundColor] = style.accent
                        append(String(parts.last ?? parts[0]),attrs)
                    } else if let formula = tokens.image(token) {
                        if token.display, let p = (a[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle {
                            p.alignment = .center
                            attrs[.paragraphStyle] = p
                        }
                        let att = NSTextAttachment()
                        att.image = formula.image
                        att.attachmentCell = NSTextAttachmentCell(imageCell:formula.image)
                        let part = NSMutableAttributedString(attachment:att)
                        attrs[.baselineOffset] = -formula.depth
                        part.addAttributes(attrs,range:NSRange(location:0,length:part.length))
                        output.append(part)
                    } else { append(text,a) }
                }
#else
                append(literal(n),a)
#endif
            case "html_inline": append(literal(n),a)
            case "softbreak": append(" ",a)
            case "linebreak": append("\u{2028}",a)
            case "code":
                a[.font] = NSFont.monospacedSystemFont(ofSize:style.size*0.9,weight:.regular)
                a[.foregroundColor] = style.styledSyntax ? style.fg : style.green
                a[.backgroundColor] = style.line
                append(literal(n),a)
            case "image":
                if let picture = loadImage(target(n)) {
                    let attachment = NSTextAttachment()
                    attachment.image = picture
                    attachment.attachmentCell = NSTextAttachmentCell(imageCell:picture)
                    let part = NSMutableAttributedString(attachment:attachment)
                    part.addAttributes(a,range:NSRange(location:0,length:part.length))
                    output.append(part)
                } else {
                    a[.foregroundColor] = style.dim
                    append("[Image: ",a); inline(n,a,level+1); append("]",a)
                }
            default:
                switch type {
                case "strong","emph":
                    let font = (a[.font] as? NSFont) ?? body
                    a[.font] = NSFontManager.shared.convert(font,toHaveTrait:type == "strong" ? .boldFontMask : .italicFontMask)
                case "strikethrough": a[.strikethroughStyle] = 1
                case "link":
                    a[.foregroundColor] = style.accent
                    if let url = URL(string:target(n)), ["https","http","mailto"].contains(url.scheme?.lowercased()) { a[.link] = url }
                default: break
                }
                inline(n,a,level+1)
            }
        }
    }
    private func blocks(_ parent:Node, depth:Int, prefix:String = "", quote:Bool = false) {
        guard depth < 48 else { return }
        var first = true
        children(parent) { n in
            block(n,depth:depth,prefix:first ? prefix:"",quote:quote,atStart:false)
            first = false
        }
    }
    private func block(_ n:Node,depth:Int,prefix:String,quote:Bool,atStart:Bool) {
        let type = kind(n)
        let p = NSMutableParagraphStyle()
        p.paragraphSpacing = depth > 0 ? 6:12
        p.lineSpacing = 4
        p.firstLineHeadIndent = CGFloat(max(0,depth-1))*19
        p.headIndent = CGFloat(depth)*19
        var a:Attrs = [.font:body,.foregroundColor:quote ? style.dim:style.fg,.paragraphStyle:p]
        if type == "heading" {
            let level = Int(cmark_node_get_heading_level(n))
            p.paragraphSpacingBefore = atStart ? 0:10
            a[.font] = NSFont.systemFont(ofSize:style.size * (level == 1 ? 1.8:level == 2 ? 1.35:1.12),weight:.semibold)
        }
        if !prefix.isEmpty { append(prefix,a) }
        switch type {
        case "list":
            var i = cmark_node_get_list_start(n)
            let ordered = cmark_node_get_list_type(n) == 2
            children(n) { item in
                var bullet = ordered ? "\(i).  ":"•   "
                if kind(item) == "tasklist" { bullet = cmark_gfm_extensions_get_tasklist_item_checked(item) ? "☑  ":"☐  " }
                blocks(item,depth:depth+1,prefix:bullet,quote:quote)
                i += 1
            }
            return
        case "block_quote": blocks(n,depth:depth+1,prefix:"▎ ",quote:true); return
        case "thematic_break": a[.foregroundColor] = style.dim; append("―  ―  ―",a)
        case "code_block","html_block":
            a[.font] = NSFont.monospacedSystemFont(ofSize:style.size*0.9,weight:.regular)
            a[.foregroundColor] = style.styledSyntax ? style.fg : style.green
            append(literal(n).trimmingCharacters(in:.newlines),a)
        case "table": table(n); return
        default: inline(n,a)
        }
        append("\n",a)
    }
    private func table(_ n:Node) {
        let t = NSTextTable()
        t.numberOfColumns = max(1,Int(cmark_gfm_extensions_get_table_columns(n)))
        t.collapsesBorders = true
        t.setContentWidth(100,type:.percentage)
        var row = 0
        children(n) { r in
            var col = 0
            children(r) { cell in
                let block = NSTextTableBlock(table:t,startingRow:row,rowSpan:1,startingColumn:col,columnSpan:1)
                block.setWidth(8,type:.absolute,for:.padding)
                block.setWidth(0.7,type:.absolute,for:.border)
                block.setBorderColor(style.line)
                if row == 0 { block.backgroundColor = style.active }
                let p = NSMutableParagraphStyle()
                p.textBlocks = [block]
                let a:Attrs = [.font:NSFont.systemFont(ofSize:style.size*0.94,weight:row == 0 ? .semibold:.regular),.foregroundColor:style.fg,.paragraphStyle:p]
                inline(cell,a); append("\n",a)
                col += 1
            }
            row += 1
        }
        append("\n",[.font:NSFont.systemFont(ofSize:6)])
    }
    private func imageInfo(_ path:String) -> (url:URL,key:NSString,pixels:Int)? {
        guard !path.isEmpty, !path.contains("://") || path.hasPrefix("file://") else { return nil }
        let url:URL
        if path.hasPrefix("file://"), let file = URL(string:path), file.isFileURL, file.host == nil || file.host == "" { url = file }
        else { url = URL(fileURLWithPath:path.removingPercentEncoding ?? path,relativeTo:folder).standardizedFileURL }
        guard ["jpg","jpeg","png","heic","webp","gif","bmp","tiff","tif"].contains(url.pathExtension.lowercased()),
              let info = try? url.resourceValues(forKeys:[.contentModificationDateKey,.isRegularFileKey]), info.isRegularFile == true else { return nil }
        let maxPixel = min(2048,Int(width*2))
        let key = "\(url.path):\(info.contentModificationDate?.timeIntervalSince1970 ?? 0):\(maxPixel)" as NSString
        return (url,key,maxPixel)
    }
    private func loadImage(_ path:String) -> NSImage? {
        guard let (url,key,maxPixel) = imageInfo(path) else { return nil }
        if let cached = cache.object(forKey:key) {
            let cost = cached.representations.reduce(0) { $0 + $1.pixelsWide * $1.pixelsHigh * 4 }
            guard cost <= remaining else { return nil }
            remaining -= cost
            return cached
        }
        guard remaining > 0, let source = CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary),
              let cg = CGImageSourceCreateThumbnailAtIndex(source,0,[
                kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:maxPixel,
                kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceShouldCacheImmediately:true
              ] as CFDictionary) else { return nil }
        let cost = cg.bytesPerRow*cg.height
        guard cost <= remaining else { return nil }
        remaining -= cost
        let ratio = min(1,width/CGFloat(cg.width))
        let image = NSImage(cgImage:cg,size:NSSize(width:CGFloat(cg.width)*ratio,height:CGFloat(cg.height)*ratio))
        cache.setObject(image,forKey:key,cost:cost)
        return image
    }
}
