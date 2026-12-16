import AppKit

let fm = FileManager.default
let extensions = ["md","markdown","txt","mdown"]
let disk = DispatchQueue(label:"leaf.save",qos:.utility)

struct ChangedFile: LocalizedError {
    var errorDescription:String? { "This file changed on disk. Save your edits as a separate file to keep both versions." }
}

// Replace a file's contents and keep the rest of it: Finder tags and other
// attributes, the creation date, permissions, and a symlink that leads to it.
// A plain atomic write puts a brand-new file in its place and loses them.
func replaceFile(_ url:URL,_ data:Data) throws {
    let file = url.resolvingSymlinksInPath()
    if fm.fileExists(atPath:file.path),
       let folder = try? fm.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:file,create:true) {
        defer { try? fm.removeItem(at:folder) }
        let fresh = folder.appendingPathComponent(file.lastPathComponent)
        if (try? data.write(to:fresh)) != nil, (try? fm.replaceItemAt(file,withItemAt:fresh)) != nil { return }
    }
    // A new file, or a volume that cannot swap files.
    try data.write(to:file,options:.atomic)
}

final class Note {
    var url:URL
    var revision = 0, saved = 0
    var pending = false
    // Why the last save failed. Cleared by the next one that works.
    var failure:Error? { didSet { if failure == nil { warned = false } } }
    // The failure was already shown, so autosave keeps trying without asking again.
    var warned = false
    // Set when the file was deleted outside Leaf and the user chose to keep
    // the note. The next save creates the file again.
    var recreate = false
    private var original:Data
    private let bom:Bool
#if BLIND
    let editor:TrialEditor
    var scroll:TrialEditor { editor }
#elseif METAL_EDITOR
    let editor:Editor
    var scroll:Editor { editor }
#else
    let editor = Editor(usingTextLayoutManager:true)
    let paint = Highlighter()
    lazy var scroll = makeScroll(editor)
#endif
    init(_ url:URL, style:Style) throws {
        self.url = url
        original = try Data(contentsOf:url)
        bom = original.starts(with:[239,187,191])
        guard let source = String(data:original.dropFirst(bom ? 3:0),encoding:.utf8), !source.contains("\0") else { throw CocoaError(.fileReadInapplicableStringEncoding) }
#if BLIND
        editor = TrialEditor(source,style,url)
#elseif METAL_EDITOR
        editor = Editor(source,style)
        editor.note = url
#else
        editor.note = url
        editor.configure(source,paint:paint)
        apply(style)
        editor.setSelectedRange(NSRange(location:0,length:0))
#endif
    }
#if METAL_EDITOR
    func apply(_ s:Style) { editor.apply(s) }
#else
    func apply(_ s:Style) {
        editor.applyStyle(s,paint:paint)
    }
#endif
    var dirty:Bool { saved != revision }
    func write(_ source:String) throws {
        let data = Data((bom ? "\u{feff}":"").utf8) + Data(source.utf8)
        if recreate && !fm.fileExists(atPath:url.path) {
            try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try data.write(to:url,options:.atomic)
            original = data
            recreate = false
            return
        }
        guard try Data(contentsOf:url) == original else { throw ChangedFile() }
        try replaceFile(url,data)
        original = data
    }
    func changedOnDisk() -> Bool { (try? Data(contentsOf:url)) != original }
    func autosave(done:@escaping ()->Void) {
        guard dirty, !pending else { return }
        let source = editor.string, version = revision
        pending = true
        disk.async { [self] in
            let result = Result { try write(source) }
            DispatchQueue.main.async { [self] in
                pending = false
                if saved < version {
                    switch result {
                    case .success: saved = version; failure = nil
                    case .failure(let error): failure = error
                    }
                }
                done()
            }
        }
    }
    func flush() throws {
        guard dirty else { return }
        let source = editor.string
        try disk.sync { try write(source) }
        saved = revision
        failure = nil
    }
}

final class Entry: NSObject {
    let url:URL
    let folder:Bool
    var kids:[Entry]?
    // A row that is still being named in the sidebar. Nothing is on disk yet.
    var draft = false
    private(set) lazy var path = url.standardizedFileURL.path
    init(_ url:URL, folder:Bool = true) { self.url = url; self.folder = folder }
    // Whether this folder, or a loaded folder inside it, lists other files now.
    func changedOnDisk() -> Bool {
        guard let kids else { return false }
        let now = Entry(url).children()
        return now.count != kids.count || zip(now,kids).contains { $0.url != $1.url || $0.folder != $1.folder }
            || kids.contains { $0.folder && $0.changedOnDisk() }
    }
    func children() -> [Entry] {
        if let kids { return kids }
        let files = (try? fm.contentsOfDirectory(at:url,includingPropertiesForKeys:[.isDirectoryKey,.isSymbolicLinkKey,.isPackageKey],options:[.skipsHiddenFiles])) ?? []
        let entries = files.compactMap { file -> Entry? in
            guard let info = try? file.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey,.isPackageKey]),info.isSymbolicLink != true,info.isPackage != true else { return nil }
            let isDir = info.isDirectory == true
            guard isDir || extensions.contains(file.pathExtension.lowercased()) else { return nil }
            return Entry(file,folder:isDir)
        }.sorted { a,b in
            if a.folder != b.folder { return a.folder }
            return a.url.lastPathComponent.localizedStandardCompare(b.url.lastPathComponent) == .orderedAscending
        }
        kids = entries
        return entries
    }
}

final class FileRow: NSTableRowView {
    var color = NSColor.selectedContentBackgroundColor
    var inset:CGFloat = 4
    override func drawSelection(in dirtyRect:NSRect) {
        color.setFill()
        NSBezierPath(roundedRect:bounds.insetBy(dx:inset,dy:1),xRadius:inset == 0 ? 8:6,yRadius:inset == 0 ? 8:6).fill()
    }
}
final class Explorer: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate, NSTextFieldDelegate {
    let tree = NSOutlineView()
    let scroll = NSScrollView()
    // Replacing the folder always rebuilds the rows.
    var root:Entry { didSet { rebuild = true } }
    private var rebuild = true
    // Set after Leaf itself adds or moves files, which the folder watcher does
    // not report. The next refresh then looks at the disk.
    var stale = false
    var style = Style()
    var choose:((URL)->Void)?
    var rowColor:NSColor?
    // Show note names without the Markdown extension.
    var hideExtensions = false
    private var pending:Entry?, pendingHost:Entry?
    private struct Look:Equatable {
        let style:Style, rowColor:NSColor?, rowInset:CGFloat, textDrop:CGFloat, hideExtensions:Bool
    }
    private var shownLook:Look?
    var failed:((Error)->Void)?
    var finished:(()->Void)?
    // Add an editable row for a new folder. Return creates it, Escape or an
    // empty name cancels, and clicking elsewhere accepts the name typed so far.
    func beginNewFolder(in parent:URL) {
        guard pending == nil else { return }
        var host = root
        let path = parent.standardizedFileURL.path
        for i in 0..<tree.numberOfRows {
            if let e = tree.item(atRow:i) as? Entry, e.folder, e.url.standardizedFileURL.path == path { host = e; break }
        }
        let row = Entry(host.url.appendingPathComponent("\u{1}"),folder:true)
        row.draft = true
        let open = (0..<tree.numberOfRows).compactMap { tree.item(atRow:$0) as? Entry }.filter { tree.isItemExpanded($0) }
        host.kids = [row]+host.children()
        pending = row
        pendingHost = host
        tree.reloadData()
        for e in open { tree.expandItem(e) }
        if host !== root { tree.expandItem(host) }
        let index = tree.row(forItem:row)
        guard index >= 0, let cell = tree.view(atColumn:0,row:index,makeIfNecessary:true),
              let field = cell.subviews.flatMap({ $0.subviews }).compactMap({ $0 as? NSTextField }).first else { finishFolder(nil); return }
        tree.scrollRowToVisible(index)
        tree.window?.makeFirstResponder(field)
    }
    private func finishFolder(_ name:String?) {
        guard let row = pending, let host = pendingHost else { return }
        pending = nil
        pendingHost = nil
        host.kids?.removeAll { $0 === row }
        // The row being named is on screen, so the rows must be rebuilt.
        rebuild = true
        let clean = (name ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
        var created:URL?
        if !clean.isEmpty {
            if clean == "." || clean == ".." || clean.contains("/") || clean.contains(":") { NSSound.beep() }
            else {
                let url = host.url.appendingPathComponent(clean,isDirectory:true)
                do { try fm.createDirectory(at:url,withIntermediateDirectories:false); created = url }
                catch { failed?(error) }
            }
        }
        refresh()
        if let created {
            for i in 0..<tree.numberOfRows where (tree.item(atRow:i) as? Entry)?.url.standardizedFileURL.path == created.standardizedFileURL.path {
                tree.scrollRowToVisible(i)
            }
        }
        finished?()
    }
    func control(_ control:NSControl,textView:NSTextView,doCommandBy selector:Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) { finishFolder(nil); return true }
        if selector == #selector(NSResponder.insertNewline(_:)) { finishFolder(control.stringValue); return true }
        return false
    }
    func controlTextDidEndEditing(_ note:Notification) {
        if pending != nil { finishFolder((note.object as? NSTextField)?.stringValue) }
    }
    var rowInset:CGFloat = 4
    var textDrop:CGFloat = 0
    var current:URL?
    init(_ folder:URL) {
        root = Entry(folder)
        super.init()
        let column = NSTableColumn(identifier:NSUserInterfaceItemIdentifier("name"))
        tree.addTableColumn(column)
        tree.outlineTableColumn = column
        tree.headerView = nil
        tree.style = .plain
        tree.rowHeight = 29
        tree.indentationPerLevel = 13
        tree.intercellSpacing = NSSize(width:0,height:1)
        tree.backgroundColor = .clear
        tree.focusRingType = .none
        tree.delegate = self
        tree.dataSource = self
        tree.target = self
        tree.action = #selector(selectItem)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.documentView = tree
    }
    // Listing the folder takes longer the more files it has, so changing tabs
    // passes false: the watcher reports changes made elsewhere.
    func refresh(scan:Bool = true) {
        // A reload would discard the row that is being named.
        guard pending == nil else { stale = stale || scan; return }
        let look = Look(style:style,rowColor:rowColor,rowInset:rowInset,textDrop:textDrop,hideExtensions:hideExtensions)
        let changed = rebuild || ((scan || stale) && root.changedOnDisk())
        stale = false
        // Rebuilding every row is slow too. Skip it when nothing would look different.
        if !changed && look == shownLook { reveal(current); return }
        let expanded = (0..<tree.numberOfRows).compactMap { tree.item(atRow:$0) as? Entry }.filter { tree.isItemExpanded($0) }.map(\.url)
        if changed { root = Entry(root.url) }
        rebuild = false
        shownLook = look
        tree.reloadData()
        var i = 0
        while i < tree.numberOfRows {
            if let e = tree.item(atRow:i) as? Entry,expanded.contains(e.url) { tree.expandItem(e) }
            i += 1
        }
        reveal(current)
    }
    func reveal(_ url:URL?) {
        current = url
        tree.deselectAll(nil)
        guard let url else { return }
        var i = 0
        while i < tree.numberOfRows {
            if let e = tree.item(atRow:i) as? Entry {
                if e.path == url.path {
                    tree.selectRowIndexes([i],byExtendingSelection:false)
                    tree.scrollRowToVisible(i)
                    break
                }
                if e.folder && url.path.hasPrefix(e.path + "/") { tree.expandItem(e) }
            }
            i += 1
        }
    }
    @objc func selectItem() {
        guard let e = tree.item(atRow:tree.clickedRow) as? Entry, !e.draft else { return }
        if e.folder {
            if tree.isItemExpanded(e) { tree.collapseItem(e) } else { tree.expandItem(e) }
        } else { choose?(e.url) }
    }
    func outlineView(_ view:NSOutlineView, numberOfChildrenOfItem item:Any?) -> Int { ((item as? Entry) ?? root).children().count }
    func outlineView(_ view:NSOutlineView,child i:Int,ofItem item:Any?) -> Any { ((item as? Entry) ?? root).children()[i] }
    func outlineView(_ view:NSOutlineView,isItemExpandable item:Any) -> Bool { (item as? Entry).map { $0.folder && !$0.draft } ?? false }
    func outlineView(_ view:NSOutlineView,rowViewForItem item:Any) -> NSTableRowView? {
        let row = FileRow(); row.color = rowColor ?? style.active; row.inset = rowInset; return row
    }
    func outlineView(_ view:NSOutlineView,viewFor tableColumn:NSTableColumn?,item:Any) -> NSView? {
        let e = item as! Entry
        let v = NSView(frame:NSRect(x:0,y:0,width:170,height:29))
        let icon = NSImageView(frame:NSRect(x:1,y:6,width:16,height:16))
        icon.image = NSImage(systemSymbolName:e.folder ? "folder":"doc.text",accessibilityDescription:nil)
        icon.contentTintColor = e.folder ? style.dim:style.accent
        v.addSubview(icon)
        if e.draft {
            // A rounded box with the text inset from its edge.
            let box = NSView(frame:NSRect(x:19,y:3-textDrop,width:142,height:23))
            box.wantsLayer = true
            box.layer?.cornerRadius = 6
            box.layer?.borderWidth = 1
            box.layer?.borderColor = style.accent.withAlphaComponent(0.5).cgColor
            box.layer?.backgroundColor = style.fg.withAlphaComponent(0.06).cgColor
            box.autoresizingMask = [.width]
            let field = NSTextField(frame:NSRect(x:5,y:2,width:132,height:18))
            field.placeholderString = "Folder name"
            field.font = .systemFont(ofSize:13)
            field.textColor = style.fg
            field.isBordered = false
            field.drawsBackground = false
            field.focusRingType = .none
            field.autoresizingMask = [.width]
            field.delegate = self
            box.addSubview(field)
            v.addSubview(box)
            return v
        }
        let plain = hideExtensions && !e.folder && e.url.pathExtension.lowercased() == "md"
        let label = NSTextField(labelWithString:plain ? e.url.deletingPathExtension().lastPathComponent:e.url.lastPathComponent)
        label.font = .systemFont(ofSize:13)
        label.textColor = style.fg
        label.lineBreakMode = .byTruncatingMiddle
        label.frame = NSRect(x:23,y:5-textDrop,width:140,height:19)
        label.autoresizingMask = [.width]
        v.toolTip = e.url.path
        v.addSubview(label)
        return v
    }
}
