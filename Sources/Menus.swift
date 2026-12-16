import AppKit

extension App {
    func menus() {
        let bar = NSMenu()
        NSApp.mainMenu = bar
        func menu(_ title:String) -> NSMenu {
            let item = NSMenuItem()
            bar.addItem(item)
            let m = NSMenu(title:title)
            item.submenu = m
            return m
        }
        func add(_ m:NSMenu,_ title:String,_ action:Selector,_ key:String = "",_ flags:NSEvent.ModifierFlags = .command,_ direct:Bool = true) {
            let item = m.addItem(withTitle:title,action:action,keyEquivalent:key)
            item.keyEquivalentModifierMask = flags
            if direct { item.target = self }
        }
        let app = menu("Leaf")
        add(app,"About Leaf",#selector(NSApplication.orderFrontStandardAboutPanel(_:)),"",[],false)
        add(app,"Settings…",#selector(settings),",")
#if METAL_EDITOR && !BLIND
        add(app,"Keyboard Shortcuts…",#selector(editShortcuts),",",[.command,.option])
#endif
        app.addItem(.separator())
        add(app,"Hide Leaf",#selector(NSApplication.hide(_:)),"h",.command,false)
        add(app,"Quit Leaf",#selector(NSApplication.terminate(_:)),"q",.command,false)
        let file = menu("File")
#if METAL_EDITOR && !BLIND
        add(file,"New Note",#selector(newNote),"n")
        add(file,"New Window",#selector(newWindow),"n",[.command,.shift])
        add(file,"New Folder",#selector(newFolder),"n",[.command,.shift,.option])
#else
        add(file,"New Note…",#selector(newNote),"n")
#endif
        add(file,"Open…",#selector(openFile),"o")
        add(file,"Open Folder…",#selector(openFolder),"o",[.command,.shift])
        add(file,"Quick Open…",#selector(quickOpen),"p")
        file.addItem(.separator())
        add(file,"Save",#selector(save),"s")
        add(file,"Save As…",#selector(saveAs),"s",[.command,.shift])
        add(file,"Close Tab",#selector(closeNote),"w")
        add(file,"Close Window",#selector(closeWindow),"w",[.command,.shift])
        let edit = menu("Edit")
        for (name,sel,k) in [("Undo","undo:","z"),("Redo","redo:","Z"),("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")] {
            add(edit,name,NSSelectorFromString(sel),k.lowercased(),k == "Z" ? [.command,.shift]:.command,false)
        }
#if METAL_EDITOR && !BLIND
        edit.addItem(.separator())
        LineCommand.fill(edit)
        let find = menu("Find")
        add(find,"Find in Note…",#selector(findInNote),"f")
        add(find,"Find and Replace…",#selector(findAndReplace),"f",[.command,.option])
        add(find,"Find Next",#selector(findNextMatch),"g")
        add(find,"Find Previous",#selector(findPreviousMatch),"g",[.command,.shift])
        add(find,"Find in Folder…",#selector(findInFolder),"f",[.command,.shift,.option])
        find.addItem(.separator())
        add(find,"Select Next Occurrence",#selector(Editor.selectNextOccurrence(_:)),"d",.command,false)
        add(find,"Go to Line…",#selector(goToLine),"g",.control)
        WritingCommand.fill(menu("Markdown"))
#else
        let find = edit.addItem(withTitle:"Find…",action:#selector(NSTextView.performTextFinderAction(_:)),keyEquivalent:"f")
        find.tag = NSTextFinder.Action.showFindInterface.rawValue
#endif
        let view = menu("View")
#if METAL_EDITOR && !BLIND
        add(view,"Command Palette…",#selector(commandPalette),"p",[.command,.shift])
#endif
        add(view,"Toggle Sidebar",#selector(toggleSide),"b")
        add(view,"Toggle Preview",#selector(togglePreview),"v",[.command,.shift])
        add(view,"Split Preview",#selector(toggleSplit),"v",[.command,.option])
        add(view,"Focus Mode",#selector(toggleFocus),"f",[.command,.shift])
        view.addItem(.separator())
        add(view,"Increase Text Size",#selector(bigger),"=")
        add(view,"Decrease Text Size",#selector(smaller),"-")
#if BLIND
        add(view,"Next Test",#selector(nextTrial),"j",[.command,.shift])
        for number in 1...3 {
            add(view,"Test \(number)",#selector(selectTrialMenu(_:)),String(number))
            view.items.last?.tag = number
        }
        view.addItem(.separator())
#elseif METAL_EDITOR
        add(view,"Line Numbers",#selector(toggleLineNumbers(_:)),"l",[.command,.option])
        lineNumbersItem = view.items.last
        lineNumbersItem?.state = style.lineNumbers ? .on:.off
#if DESIGN
        add(view,"Status Pill",#selector(togglePill))
        StatusPill.menuItem = view.items.last
        StatusPill.menuItem?.state = dict.bool(forKey:"noStatusPill") ? .off:.on
#endif
        let sync = view.addItem(withTitle:"Sync Metal to Display",action:#selector(toggleMetalSync(_:)),keyEquivalent:"")
        displaySyncItem = sync
        sync.target = self
        sync.state = dict.bool(forKey:"unsyncedMetal") ? .off:.on
#endif
        add(view,"Toggle Full Screen",#selector(NSWindow.toggleFullScreen(_:)),"f",[.command,.control],false)
        let win = menu("Window")
        add(win,"Minimize",#selector(NSWindow.miniaturize(_:)),"m",.command,false)
#if METAL_EDITOR && !BLIND
        win.addItem(.separator())
        add(win,"Reopen Closed Tab",#selector(reopenTab),"t",[.command,.shift])
        for (name,tag,key) in [("Previous Tab",-1,"["),("Next Tab",1,"]")] {
            add(win,name,#selector(cycleTab(_:)),key,[.command,.shift])
            win.items.last?.tag = tag
        }
        let jump = NSMenu(title:"Go to Tab")
        win.addItem(withTitle:"Go to Tab",action:nil,keyEquivalent:"").submenu = jump
        for i in 1...9 {
            add(jump,i == 9 ? "Last Tab":"Tab \(i)",#selector(selectTabNumber(_:)),String(i))
            jump.items.last?.tag = i
        }
        menuBar = bar
        App.menuOwner = self
        shortcuts.install(bar)
#endif
        NSApp.windowsMenu = win
    }
#if METAL_EDITOR && !BLIND
    @objc func toggleLineNumbers(_ sender:NSMenuItem) {
        style.lineNumbers.toggle()
        sender.state = style.lineNumbers ? .on:.off
        applyStyle()
    }
    @objc func toggleMetalSync(_ sender:NSMenuItem) {
        let enabled = sender.state != .on
        sender.state = enabled ? .on:.off
        dict.set(!enabled,forKey:"unsyncedMetal")
        for note in notes.values { note.editor.setDisplaySync(enabled) }
        currentPage?.updateValues()
    }
#endif
    @objc func settings() {
#if METAL_EDITOR && !BLIND
        showPage(.settings)
#else
        let alert = NSAlert()
        alert.messageText = "Writing preferences"
        alert.addButton(withTitle:"Apply")
        alert.addButton(withTitle:"Cancel")
        let rows = 8
        let area = NSView(frame:NSRect(x:0,y:0,width:350,height:rows*34+2))
        var y = rows*34-30
        func row(_ title:String,_ view:NSView) {
            let label = NSTextField(labelWithString:title)
            label.frame = NSRect(x:0,y:y+3,width:120,height:20)
            area.addSubview(label)
            view.frame = NSRect(x:121,y:y,width:222,height:26)
            area.addSubview(view)
            y -= 34
        }
        func check(_ title:String,_ on:Bool) -> NSButton {
            let b = NSButton(checkboxWithTitle:title,target:nil,action:nil)
            b.state = on ? .on:.off
            row("",b)
            return b
        }
        let font = NSPopUpButton()
        font.addItems(withTitles:NSFontManager.shared.availableFontFamilies.sorted())
        font.selectItem(withTitle:style.font.familyName ?? style.family)
        row("Editor font",font)
        let weight = NSPopUpButton()
        let faces = FaceMenu(weight,current:style.font)
        font.target = faces
        font.action = #selector(FaceMenu.familyChanged(_:))
        row("Font weight",weight)
        func number(_ title:String,_ value:String) -> NSTextField {
            let f = NSTextField(string:value)
            row(title,f)
            return f
        }
        let size = number("Size in points",String(Int(style.size)))
        let line = number("Line height",String(format:"%.2f",style.lineHeight))
        line.placeholderString = "1.0 – 2.5"
        let col = number("Focus columns",String(style.columns))
        let theme = NSPopUpButton()
        theme.addItems(withTitles:Style.themes)
        theme.selectItem(at:style.theme)
        row("Theme",theme)
        let lig = check("Font ligatures",style.ligatures)
        let sync = check("Scroll preview with editor",style.sync)
        alert.accessoryView = area
        alert.window.appearance = window.appearance
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        style.family = font.titleOfSelectedItem ?? style.family
        style.face = weight.titleOfSelectedItem ?? ""
        style.size = CGFloat(size.doubleValue).clamped(12...36)
        if let h = Double(line.stringValue.replacingOccurrences(of:",",with:".").trimmingCharacters(in:.whitespaces)) {
            style.lineHeight = CGFloat(h).clamped(1...2.5)
        }
        style.columns = min(140,max(32,col.integerValue))
        style.theme = max(0,theme.indexOfSelectedItem)
        style.ligatures = lig.state == .on
        style.sync = sync.state == .on
        _ = faces
        applyStyle()
#endif
    }
    @objc func quickOpen() {
        if workspaceFree { openFile(); return }
        let picker = Picker()
#if DESIGN
        // Most recently used notes first, skipping the one already on screen.
        picker.recent = recency.reversed().filter { $0 != active?.url }
        picker.host = window
#endif
        if let file = picker.pick(book.root.url,appearance:window.appearance) { openNote(file) }
    }
}

// Fills the weight menu with the upright faces of the chosen family.
// On a family change it keeps the nearest weight to the previous choice.
final class FaceMenu: NSObject {
    let popup:NSPopUpButton
    private var weight:CGFloat = 0
    private var faces = [(name:String,weight:CGFloat)]()
    init(_ popup:NSPopUpButton,current:NSFont) {
        self.popup = popup
        weight = Style.weight(current)
        super.init()
        popup.target = self
        popup.action = #selector(faceChanged)
        load(current.familyName ?? "",select:current.fontName)
    }
    func load(_ family:String,select postscript:String? = nil) {
        faces = Style.faces(family)
        popup.removeAllItems()
        popup.addItems(withTitles:faces.map(\.name))
        popup.isEnabled = faces.count > 1
        if let postscript, let m = NSFontManager.shared.availableMembers(ofFontFamily:family)?.first(where:{ $0.first as? String == postscript }),
           let name = m[1] as? String, popup.item(withTitle:name) != nil {
            popup.selectItem(withTitle:name)
        } else if let best = faces.enumerated().min(by:{ abs($0.element.weight-weight) < abs($1.element.weight-weight) }) {
            popup.selectItem(at:best.offset)
        }
    }
    @objc func faceChanged() {
        if faces.indices.contains(popup.indexOfSelectedItem) { weight = faces[popup.indexOfSelectedItem].weight }
    }
    @objc func familyChanged(_ sender:NSPopUpButton) { load(sender.titleOfSelectedItem ?? "") }
}

final class Picker: NSObject, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    let table = NSTableView()
    let field = NSTextField()
    var files = [URL](), matches = [URL]()
    var base = ""
    var panel:NSPanel!
    var status:NSTextField?
    var recent = [URL]()
    var commands:[NSMenuItem]?
    var commandResults = [NSMenuItem]()
    var resultCount:Int { commands == nil ? matches.count:commandResults.count }
    weak var host:NSWindow?
    // Progress and result counts. The titled panel shows them in its title bar.
    func note(_ text:String) {
        panel.title = text
        status?.stringValue = text
    }
#if METAL_EDITOR && !BLIND
    var contents:FolderSearch?
#endif
    func pick(_ folder:URL,appearance:NSAppearance?) -> URL? {
        base = folder.path+"/"
#if DESIGN
        panel = CommandPanel(contentRect:NSRect(x:0,y:0,width:640,height:430),styleMask:[.borderless],backing:.buffered,defer:false)
#else
        panel = NSPanel(contentRect:NSRect(x:0,y:0,width:530,height:346),styleMask:[.titled,.closable],backing:.buffered,defer:false)
#endif
        panel.isReleasedWhenClosed = false
        panel.appearance = appearance
        panel.title = commands == nil ? "Quick Open":"Command Palette"
        panel.center()
        field.frame = NSRect(x:14,y:297,width:502,height:32)
        field.font = .systemFont(ofSize:16)
        field.placeholderString = commands == nil ? "Search notes by name…":"Search commands…"
        field.delegate = self
        let scroll = NSScrollView(frame:NSRect(x:12,y:12,width:506,height:271))
        scroll.hasVerticalScroller = true
        table.addTableColumn(NSTableColumn(identifier:NSUserInterfaceItemIdentifier("file")))
        table.tableColumns[0].width = 482
        table.headerView = nil
        table.rowHeight = 26
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(confirm)
        scroll.documentView = table
#if METAL_EDITOR && !BLIND
        if contents != nil {
            panel.title = "Find in Folder"
            field.placeholderString = "Search note contents…"
            panel.setContentSize(NSSize(width:690,height:430))
            panel.center()
            field.frame = NSRect(x:14,y:381,width:662,height:32)
            scroll.frame = NSRect(x:12,y:12,width:666,height:355)
            table.tableColumns[0].width = 646
            table.rowHeight = 45
        }
#endif
#if DESIGN
        designLayout(scroll)
        // A click outside the palette closes it.
        let outside = NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown]) { [weak self] event in
            guard let self, event.window !== self.panel else { return event }
            NSApp.abortModal()
            return nil
        }
        defer { if let outside { NSEvent.removeMonitor(outside) } }
#else
        panel.contentView?.addSubview(field)
        panel.contentView?.addSubview(scroll)
#endif
        panel.makeFirstResponder(field)
        if commands != nil { filter() }
        else {
            DispatchQueue.global(qos:.userInitiated).async { [weak self] in
                var paths = [URL]()
                if let urls = fm.enumerator(at:folder,includingPropertiesForKeys:[.isRegularFileKey],options:[.skipsHiddenFiles,.skipsPackageDescendants]) {
                    for case let file as URL in urls {
                        if self == nil { return }
                        if extensions.contains(file.pathExtension.lowercased()), (try? file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true { paths.append(file) }
                    }
                }
                let sorted = paths.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                DispatchQueue.main.async { [weak self] in self?.files = sorted; self?.filter() }
            }
        }
        let observer = NotificationCenter.default.addObserver(forName:NSWindow.willCloseNotification,object:panel,queue:.main) { _ in NSApp.abortModal() }
        let response = NSApp.runModal(for:panel)
        NotificationCenter.default.removeObserver(observer)
        panel.orderOut(nil)
        if response != .OK { commandResults.removeAll() }
        if response == .OK && matches.indices.contains(table.selectedRow) { return matches[table.selectedRow] }
        return nil
    }
    func filter() {
#if METAL_EDITOR && !BLIND
        if let contents { contents.update(self); return }
#endif
        let query = field.stringValue
#if METAL_EDITOR && !BLIND
        if let commands {
            let terms = query.split(whereSeparator:{$0.isWhitespace})
            commandResults = commands.filter { item in
                let name = (item.menu?.title ?? "")+" "+item.title
                return terms.allSatisfy { name.localizedCaseInsensitiveContains($0) }
            }
            status?.stringValue = commandResults.isEmpty ? "No matching commands":"Commands"
            table.reloadData()
            if !commandResults.isEmpty { table.selectRowIndexes([0],byExtendingSelection:false); table.scrollRowToVisible(0) }
            return
        }
#endif
        matches = query.isEmpty ? files:files.filter { $0.path.dropFirst(base.count).localizedCaseInsensitiveContains(query) }
#if DESIGN
        if query.isEmpty {
            let first = recent.filter { files.contains($0) }
            matches = first+files.filter { !first.contains($0) }
        }
        status?.stringValue = query.isEmpty ? "Notes":matches.isEmpty ? "No results":matches.count == 1 ? "1 result":"\(matches.count) results"
#endif
        table.reloadData()
        if !matches.isEmpty { table.selectRowIndexes([0],byExtendingSelection:false); table.scrollRowToVisible(0) }
    }
    func controlTextDidChange(_ obj:Notification) { filter() }
    @objc func confirm() { NSApp.stopModal(withCode:.OK) }
    func control(_ control:NSControl,textView:NSTextView,doCommandBy cmd:Selector) -> Bool {
        switch NSStringFromSelector(cmd) {
        case "cancelOperation:": NSApp.abortModal()
        case "insertNewline:": confirm()
        case "moveDown:","moveUp:":
            let i = table.selectedRow + (cmd == #selector(NSResponder.moveDown(_:)) ? 1:-1)
            if (0..<resultCount).contains(i) { table.selectRowIndexes([i],byExtendingSelection:false); table.scrollRowToVisible(i) }
        default: return false
        }
        return true
    }
    func numberOfRows(in tableView:NSTableView) -> Int { resultCount }
    func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int) -> NSView? {
#if DESIGN
        return designCell(row,width:tableView.bounds.width)
#else
#if METAL_EDITOR && !BLIND
        if commands != nil { return commandCell(row,width:tableView.bounds.width) }
        if let contents {
            let hit = contents.hits[row]
            let cell = NSView(frame:NSRect(x:0,y:0,width:640,height:45))
            let title = NSTextField(labelWithString:String(hit.file.path.dropFirst(base.count))+", line "+String(hit.line))
            title.font = .systemFont(ofSize:12,weight:.semibold)
            title.frame = NSRect(x:6,y:24,width:625,height:16)
            let sample = NSTextField(labelWithString:hit.snippet)
            sample.frame = NSRect(x:6,y:3,width:625,height:19)
            sample.lineBreakMode = .byTruncatingTail
            cell.addSubview(title); cell.addSubview(sample)
            return cell
        }
#endif
        return NSTextField(labelWithString:String(matches[row].path.dropFirst(base.count)))
#endif
    }
#if DESIGN
    func tableView(_ tableView:NSTableView,rowViewForRow row:Int) -> NSTableRowView? {
        let view = FileRow()
        view.color = Style().fg.withAlphaComponent(0.10)
        view.inset = 0
        return view
    }
#endif
}
