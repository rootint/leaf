import AppKit

func rgb(_ n: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(n >> 16)/255, green: CGFloat((n >> 8) & 255)/255, blue: CGFloat(n & 255)/255, alpha: 1)
}

struct Style: Equatable {
    static let defaults = UserDefaults.standard
    // 0 Graphite, 1 Paper, 2 RandoM (the Sublime Text colour scheme).
    static let themes = ["Graphite","Paper","RandoM"]
    var theme = (defaults.object(forKey:"theme") as? Int).map { min(max($0,0),2) } ?? (defaults.bool(forKey:"light") ? 1:0)
    var dark:Bool { theme != 1 }
    private func pick(_ graphite:Int,_ paper:Int,_ randoM:Int) -> NSColor { rgb([graphite,paper,randoM][theme]) }
    var size = CGFloat(defaults.double(forKey:"size")).clamped(12...36)
    var family = defaults.string(forKey:"font") ?? "Comic Code Ligatures"
    // Style name of an upright member of the family, such as "Medium". Empty means the regular weight.
    var face = defaults.string(forKey:"fontFace") ?? ""
    // Line height as a multiple of the font's natural line height.
    var lineHeight:CGFloat = 1.3
    var columns = defaults.integer(forKey:"columns")
    var ligatures = !defaults.bool(forKey:"noLigatures")
    // ⌘D adds the next occurrence in any letter case. On unless turned off.
    var ignoreCase = !defaults.bool(forKey:"selectMatchCase")
    var typewriter = defaults.bool(forKey:"typewriter")
    var smoothCaret = !defaults.bool(forKey:"noSmoothCaret")
    // How much focus mode dims the other paragraphs, in percent. 0 turns it off.
    var focusDim = defaults.object(forKey:"focusDim") == nil ? 60:min(90,max(0,defaults.integer(forKey:"focusDim")))
    var sync = !defaults.bool(forKey:"noSync")
    var lineNumbers = defaults.bool(forKey:"lineNumbers")
    init() {
        if let stored = Self.defaults.object(forKey:"lineHeight") as? Double {
            lineHeight = CGFloat(stored).clamped(1...2.5)
        } else {
            // Older builds stored extra points between lines.
            let legacy = CGFloat(Self.defaults.double(forKey:"spacing")).clamped(0...16)
            lineHeight = ((natural+legacy)/natural*20).rounded()/20
        }
    }
    // Upright members of a family as (style name, weight -1…1), lightest first.
    static func faces(_ family:String) -> [(name:String,weight:CGFloat)] {
        let members = NSFontManager.shared.availableMembers(ofFontFamily:family) ?? []
        return members.compactMap { m -> (String,CGFloat)? in
            guard m.count >= 4, let ps = m[0] as? String, let name = m[1] as? String,
                  let traits = m[3] as? UInt, traits & NSFontTraitMask.italicFontMask.rawValue == 0,
                  let font = NSFont(name:ps,size:12) else { return nil }
            return (name,weight(font))
        }.sorted { $0.1 < $1.1 }
    }
    static func weight(_ font:NSFont) -> CGFloat {
        let traits = font.fontDescriptor.object(forKey:.traits) as? [NSFontDescriptor.TraitKey:Any]
        return (traits?[.weight] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
    }
    var font: NSFont {
        if !face.isEmpty, let m = NSFontManager.shared.availableMembers(ofFontFamily:family)?.first(where:{ $0.count > 1 && $0[1] as? String == face }),
           let name = m[0] as? String, let f = NSFont(name:name,size:size) { return f }
        return NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size)
        ?? NSFont(name: family, size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }
    var natural:CGFloat {
        let ct = font as CTFont
        return CTFontGetAscent(ct)+CTFontGetDescent(ct)+CTFontGetLeading(ct)
    }
    // Points added below each line to reach the chosen line height.
    var spacing:CGFloat { (natural*(lineHeight-1)).rounded() }
    var bg: NSColor { pick(0x1B1D22,0xFDFCF9,0x181818) }
    var side: NSColor { pick(0x16181C,0xF2F1EE,0x1B1B1B) }
    var line: NSColor { pick(0x30333B,0xE2E0DA,0x222222) }
#if DESIGN
    // The Design build is monochrome: white accents on dark, black on light.
    var active: NSColor { fg.withAlphaComponent(0.10) }
    var accent: NSColor { dark ? rgb(0xFFFFFF):rgb(0x000000) }
#else
    var active: NSColor { pick(0x293345,0xDFE8F7,0x183329) }
    var accent: NSColor { pick(0x9BBFFB,0x325CA2,0x05BC79) }
#endif
    var fg: NSColor { pick(0xDADDE5,0x2F3239,0xDDDDDD) }
    var dim: NSColor { pick(0x9CA4B3,0x656976,0x888888) }
    var gold: NSColor { pick(0xEFC38C,0x985914,0xDF960E) }
    var green: NSColor { pick(0x92CEBA,0x1B6F60,0x05BC70) }
    var lilac: NSColor { pick(0xC4AFED,0x77519C,0x0EAEDF) }
    // Editor details. RandoM follows the Sublime scheme's globals.
    var caret: NSColor { theme == 2 ? rgb(0xFAFAFA) : accent }
    var selection: NSColor { theme == 2 ? NSColor(white:1,alpha:0.15) : accent.withAlphaComponent(0.28) }
    var currentLine: NSColor? { theme == 2 ? rgb(0x1B1B1B) : nil }
    var gutter: NSColor { theme == 2 ? rgb(0x505050) : dim.withAlphaComponent(0.5) }
    var gutterCurrent: NSColor { theme == 2 ? rgb(0xFFFFFF) : dim }
    // RandoM also uses bold and italic faces for Markdown, like Sublime.
    var styledSyntax:Bool { theme == 2 }
    func color(_ role:Role) -> NSColor {
        guard theme == 2 else {
            switch role {
            case .h1,.h2,.h3,.h4,.h5,.h6,.headingMark,.linkText,.linkURL,.linkPunct,.linkTitle,.image,.refName,.footnote,
                 .alertNote,.alertTip,.alertImportant,.alertWarning,.alertCaution: return accent
            case .bold,.boldItalic: return gold
            case .italic,.bullet,.checkBox,.checkMark,.quoteMark,.tablePipe: return lilac
            case .emphasisMark: return fg
            case .code,.codeMark,.fenceMark,.fenceLang,.fenceBody: return green
            case .rule: return dim
            case .quoteText,.strike,.escape,.math,.tag: return fg
            }
        }
        switch role {
        case .h1,.tag,.boldItalic: return rgb(0xC04141)
        case .h2,.linkPunct,.alertNote: return rgb(0x0D79DE)
        case .h3,.italic: return rgb(0x05BC70)
        case .h4,.linkURL,.linkTitle: return rgb(0xDFDF0E)
        case .h5,.bold,.code: return rgb(0xDF960E)
        case .h6,.image,.escape,.math: return rgb(0x7C26EC)
        case .headingMark,.emphasisMark,.strike,.codeMark,.fenceMark,.checkBox,.rule: return rgb(0x606060)
        case .fenceBody: return fg
        case .fenceLang,.refName: return rgb(0x0EDFA7)
        case .linkText,.footnote,.bullet: return rgb(0x0EAEDF)
        case .checkMark,.quoteMark,.alertTip: return accent
        case .quoteText: return rgb(0x888888)
        case .alertImportant: return rgb(0xB60CC9)
        case .alertWarning: return rgb(0xE5C07B)
        case .alertCaution: return rgb(0xE06C75)
        case .tablePipe: return rgb(0x505050)
        }
    }
    func traits(_ role:Role) -> NSFontTraitMask {
        guard styledSyntax else { return [] }
        switch role {
        case .h1,.h2,.h3,.h4,.h5,.h6,.bold,.bullet,.checkMark,.rule,.alertNote,.alertTip,.alertImportant,.alertWarning,.alertCaution: return .boldFontMask
        case .italic,.strike,.quoteText,.fenceLang,.footnote: return .italicFontMask
        case .boldItalic: return [.boldFontMask,.italicFontMask]
        default: return []
        }
    }
    var text: [NSAttributedString.Key:Any] {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = spacing
        p.defaultTabInterval = ("    " as NSString).size(withAttributes: [.font: font]).width
        p.tabStops = []
        return [.font:font, .foregroundColor:fg, .paragraphStyle:p, .ligature:ligatures ? 1:0]
    }
    func save() {
        let d = Self.defaults
        d.set(theme,forKey:"theme"); d.set(!dark,forKey:"light"); d.set(family,forKey:"font"); d.set(size,forKey:"size")
        d.set(face,forKey:"fontFace"); d.set(Double(lineHeight),forKey:"lineHeight"); d.set(columns,forKey:"columns")
        d.set(typewriter,forKey:"typewriter")
        d.set(!sync,forKey:"noSync"); d.set(!ligatures,forKey:"noLigatures"); d.set(!ignoreCase,forKey:"selectMatchCase"); d.set(!smoothCaret,forKey:"noSmoothCaret"); d.set(focusDim,forKey:"focusDim"); d.set(lineNumbers,forKey:"lineNumbers")
    }
}
extension CGFloat {
    func clamped(_ r: ClosedRange<CGFloat>) -> CGFloat { Swift.min(Swift.max(self,r.lowerBound),r.upperBound) }
}

#if !METAL_EDITOR
typealias Editor = NativeEditor
#endif
#if !METAL_EDITOR || BLIND
final class NativeEditor: NSTextView {
    func configure(_ source:String,paint:Highlighter) {
        self.allowsUndo = true
        self.undoStack.levelsOfUndo = 200
        self.isRichText = false
        self.isAutomaticQuoteSubstitutionEnabled = false
        self.isAutomaticDashSubstitutionEnabled = false
        self.isAutomaticTextReplacementEnabled = false
        self.isAutomaticSpellingCorrectionEnabled = false
        self.isContinuousSpellCheckingEnabled = false
        self.isAutomaticLinkDetectionEnabled = false
        self.isAutomaticDataDetectionEnabled = false
        self.isAutomaticTextCompletionEnabled = false
        self.inlinePredictionType = .no
        if #available(macOS 15, *) { self.writingToolsBehavior = .none }
        self.smartInsertDeleteEnabled = false
        self.isIncrementalSearchingEnabled = true
        self.registerForDraggedTypes([.fileURL])
        self.textContainerInset = NSSize(width:25,height:23)
        paint.install(self)
        self.string = source
    }
    func applyStyle(_ s:Style,paint:Highlighter) {
        paint.style = s
        self.insertionPointColor = s.caret
        self.selectedTextAttributes = [.backgroundColor:s.selection]
        let attrs = s.text
        self.defaultParagraphStyle = attrs[.paragraphStyle] as? NSParagraphStyle
        self.textStorage?.setAttributes(attrs,range:NSRange(location:0,length:self.textStorage?.length ?? 0))
        self.typingAttributes = attrs
        if let m = self.textLayoutManager { m.invalidateRenderingAttributes(for:m.documentRange) }
    }
    var note: URL?
    var onEscape: (() -> Void)?
    var undoStack = UndoManager()
    override var undoManager: UndoManager? { undoStack }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
    override func paste(_ sender: Any?) { pasteAsPlainText(sender) }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if picture(sender) != nil { return .link }
        return super.draggingEntered(sender)
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if picture(sender) != nil { return .link }
        return super.draggingUpdated(sender)
    }
    private func picture(_ sender: NSDraggingInfo) -> URL? {
        guard let file = (sender.draggingPasteboard.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL])?.first,
              ["png","jpg","jpeg","webp","gif","heic","tif","tiff","bmp"].contains(file.pathExtension.lowercased()) else { return nil }
        return file
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let file = picture(sender) else { return super.performDragOperation(sender) }
        let folder = note?.deletingLastPathComponent().path ?? ""
        let path = file.path.hasPrefix(folder + "/") ? String(file.path.dropFirst(folder.count + 1)) : file.path
        let label = file.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "]", with: "\\]")
        let escaped = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        let index = characterIndexForInsertion(at: convert(sender.draggingLocation,from:nil))
        insertText("![\(label)](<\(escaped)>)",replacementRange:NSRange(location:index,length:0))
        return true
    }
}

// TextKit asks for paint attributes as paragraphs enter the viewport.
// These don't alter the file, the undo history or the glyph metrics.
final class Highlighter {
    var style = Style()
    private var fences = [(offset:Int, open:UInt16)]()
    private var scanned = 0
    var validations = 0
    func reset(from index: Int = 0) {
        scanned = min(index,scanned)
        while let last = fences.last, last.offset >= scanned { fences.removeLast() }
    }
    private func isCode(_ text: NSString, at pos: Int) -> Bool {
        while scanned <= pos && scanned < text.length {
            let r = text.lineRange(for: NSRange(location:scanned,length:0))
            if r.length == 0 { break }
            var i = r.location
            while i < min(NSMaxRange(r),r.location+3) && text.character(at:i) == 32 { i += 1 }
            if i+2 < NSMaxRange(r) {
                let c = text.character(at:i)
                if (c == 96 || c == 126) && text.character(at:i+1) == c && text.character(at:i+2) == c {
                    let prior = fences.last?.open ?? 0
                    if prior == 0 || prior == c { fences.append((r.location,prior == c ? 0 : c)) }
                }
            }
            scanned = NSMaxRange(r)
        }
        var a = 0, b = fences.count
        while a < b {
            let m = (a+b)/2
            if fences[m].offset <= pos { a = m+1 } else { b = m }
        }
        return a > 0 && (fences[a-1].open != 0 || fences[a-1].offset == pos)
    }
    func install(_ editor: NativeEditor) {
        editor.textLayoutManager?.renderingAttributesValidator = { [weak self,weak editor] manager,fragment in
            guard let self, let text = editor?.textStorage?.mutableString, let cm = manager.textContentManager else { return }
            let r = fragment.rangeInElement
            let pos = cm.offset(from:cm.documentRange.location,to:r.location)
            let length = cm.offset(from:r.location,to:r.endLocation)
            guard pos >= 0, length > 0, pos+length <= text.length else { return }
            self.validations += 1
            let code = self.isCode(text,at:pos)
            manager.setRenderingAttributes([:],for:r)
            guard length < 16384 else {
                if code { manager.setRenderingAttributes([.foregroundColor:self.style.color(.fenceBody)],for:r) }
                return
            }
            let line = text.substring(with:NSRange(location:pos,length:length)).trimmingCharacters(in:.newlines) as NSString
            let trimmed = line.trimmingCharacters(in:.whitespaces)
            let fence:Fence = !code ? .none : trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") ? .line : .body
            for (span,role) in Markdown.spans(line,fence) where span.length > 0 {
                if role == .emphasisMark && !self.style.styledSyntax { continue }
                guard let start = cm.location(r.location,offsetBy:span.location),
                      let end = cm.location(start,offsetBy:span.length),
                      let range = NSTextRange(location:start,end:end) else { continue }
                manager.setRenderingAttributes([.foregroundColor:self.style.color(role)],for:range)
            }
        }
    }
}
#endif
func makeScroll(_ text: NSTextView) -> NSScrollView {
    let scroll = NSScrollView(frame:NSRect(x:0,y:0,width:700,height:560))
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.drawsBackground = false
    scroll.automaticallyAdjustsContentInsets = false
    text.frame = scroll.bounds
    text.minSize = NSSize(width:0,height:1)
    text.maxSize = NSSize(width:CGFloat.greatestFiniteMagnitude,height:CGFloat.greatestFiniteMagnitude)
    text.isVerticallyResizable = true
    text.isHorizontallyResizable = false
    text.autoresizingMask = [.width]
    text.textContainer?.containerSize = NSSize(width:scroll.contentSize.width,height:CGFloat.greatestFiniteMagnitude)
    text.textContainer?.widthTracksTextView = true
    text.drawsBackground = false
    text.usesFindBar = true
    scroll.documentView = text
    return scroll
}
