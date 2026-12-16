#if !BLIND
import AppKit

extension LineBuffer {
    // Ranges exclude padding and the optional outer pipes. Escaped pipes are text.
    func cellRange(line i:Int,column:Int) -> NSRange? {
        guard lines.indices.contains(i), column >= 0 else { return nil }
        let s = lines[i].body
        var bars = [Int](), escaped = false
        for k in 0..<s.length {
            let c = s.character(at:k)
            if c == 124 && !escaped { bars.append(k) }
            escaped = c == 92 && !escaped
        }
        guard let first = bars.first, let last = bars.last else { return nil }
        if !s.substring(to:first).trimmingCharacters(in:.whitespaces).isEmpty { bars.insert(-1,at:0) }
        if !s.substring(from:last+1).trimmingCharacters(in:.whitespaces).isEmpty { bars.append(s.length) }
        guard column+1 < bars.count else { return nil }
        var a = bars[column]+1, b = bars[column+1]
        while a < b && [9,32].contains(s.character(at:a)) { a += 1 }
        while b > a && [9,32].contains(s.character(at:b-1)) { b -= 1 }
        return NSRange(location:offsets.before(i)+a,length:b-a)
    }
}

final class MarkdownReader:NSTextView, NSTextFieldDelegate {
    weak var app:App?
    var revision = -1
    private var field:NSTextField?
    private weak var editing:Note?
    private var source = NSRange()
    private var version = -1
#if DESIGN
    // Any extra vertical inset goes below the text, where the status pill sits.
    override var textContainerOrigin:NSPoint { NSPoint(x:super.textContainerOrigin.x,y:24) }
#endif
    override func clicked(onLink link:Any,at charIndex:Int) {
        if let key = link as? String, key.hasPrefix("leafwiki:") {
            app?.openWiki(String(key.dropFirst(9)))
        } else { super.clicked(onLink:link,at:charIndex) }
    }
    @objc func undo(_ sender:Any?) { app?.active?.editor.undo(sender) }
    @objc func redo(_ sender:Any?) { app?.active?.editor.redo(sender) }
    override func mouseDown(with event:NSEvent) {
        if event.clickCount == 2, beginCell(at:convert(event.locationInWindow,from:nil)) { return }
        super.mouseDown(with:event)
    }
    @discardableResult func beginCell(at point:NSPoint) -> Bool {
        guard let app, app.previewHasTables, let note = app.active, note.revision == revision,
              let layout = layoutManager, let storage = textStorage, let box = textContainer else { return false }
        let origin = textContainerOrigin
        let visible = visibleRect.offsetBy(dx:-origin.x,dy:-origin.y)
        let glyphs = layout.glyphRange(forBoundingRect:visible,in:box)
        let range = layout.characterRange(forGlyphRange:glyphs,actualGlyphRange:nil)
        var hit:(NSTextTableBlock,Int,NSRect)?
        storage.enumerateAttribute(.paragraphStyle,in:range) { value,r,stop in
            guard let cell = (value as? NSParagraphStyle)?.textBlocks.first as? NSTextTableBlock else { return }
            let glyph = layout.glyphIndexForCharacter(at:r.location)
            let rect = layout.boundsRect(for:cell,at:glyph,effectiveRange:nil).offsetBy(dx:origin.x,dy:origin.y)
            if rect.contains(point) { hit = (cell,r.location,rect); stop.pointee = true }
        }
        guard let (cell,offset,rect) = hit else { return false }
        var end = 0
        guard let block = app.previewBlocks?.first(where:{ end += $0.length; return end > offset }),
              let header = block.tableLine else { return false }
        let line = header+cell.startingRow+(cell.startingRow == 0 ? 0:1)
        guard let r = note.editor.buffer.cellRange(line:line,column:cell.startingColumn) else { return false }
        let input = NSTextField()
        input.font = .systemFont(ofSize:app.style.size*0.94)
        input.stringValue = note.editor.buffer.text(r)
        input.usesSingleLineMode = true
        input.cell?.isScrollable = true
        input.setAccessibilityLabel("Edit Markdown table cell")
        input.frame = NSRect(x:rect.minX+2,y:rect.minY+3,width:max(32,rect.width-4),height:ceil(app.style.size+10))
        input.delegate = self
        editing = note; source = r; version = revision; field = input
        addSubview(input)
        input.selectText(nil)
        return true
    }
    func control(_ control:NSControl,textView:NSTextView,doCommandBy command:Selector) -> Bool {
        if command == #selector(cancelOperation(_:)) { finishCell(cancel:true); return true }
        if command == #selector(insertNewline(_:)) || command == #selector(insertTab(_:)) {
            finishCell(); return true
        }
        return false
    }
    func controlTextDidEndEditing(_ obj:Notification) { finishCell() }
    func finishCell(cancel:Bool = false) {
        guard let field else { return }
        let raw = field.currentEditor()?.string ?? field.stringValue
        self.field = nil
        field.delegate = nil
        if field.currentEditor() != nil { window?.makeFirstResponder(self) }
        field.removeFromSuperview()
        guard !cancel, let app,let n = editing,n === app.active,n.revision == version else { return }
        var result = "", escaped = false
        for char in raw {
            if char == "|" && !escaped { result.append("\\") }
            result.append(char.isNewline ? " ":char)
            escaped = char == "\\" && !escaped
        }
        if escaped { result.append("\\") }
        let e = n.editor
        guard result != e.buffer.text(source) else { return }
        let y = app.preview?.contentView.bounds.minY
        e.write(result,over:source)
        app.pendingPreviewY = y
        app.requestPreview(now:true)
    }
}
#endif
