import AppKit

// Run with the command in Metal/README.md. No windows or user files are opened.
@main struct PreviewTests {
    static func main() {
        _ = NSApplication.shared
        let reader = NSTextView(usingTextLayoutManager:false)
        reader.isEditable = false
        reader.textContainerInset = NSSize(width:22,height:24)
        let scroll = makeScroll(reader)
        let layout = reader.layoutManager!, box = reader.textContainer!
        let storage = reader.textStorage!
        let renderer = Renderer()
        let url = URL(fileURLWithPath:"Test.md")
        var style = Style()
        style.size = 16
        var previous:[PreviewBlock]?
        @discardableResult func update(_ text:String) -> PreviewChange {
            let change = renderer.render(text,file:url,style:style,width:box.containerSize.width,previous:previous)
            change.apply(to:storage)
            layout.ensureLayout(for:box)
            previous = change.blocks
            let reference = renderer.render(text,file:url,style:style,width:box.containerSize.width).content
            precondition(storage.string.utf16.elementsEqual(reference.string.utf16))
            precondition(change.blocks.reduce(0) { $0 + $1.length } == storage.length)
            return change
        }
        let table = """
        | | Stock | Weight edit | LoRA |
        |---|---|---|---|
        | Calls made where the model was able to answer correctly on a long response | 53 % / 55 % | 75 % / 74 % | 91 % / 89 % |
        | Next question | 10 | 12 | 42 |

        """
        func firstTable() -> NSTextTable {
            let index = (storage.string as NSString).range(of:"Stock").location
            let paragraph = storage.attribute(.paragraphStyle,at:index,effectiveRange:nil) as! NSParagraphStyle
            return (paragraph.textBlocks[0] as! NSTextTableBlock).table
        }
        let many = String(repeating:"\n\n"+table,count:110)
        precondition(update("Before"+many).hasTables)
        let original = firstTable()
        let patch = update("Before 🦊"+many)
        precondition(patch.range == NSRange(location:0,length:7) && firstTable() === original)
        let edited = many.replacingOccurrences(of:"53 %",with:"54 %",range:many.startIndex..<many.index(many.startIndex,offsetBy:table.count))
        let cell = update("Before 🦊"+edited)
        precondition(cell.content.length < 300 && firstTable() !== original)
        var height:CGFloat = 0
        for width in [700,420,820,510] {
            scroll.frame.size.width = CGFloat(width)
            scroll.tile()
            layout.ensureLayout(for:box)
            if width == 420 { precondition(reader.frame.height > height) }
            height = reader.frame.height
            for fraction in [0.0,0.6,1.0,0.3,0.0] {
                let y = fraction * (height-scroll.contentSize.height)
                scroll.contentView.scroll(to:NSPoint(x:0,y:y))
                let visible = reader.visibleRect.offsetBy(dx:-22,dy:-24)
                let glyphs = layout.glyphRange(forBoundingRect:visible,in:box)
                precondition(glyphs.length > 0)
                if fraction == 1 { precondition(NSMaxRange(glyphs) == layout.numberOfGlyphs) }
            }
        }
        print("PASS wrapped cells, unchanged table reuse, cell update, scroll and resize across 110 tables")
        for text in ["","# Title\n\nCafé","# Title\n\nCafe\u{301}","Intro\n\n# Title\n\nCafe\u{301}",
                     "Intro\n\n```\n# Title\n\nCafe\u{301}","Intro\n\n```\n# Title\n```\n\nCafe\u{301}",
                     "- [ ] work","- [x] work","1. thing","3. thing","hello","**hello**"] {
            update(text)
        }
        let font = storage.attribute(.font,at:0,effectiveRange:nil) as! NSFont
        precondition(NSFontManager.shared.traits(of:font).contains(.boldFontMask))
        for host in ["one.example","two.example"] {
            update("[test][ref]\n\nUnchanged\n\n[ref]: https://"+host)
            let link = storage.attribute(.link,at:0,effectiveRange:nil) as? URL
            precondition(link?.host == host)
        }
        let image = URL(fileURLWithPath:"Metal Notes/leaf-icon.png").absoluteString
        let imageNote = "Intro\n\n![icon](\(image))\n\nEnd"
        update(imageNote)
        precondition(storage.containsAttachments(in:NSRange(location:0,length:storage.length)))
        let after = update(imageNote+"!")
        precondition(after.content.string == "End!\n")
        precondition(storage.containsAttachments(in:NSRange(location:0,length:storage.length)))
        update(imageNote.replacingOccurrences(of:image,with:"missing.png"))
        precondition(storage.string.contains("[Image: icon]"))
        update("")
        precondition(update("").content.length == 0)
        print("PASS Unicode, insertions, deletions, lists, fences, formatting, distant reference links and local images")
    }
}
