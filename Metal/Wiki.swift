#if !BLIND
import AppKit

struct WikiNote {
    let url:URL, name:String
    static func list(_ root:URL?,open:[URL]) -> [WikiNote] {
        var files = [URL]()
        if let root, let scan = fm.enumerator(at:root,includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey],options:[.skipsHiddenFiles,.skipsPackageDescendants]) {
            for case let file as URL in scan where extensions.contains(file.pathExtension.lowercased()) {
                guard let info = try? file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]),
                      info.isRegularFile == true, info.isSymbolicLink != true else { continue }
                files.append(file.standardizedFileURL)
            }
        } else { files = open }
        let groups = Dictionary(grouping:files,by:{ $0.deletingPathExtension().lastPathComponent.lowercased() })
        return files.map { file in
            let stem = file.deletingPathExtension().lastPathComponent
            let duplicates = (groups[stem.lowercased()]?.count ?? 0) > 1
            let name = duplicates && root != nil ? String(file.path.dropFirst(root!.path.count+1)) : stem
            return WikiNote(url:file,name:name)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

extension App {
    func wikiNotes(_ reply:@escaping ([WikiNote])->Void) {
        let root = workspaceFree ? nil:book.root.url.standardizedFileURL
        let open = workspaceFree ? tabs:[]
        DispatchQueue.global(qos:.userInitiated).async {
            let notes = WikiNote.list(root,open:open)
            DispatchQueue.main.async { reply(notes) }
        }
    }
    func openWiki(_ name:String) {
        let key = name.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        let root = book.root.url.path, origin = active?.url
        wikiNotes { [weak self] files in
            guard let self, self.active?.url == origin, self.ready else { return }
            let matches = files.filter {
                let relative = String($0.url.path.dropFirst(root.count+1)).lowercased()
                return $0.name.lowercased() == key || relative == key || (relative as NSString).deletingPathExtension == key ||
                    $0.url.lastPathComponent.lowercased() == key || $0.url.deletingPathExtension().lastPathComponent.lowercased() == key
            }
            if let file = matches.first(where: { $0.name.lowercased() == key }) ??
                matches.first(where: { $0.url.deletingLastPathComponent() == origin?.deletingLastPathComponent() }) ?? matches.first {
                self.openNote(file.url)
            } else { NSSound.beep() }
        }
    }
}

extension Editor {
    func followWiki(at point:NSPoint) -> Bool {
        let pos = characterIndexForInsertion(at:point), i = buffer.offsets.index(pos)
        let line = buffer.lines[i], k = pos-buffer.offsets.before(i)
        guard line.inputFence == 0, let regex = try? NSRegularExpression(pattern:#"\[\[([^\]\[|]+)(?:\|[^\]]*)?\]\]"#) else { return false }
        for match in regex.matches(in:line.body as String,range:NSRange(location:0,length:line.body.length)) where NSLocationInRange(k,match.range) {
            (window?.delegate as? App)?.openWiki(line.body.substring(with:match.range(at:1)))
            return true
        }
        return false
    }
    func updateWiki() {
        let i = buffer.offsets.index(head), line = buffer.lines[i], k = head-buffer.offsets.before(i)
        guard k >= 2, head == anchor, extras.isEmpty, !hasMarkedText(), line.inputFence == 0,
              let app = window?.delegate as? App else { wiki?.dismiss(); return }
        let r = line.body.range(of:"[[",options:.backwards,range:NSRange(location:max(0,k-200),length:min(k,200)))
        guard r.location != NSNotFound else { wiki?.dismiss(); return }
        let query = line.body.substring(with:NSRange(location:NSMaxRange(r),length:k-NSMaxRange(r)))
        guard !query.contains(where:{ "[]|".contains($0) }) else { wiki?.dismiss(); return }
        if wiki == nil {
            let session = WikiCompletion(self)
            wiki = session
            app.wikiNotes { [weak session] notes in session?.notes = notes; session?.display() }
        }
        wiki?.query = query
        wiki?.display()
    }
}

final class WikiCompletion:NSObject {
    weak var editor:Editor?
    var notes = [WikiNote](), names = [String]()
    var query = "" { didSet { if query != oldValue { index = 0 } } }
    var index = 0
    private let box = Panel()
    init(_ editor:Editor) { self.editor = editor }
    func dismiss() {
        box.removeFromSuperview()
        editor?.wiki = nil
    }
    func display() {
        guard let e = editor, e.wiki === self, let canvas = e.superview else { dismiss(); return }
        names = notes.lazy.map(\.name).filter { self.query.isEmpty || $0.localizedCaseInsensitiveContains(self.query) }.prefix(7).map { $0 }
        box.subviews.forEach { $0.removeFromSuperview() }
        guard !names.isEmpty else { box.removeFromSuperview(); return }
        index = min(index,names.count-1)
        let p = e.layoutEngine.locate(e.head)
        let pos = e.convert(NSPoint(x:e.textX+p.x,y:e.padY+CGFloat(p.visual)*e.lineH-e.scrollY),to:canvas)
        let h = CGFloat(names.count)*28+8, w = min(320,canvas.bounds.width-16)
        let y = pos.y+e.lineH+h < canvas.bounds.height ? pos.y+e.lineH+2:pos.y-h-2
        box.frame = NSRect(x:min(pos.x,canvas.bounds.width-w-8),y:max(4,y),width:w,height:h)
        box.fill(e.style.bg)
        box.layer?.cornerRadius = 9
        box.layer?.borderColor = e.style.dim.withAlphaComponent(0.5).cgColor
        box.layer?.borderWidth = 1
        box.layer?.zPosition = 60
        for (i,name) in names.enumerated() {
            let b = NSButton(title:"   "+name,target:self,action:#selector(pick(_:)))
            b.frame = NSRect(x:4,y:4+CGFloat(i)*28,width:w-8,height:28)
            b.font = .systemFont(ofSize:13)
            b.tag = i
            b.isBordered = false
            b.lineBreakMode = .byTruncatingMiddle
            b.alignment = .left
            b.wantsLayer = true
            b.layer?.cornerRadius = 6
            b.layer?.backgroundColor = (index == i ? e.style.active:NSColor.clear).cgColor
            box.addSubview(b)
        }
        if box.superview == nil { canvas.addSubview(box) }
    }
    func handle(_ event:NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) { dismiss(); return false }
        if event.keyCode == 53 { dismiss(); return true }
        guard !names.isEmpty else { return false }
        switch event.keyCode {
        case 125,126: index = (index+names.count+(event.keyCode == 125 ? 1:-1))%names.count; display()
        case 36,48: accept()
        default: return false
        }
        return true
    }
    @objc func pick(_ sender:NSButton) { index = sender.tag; accept() }
    func accept() {
        guard let e = editor,names.indices.contains(index) else { dismiss(); return }
        let start = e.head-query.utf16.count
        guard start >= 2, e.buffer.text(NSRange(location:start-2,length:e.head-start+2)) == "[["+query else { dismiss(); return }
        var end = e.head
        while end < min(e.head+2,e.buffer.count), e.buffer.text(NSRange(location:end,length:1)) == "]" { end += 1 }
        dismiss()
        e.write(names[index]+"]]",over:NSRange(location:start,length:end-start))
    }
}
#endif
