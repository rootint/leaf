import AppKit
import QuartzCore

// Isolated functional checks. Runs only in the feature test bundle.
extension App {
    func test() {
        let path = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("FeatureCheck.log").path
        freopen(path,"w",stdout); setbuf(stdout,nil)
        let root = book.root.url
        guard isTesting,root.lastPathComponent.hasPrefix("LeafCheck-"),var note = active,
              note.url.deletingLastPathComponent().resolvingSymlinksInPath().path == root.resolvingSymlinksInPath().path else { print("FAIL unsafe test path"); exit(2) }
        var e = note.editor
        // Questions are answered here: Delete or Discard unless a check says otherwise.
        var answer = NSApplication.ModalResponse.alertThirdButtonReturn, asked = 0
        ask = { _ in asked += 1; return answer }
        func require(_ value:Bool,_ what:String) {
            if !value { print("FAIL",what); exit(3) }
        }
        func load(_ text:String) { e.write(text,over:NSRange(location:0,length:e.buffer.count)) }
        func command(_ action:WritingCommand) {
            let item = NSMenuItem()
            item.tag = action.rawValue
            e.markdown(item)
        }
        func centered(_ view:Editor) -> Bool {
            let row = view.layoutEngine.locate(view.head).visual
            let mid = view.padY+(CGFloat(row)+0.5)*view.lineH-view.scrollY
            return abs(mid-view.bounds.midY) < 0.5
        }
        do {
            var prefs = style
            prefs.typewriter = true
            let writer = Editor("",prefs)
            writer.setFrameSize(NSSize(width:340,height:383))
            require(centered(writer),"empty typewriter")
            writer.insertText(String(repeating:"some words ",count:25),replacementRange:writer.selectedRange())
            require(writer.layoutEngine.locate(writer.head).sub > 0 && centered(writer),"wrapped typing")
            writer.insertNewline(nil)
            require(centered(writer) && writer.scrollY == writer.maxY,"newline at end")
            writer.move(to:0)
            require(centered(writer) && writer.scrollY == 0,"first row")
            writer.move(to:writer.buffer.count-30)
            let saved = TabPosition(note.url,editor:writer)
            writer.setFrameSize(NSSize(width:480,height:421))
            require(centered(writer),"reflow")
            writer.scrollTo(0)
            require(!centered(writer),"manual scrolling")
            let manual = TabPosition(note.url,editor:writer)
            writer.insertText("a",replacementRange:writer.selectedRange())
            require(centered(writer),"resume typing")
            manual.restore(writer)
            require(writer.scrollY == 0,"restore manual scrolling")
            saved.restore(writer)
            require(centered(writer),"restore centered row")
            let end = writer.buffer.count
            writer.setCarets([Caret(anchor:0,head:0),Caret(anchor:end,head:end)],main:1)
            require(centered(writer) && writer.head == end,"center primary cursor")
            let point = NSPoint(x:writer.textX,y:writer.bounds.midY)
            require(writer.characterIndexForInsertion(at:point) == end,"center row hit testing")
            prefs.typewriter = false
            writer.apply(prefs)
            require(writer.padY == writer.textContainerInset.height && writer.scrollY <= writer.maxY,"normal scrolling")
            print("PASS typewriter wrapping, document edges, resizing, scrolling and restoration")
        }
        do {
            // Capture every caret seen by scrolling and change callbacks. Checking
            // only the final position misses a frame drawn after the closing mark.
            let writer = Editor("",style)
            var scrolls = [Int](), changes = [Int]()
            writer.onScroll = { [weak writer] in scrolls.append(writer!.head) }
            writer.onChange = { [weak writer] in changes.append(writer!.head) }
            func typeKey(_ key:String) {
                scrolls.removeAll()
                changes.removeAll()
                writer.handlingKey = true
                defer { writer.handlingKey = false }
                writer.insertText(key,replacementRange:NSRange(location:NSNotFound,length:0))
            }
            typeKey("(")
            require(writer.string == "()" && scrolls == [1] && changes == [1],"caret always inside parentheses")
            typeKey("x")
            require(writer.string == "(x)" && writer.head == 2,"type inside parentheses")
            typeKey(")")
            require(writer.string == "(x)" && writer.head == 3 && changes.isEmpty,"skip existing closer")
            writer.selectAll(nil)
            typeKey("[")
            require(writer.string == "[(x)]" && writer.buffer.text(writer.selectedRange()) == "(x)" &&
                    scrolls == [4] && changes == [4],"wrap selection without intermediate caret")
            writer.setCarets([Caret(anchor:0,head:0),Caret(anchor:5,head:5)],main:0)
            typeKey("(")
            require(writer.string == "([(x)]()" && writer.sortedCarets().map(\.head) == [1,7] &&
                    scrolls == [1] && changes == [1],"single update for multiple cursors")
            print("PASS paired delimiters, caret placement and closing overtype")
        }
        load("09. number")
        e.insertNewline(nil)
        require(e.string == "09. number\n10. ","numbered continuation")
        e.insertNewline(nil)
        require(e.string == "09. number\n","empty exit")
        load("> - [x] Item")
        e.insertNewline(nil)
        require(e.string.hasSuffix("\n> - [ ] "),"quoted checkbox")
        command(.check)
        require(e.string.hasSuffix("> - [x] "),"toggle")
        load("```\n- a")
        e.insertNewline(nil)
        require(e.string.hasSuffix("- a\n"),"code fence")
        load("red\r\nblue")
        e.selectAll(nil)
        e.smartTab(back:false)
        require(e.string == "  red\r\n  blue","indent")
        e.smartTab(back:true)
        require(e.string == "red\r\nblue","outdent")
        load("fish 🐠")
        e.selectAll(nil)
        command(.bold)
        require(e.string == "**fish 🐠**","bold")
        command(.bold)
        require(e.string == "fish 🐠","unbold")
        load("")
        require(e.pairedKey("[") && e.string == "[]" && e.head == 1,"pair")
        e.erase(-1)
        require(e.string.isEmpty,"pair deletion")
        command(.table)
        require(e.buffer.text(e.selectedRange()) == "Column 1","table selection")
        e.smartTab(back:false)
        require(e.buffer.text(e.selectedRange()) == "Column 2","table next cell")
        e.smartTab(back:false)
        require(e.buffer.offsets.index(e.head) == 2,"table skip rule")
        e.smartTab(back:false)
        e.smartTab(back:false)
        require(e.buffer.lines.count == 4 && e.buffer.offsets.index(e.head) == 3,"table extend")
        e.smartTab(back:true)
        require(e.buffer.offsets.index(e.head) == 2,"table previous")
        require(e.editingMenu(at:.zero).item(withTitle:"Markdown")?.submenu?.items.count ?? 0 > 10,"editor context menu")
        print("PASS contextual editing, Unicode, CRLF, pairs, lists, task, formatting and tables")
        // Multiple cursors
        e.layoutEngine.style.ignoreCase = true
        load("Tab tab TAB")
        e.move(to:1)
        e.selectNextOccurrence(nil); e.selectNextOccurrence(nil); e.selectNextOccurrence(nil)
        require(e.extras.count == 2,"next occurrence ignores case")
        e.layoutEngine.style.ignoreCase = false
        load("Tab tab TAB Tab")
        e.move(to:1)
        e.selectNextOccurrence(nil); e.selectNextOccurrence(nil); e.selectNextOccurrence(nil)
        require(e.extras.count == 1 && e.selectedRange().location == 12,"next occurrence matches case")
        load("foo bar foo baz foo")
        e.undoStack.removeAllActions()
        e.move(to:1)
        e.selectNextOccurrence(nil)
        require(e.selectedRange() == NSRange(location:0,length:3) && e.extras.isEmpty,"select word")
        e.selectNextOccurrence(nil)
        e.selectNextOccurrence(nil)
        require(e.extras.count == 2 && e.selectedRange() == NSRange(location:16,length:3),"next occurrences")
        e.selectNextOccurrence(nil)
        require(e.extras.count == 2,"no fourth occurrence")
        e.insertText("x🐠",replacementRange:NSRange(location:NSNotFound,length:0))
        require(e.string == "x🐠 bar x🐠 baz x🐠" && e.extras.count == 2 && e.head == e.buffer.count,"type at all cursors")
        _ = e.handle("deleteBackward:")
        require(e.string == "x bar x baz x","delete at all cursors \(e.string)")
        _ = e.handle("moveLeft:")
        e.insertText("-",replacementRange:NSRange(location:NSNotFound,length:0))
        require(e.string == "-x bar -x baz -x","move all cursors")
        command(.bold)
        require(e.extras.count == 2,"format keeps cursors")
        e.undo(nil)
        e.undo(nil); e.undo(nil); e.undo(nil)
        require(e.string == "foo bar foo baz foo","undo multi edits \(e.string)")
        e.move(to:0)
        e.toggleCaret(at:4); e.toggleCaret(at:8)
        require(e.extras.count == 2,"option click adds")
        e.toggleCaret(at:4)
        require(e.extras.count == 1,"option click removes")
        e.insertNewline(nil)
        require(e.string == "\nfoo bar \nfoo baz foo" && e.extras.count == 1,"newline at cursors \(e.string.debugDescription)")
        require(e.collapseCarets() && e.extras.isEmpty,"escape collapses")
        // Smart undo
        load("")
        e.undoStack.removeAllActions()
        e.handlingKey = true
        // The undo manager closes a group at the end of each event, as it does for real keys.
        // Real keys arrive one per event, and the undo manager closes its group
        // after each event. The test runs in one event, so it groups by hand. A
        // key that extends a run registers nothing and leaves an empty group,
        // which real input never creates, so undo skips those.
        while e.undoStack.groupingLevel > 0 { e.undoStack.endUndoGrouping() }
        e.undoStack.removeAllActions()
        e.undoStack.groupsByEvent = false
        func step(_ body:()->Void) { e.undoStack.beginUndoGrouping(); body(); e.undoStack.endUndoGrouping() }
        func back() { let old = e.string; while e.undoStack.canUndo && e.string == old { e.undo(nil) } }
        func forward() { let old = e.string; while e.undoStack.canRedo && e.string == old { e.redo(nil) } }
        for c in "hello world" { step { e.insertText(String(c),replacementRange:NSRange(location:NSNotFound,length:0)) } }
        for _ in 0..<3 { step { _ = e.handle("deleteBackward:") } }
        e.handlingKey = false
        require(e.string == "hello wo","typed")
        back(); require(e.string == "hello world","undo deletion run \(e.string)")
        back(); require(e.string == "hello ","undo word \(e.string)")
        back(); require(e.string == "","undo first word")
        forward(); forward(); require(e.string == "hello world","redo words \(e.string)")
        forward(); require(e.string == "hello wo" && !e.undoStack.canRedo,"redo runs \(e.string)")
        e.undoStack.removeAllActions()
        e.undoStack.groupsByEvent = true
        // Lines
        load("a\nbb\nc")
        e.move(to:0)
        e.run(.down); require(e.string == "bb\na\nc" && e.head == 3,"line down \(e.string.debugDescription)")
        e.run(.down); require(e.string == "bb\nc\na" && e.head == 5,"line to end")
        e.run(.up); e.run(.up); require(e.string == "a\nbb\nc" && e.head == 0,"line up")
        e.setSelectedRange(NSRange(location:0,length:4))
        e.run(.down); require(e.string == "c\na\nbb" && e.selectedRange() == NSRange(location:2,length:4),"move two lines \(e.string.debugDescription)")
        e.move(to:3)
        e.run(.duplicate); require(e.string == "c\na\na\nbb" && e.head == 5,"duplicate line")
        e.run(.select); require(e.selectedRange() == NSRange(location:4,length:2),"select line")
        e.run(.select); require(e.selectedRange() == NSRange(location:4,length:4),"extend line selection")
        e.move(to:4)
        e.run(.delete); require(e.string == "c\na\nbb" && e.head == 4,"delete line")
        e.run(.delete); require(e.string == "c\na" && e.head == 2,"delete last line \(e.string.debugDescription)")
        load("one\r\ntwo")
        e.move(to:6)
        e.run(.up); require(e.string == "two\r\none","CRLF line move")
        load("l1\nl2\nl3 words")
        require(e.goToLine("3:4") && e.head == 9,"go to line and column")
        require(e.goToLine("99") && e.head == 6 && !e.goToLine("x") && !e.goToLine("0"),"go to line bounds")
        print("PASS multiple cursors, typing undo groups, line commands and go to line")
        // Crash recovery
        recoveryFolder = root.appendingPathComponent("Recovery",isDirectory:true)
        require(flush(),"save before recovery")
        load("unsaved words")
        writeRecovery(wait:true)
        var found = pendingRecoveries()
        require(found.count == 1 && found[0].note == note.url && found[0].text == "unsaved words","recovery snapshot")
        note.saved = note.revision      // as if the process died and the file kept its old text
        openNote(note.url,reload:true)
        require(active?.editor.string == "l1\nl2\nl3 words","file kept old text")
        require(recover(found[0].note,found[0].text) && active?.editor.string == "unsaved words","recover")
        require(flush(),"save recovered")
        disk.sync {}
        found = pendingRecoveries()
        require(found.isEmpty,"snapshot removed after save")
        print("PASS crash recovery snapshot, restore and cleanup")
        // File operations and external changes
        guard let live = active else { exit(4) }
        let ed = live.editor
        let renamed = root.appendingPathComponent("Renamed.md")
        watches[live.url] = FileWatch(live.url) {}
        let before = live.url
        try! fm.moveItem(at:before,to:renamed)
        fileEvent(before)
        require(active === live && live.url == renamed.standardizedFileURL && tabs == [live.url],"follow external rename \(live.url.path)")
        ed.write("after rename",over:NSRange(location:0,length:ed.buffer.count))
        require(flush() && (try? String(contentsOf:live.url,encoding:.utf8)) == "after rename","save after rename")
        try! "changed outside".write(to:live.url,atomically:true,encoding:.utf8)
        watches[live.url] = FileWatch(live.url) {}
        fileEvent(live.url)
        require(active?.editor.string == "changed outside","reload external change")
        let sub = root.appendingPathComponent("Sub",isDirectory:true)
        try! fm.createDirectory(at:sub,withIntermediateDirectories:false)
        let inside = sub.appendingPathComponent("Inner.md")
        try! "inner".write(to:inside,atomically:true,encoding:.utf8)
        openNote(inside)
        let movedFolder = root.appendingPathComponent("Sub2",isDirectory:true)
        try! fm.moveItem(at:sub,to:movedFolder)
        retarget(sub,movedFolder)
        require(active?.url.lastPathComponent == "Inner.md" && active?.url.path.contains("/Sub2/") == true && tabs.count == 2,"folder move retargets tabs")
        duplicateItem(active!.url)
        require(active?.url.lastPathComponent == "Inner copy.md" && active?.editor.string == "inner","duplicate")
        let gone = active!.url
        closeTab(gone); try! fm.removeItem(at:gone)
        closeTab(tabs.last!)
        try! fm.removeItem(at:movedFolder)
        require(tabs.count == 1,"closed extra tabs")
        try! fm.moveItem(at:live.url,to:before)
        retarget(renamed,before)
        note = active!      // reloading after the outside change made a new note object
        e = note.editor
        require(note.url == before && tabs == [before] && e.string == "changed outside","rename back")
        print("PASS external rename and change, folder move, duplicate")
        // Untitled notes
        draftsFolder = fm.temporaryDirectory.appendingPathComponent("LeafCheck-Drafts-"+UUID().uuidString,isDirectory:true)
        let draft = newDraft()!
        require(isDraft(draft) && active?.url == draft && tabs.count == 2 && draft.lastPathComponent == "Untitled.md","new note opens an untitled tab")
        active!.editor.write("## My plan: v2\nbody",over:NSRange(location:0,length:0))
        require(suggestedName(active!.editor.string) == "My plan- v2","name from first line")
        let kept = root.appendingPathComponent("Plan.md")
        require(moveDraft(draft,to:kept) == kept.standardizedFileURL && active?.url == kept.standardizedFileURL && !tabs.contains(draft),"save untitled note")
        require((try? String(contentsOf:kept,encoding:.utf8)) == "## My plan: v2\nbody" && !fm.fileExists(atPath:draft.path),"untitled content moved")
        closeTab(kept.standardizedFileURL); try! fm.removeItem(at:kept)
        let second = newDraft()!
        active!.editor.write("discard me",over:NSRange(location:0,length:0))
        closeTab(second)
        disk.sync {}
        require(!tabs.contains(second) && !fm.fileExists(atPath:second.path) && !closedTabs.contains { $0.url == second },"closing an untitled note deletes it")
        try? fm.removeItem(at:draftsFolder)
        openNote(before)
        note = active!
        e = note.editor
        require(tabs == [before],"back to one tab")
        // Saving keeps the rest of the file
        func attribute(_ url:URL) -> String? {
            var bytes = [UInt8](repeating:0,count:64)
            let n = getxattr(url.path,"user.leafcheck",&bytes,64,0,0)
            return n < 0 ? nil:String(decoding:bytes.prefix(n),as:UTF8.self)
        }
        let tagged = root.appendingPathComponent("Tagged.md").standardizedFileURL, link = root.appendingPathComponent("Link.md").standardizedFileURL
        try! "tagged".write(to:tagged,atomically:true,encoding:.utf8)
        let born = Date(timeIntervalSince1970:1_000_000_000)
        try! fm.setAttributes([.creationDate:born,.posixPermissions:0o600],ofItemAtPath:tagged.path)
        require(setxattr(tagged.path,"user.leafcheck","kept",4,0,0) == 0,"set attribute")
        try! fm.createSymbolicLink(at:link,withDestinationURL:tagged)
        openNote(link)
        active!.editor.write("through a link ",over:NSRange(location:0,length:0))
        require(flush() && (try? String(contentsOf:tagged,encoding:.utf8)) == "through a link tagged","save through a symlink")
        require((try? fm.destinationOfSymbolicLink(atPath:link.path)) != nil,"a symlink stays a symlink")
        let kind = try! fm.attributesOfItem(atPath:tagged.path)
        require(attribute(tagged) == "kept" && kind[.creationDate] as? Date == born && (kind[.posixPermissions] as? NSNumber)?.intValue == 0o600,"saving keeps attributes, creation date and permissions")
        closeTab(link); try! fm.removeItem(at:link); try! fm.removeItem(at:tagged)
        print("PASS saving keeps attributes, creation date, permissions and symlinks")
        // Move to Trash on an untitled note
        let bin = root.appendingPathComponent("Bin.md"), realDiscard = discard
        discard = { try fm.moveItem(at:$0,to:bin) }
        let doomed = newDraft()!
        active!.editor.write("doomed",over:NSRange(location:0,length:0))
        answer = .alertSecondButtonReturn; asked = 0
        trashItem(doomed)
        disk.sync {}
        require(asked == 1 && tabs.contains(doomed) && fm.fileExists(atPath:doomed.path) && !fm.fileExists(atPath:bin.path),"Cancel keeps an untitled note")
        answer = .alertThirdButtonReturn; asked = 0
        trashItem(doomed)
        disk.sync {}
        require(asked == 1 && !tabs.contains(doomed) && (try? String(contentsOf:bin,encoding:.utf8)) == "doomed","Delete puts it in the Trash without an error")
        try! fm.removeItem(at:bin)
        discard = { _ in throw CocoaError(.fileWriteNoPermission) }
        openNote(before); asked = 0
        trashItem(before)
        require(asked == 1 && tabs == [before] && active?.url == before,"a failed move to the Trash keeps the tab")
        discard = realDiscard
        // A draft saved over an open note leaves one tab
        let taken = root.appendingPathComponent("Taken.md").standardizedFileURL
        for showing in [false,true] {
            try! "old".write(to:taken,atomically:true,encoding:.utf8)
            openNote(taken); togglePin(taken)
            let over = newDraft()!
            active!.editor.write("new",over:NSRange(location:0,length:0))
            if showing { openNote(taken) }
            require(moveDraft(over,to:taken) == taken && tabs.filter { $0 == taken }.count == 1 && tabs.count == 2,"one tab for a replaced file")
            require(active?.url == taken && active?.editor.string == "new" && notes[taken] === active && pinned == [taken],"the tab shows the new text")
            require((try? String(contentsOf:taken,encoding:.utf8)) == "new" && !fm.fileExists(atPath:over.path),"the file holds the new text")
            closeTab(taken); try! fm.removeItem(at:taken)
        }
        let kept2 = newDraft()!
        active!.editor.write("still here",over:NSRange(location:0,length:0))
        asked = 0
        require(moveDraft(kept2,to:root.appendingPathComponent("No folder/x.md")) == nil && asked == 1 && tabs.contains(kept2) && fm.fileExists(atPath:kept2.path),"a failed save keeps the draft")
        closeTab(kept2)
        // Moving a note takes its pasted images along
        let image = "assets/image-"+UUID().uuidString.lowercased()+".png"
        let shelf = root.appendingPathComponent("Shelf",isDirectory:true), pictured = root.appendingPathComponent("Pictured.md").standardizedFileURL
        for folder in ["assets","Shelf"] { try! fm.createDirectory(at:root.appendingPathComponent(folder),withIntermediateDirectories:true) }
        try! Data([1,2,3]).write(to:root.appendingPathComponent(image))
        try! "![Image](\(image))".write(to:pictured,atomically:true,encoding:.utf8)
        openNote(pictured)
        relocate(pictured,into:shelf)
        let shelved = shelf.appendingPathComponent("Pictured.md").standardizedFileURL
        require(active?.url == shelved && fm.contents(atPath:shelf.appendingPathComponent(image).path) == Data([1,2,3]),"moved note keeps its images")
        closeTab(shelved)
        for name in ["assets","Shelf"] { try! fm.removeItem(at:root.appendingPathComponent(name)) }
        // The sidebar looks at the disk only when asked or after Leaf's own changes
        book.refresh()
        func listed(_ name:String) -> Bool { (0..<book.tree.numberOfRows).contains { (book.tree.item(atRow:$0) as? Entry)?.url.lastPathComponent == name } }
        let late = root.appendingPathComponent("Late.md")
        try! "late".write(to:late,atomically:true,encoding:.utf8)
        refresh()
        require(!listed("Late.md"),"a plain refresh does not list the folder")
        book.stale = true
        refresh()
        require(listed("Late.md"),"a refresh after a change lists it")
        try! fm.removeItem(at:late)
        book.refresh()
        require(!listed("Late.md"),"a removed file leaves the sidebar")
        try? fm.removeItem(at:draftsFolder)
        openNote(before)
        note = active!
        e = note.editor
        require(tabs == [before] && pinned.isEmpty,"one tab again")
        print("PASS trash and replace untitled notes, move with images, sidebar listing")
        // Unsaved mark and autosave preference
        e.write("z",over:NSRange(location:0,length:0))
        require(unsaved(before) && dirtyShown.contains(before) && saveDelay?.isValid == true,"an edit marks the tab unsaved and schedules a save")
        require(flush() && !unsaved(before) && !dirtyShown.contains(before),"saving clears the unsaved mark")
        dict.set(true,forKey:"noAutosave")
        e.write("",over:NSRange(location:0,length:1))
        require(unsaved(before) && dirtyShown.contains(before) && saveDelay?.isValid != true,"autosave off leaves the edit unsaved")
        dict.removeObject(forKey:"noAutosave")
        require(flush() && dirtyShown.isEmpty,"manual save with autosave off")
        print("PASS untitled notes: create, name, save and discard")
        print("PASS unsaved mark and autosave preference")
        load(String(repeating:"Sample line\n",count:250))
        e.setSelectedRange(NSRange(location:1300,length:4))
        e.scrollTo(750)
        let y = e.scrollY
        for i in 1...8 {
            let url = root.appendingPathComponent("Tab \(i).md")
            try! "Row one\nfind-\(i) here".write(to:url,atomically:true,encoding:.utf8)
            openNote(url)
        }
        require(notes[note.url] == nil,"lazy tab unloading")
        openNote(note.url)
        require(active?.editor.selectedRange() == NSRange(location:1300,length:4) && abs(active!.editor.scrollY-y) < 1,"tab position")
        mode = .split; ratio = 0.41; focus = true
        let encoded = sessionData()!
        let restored = App()
        let current = restored.loadSession(encoded)
        require(restored.tabs == tabs && restored.notes.isEmpty && current == note.url && restored.mode == .split && restored.focus && restored.ratio == 0.41,"workspace")
        require(restored.positions[note.url]?.head == 1304,"workspace cursor")
        refresh()
        let beforePagesY = active!.editor.scrollY
        let beforeTabs = tabs
        settings()
        settings()
        require(currentPage?.tab == .settings && pages.count == 1 && !focusVisible,"single settings tab from focus")
        editShortcuts()
        require(pages.count == 2 && currentPage?.tab == .shortcuts && tabCount == tabs.count+2,"both utility tabs")
        let withPages = App()
        _ = withPages.loadSession(sessionData()!)
        require(withPages.restoredPages == [.settings,.shortcuts] && withPages.restoredPage == .shortcuts,"restore preferences")
        withPages.active = active
        withPages.recordTabVisit()
        require(Array(withPages.tabHistory.prefix(2)) == [.page(.shortcuts),.page(.settings)],"background note preserves previous utility tab")
        switchTab(-1)
        require(currentPage?.tab == .settings,"cycle utility tabs")
        closeNote()
        require(currentPage?.tab == .shortcuts && pages.count == 1,"close settings")
        closeNote()
        require(pages.isEmpty && !showingPage && tabs == beforeTabs && focusVisible && mode == .split,"return to note")
        require(active?.editor.head == 1304 && abs(active!.editor.scrollY-beforePagesY) < 1,"preserve editor position")
        print("PASS Settings and Keyboard Shortcuts tabs, deduplication, navigation, close and session state")
        func toggleSetting(_ label:String,_ enabled:Bool,from previous:Bool) {
            func findSwitch(_ view:NSView) -> Toggle? {
                if let control = view as? Toggle, control.accessibilityLabel() == label { return control }
                for child in view.subviews {
                    if let control = findSwitch(child) { return control }
                }
                return nil
            }
            settings()
            guard let control = findSwitch(currentPage!) else { print("FAIL missing switch",label); exit(3) }
            require(control.state == (previous ? .on:.off),label+" switch matches preference")
            control.state = enabled ? .on:.off
            require(control.sendAction(control.action,to:control.target),label+" switch action")
            closeNote()
        }
        toggleSetting("Typewriter mode",true,from:style.typewriter)
        require(Style().typewriter && centered(active!.editor),"enable typewriter from Settings in focus mode")
        toggleFocus()
        require(centered(active!.editor),"keep centered in split view")
        toggleSetting("Typewriter mode",false,from:style.typewriter)
        require(!Style().typewriter && active!.editor.head == 1304,"disable typewriter in Settings")
        print("PASS typewriter preference, focus and split view")
        mode = .write; focus = false
        closeTab(note.url)
        reopenTab()
        require(active?.url == note.url && active?.editor.head == 1304,"reopen")
        print("PASS nine tabs, eviction, reopen, workspace order, mode, scroll and selection")
        let last = tabs.last!, firstTab = tabs[0]
        togglePin(last)
        require(tabs[0] == last && pinned == [last],"pin moves first")
        dropTab(tabs.count-1,at:-50)
        require(tabs[0] == last && tabs[2] == firstTab,"unpinned tab stays after pins")
        let pinnedState = App()
        _ = pinnedState.loadSession(sessionData()!)
        require(pinnedState.pinned == [last] && pinnedState.tabs == tabs,"restore pins")
        togglePin(last)
        require(pinned.isEmpty && tabs[0] == last,"unpin")
        dropTab(0,at:100000)
        require(tabs.last == last,"drag to end")
        print("PASS pin, unpin, reorder and restore tabs")
#if DESIGN
        let tabOrder = tabs, originalFrame = active!.editor.frame
        let treeY = book.scroll.frame.minY
        toggleSetting("Horizontal tabs",true,from:design.horizontalTabs)
        require(DesignParts().horizontalTabs && tabsScroll.superview === top && design.title.isHidden,"persist horizontal tabs")
        require(design.section.isHidden && book.scroll.frame.minY < treeY && design.searchBox.superview === top,"files only sidebar")
        require(active!.editor.frame == originalFrame && tabs == tabOrder,"layout preserves editor and tab order")
        let horizontal = tabsView.subviews.compactMap { $0 as? HoverRow }
        require(horizontal.count == tabs.count && horizontal[1].frame.minX > horizontal[0].frame.maxX && horizontal[1].frame.minY == horizontal[0].frame.minY,"tabs in one row")
        require(!design.overflow.isHidden && tabsScroll.frame.maxX < design.overflow.frame.minX,"tab overflow")
        let slide = TabSlide(self,index:0)
        slide.move(to:horizontal[2].frame.maxX)
        let shift = -(horizontal[0].frame.width+3)
        require(horizontal[1].layer?.transform.m41 == shift && horizontal[2].layer?.transform.m41 == shift &&
                horizontal[3].layer?.transform.m41 == 0 && tabs == tabOrder,"drag opens a horizontal slot")
        slide.move(to:0)
        require(horizontal[1].layer?.transform.m41 == 0,"reverse drag")
        slide.finish()
        dropTab(0,at:horizontal[2].frame.maxX)
        require(tabs[2] == tabOrder[0],"horizontal drop by midpoint")
        dropTab(2,at:0)
        togglePin(tabs[0])
        dropTab(1,at:0)
        require(tabs == tabOrder,"horizontal pin boundary")
        togglePin(tabs[0])
        settings()
        require(design.selectedTab.maxX <= tabsScroll.contentView.bounds.maxX+1 && design.selectedTab.minX > 0,"reveal offscreen Settings tab")
        closeNote()
        hiddenSide = true
        refresh()
        require(sidebar.isHidden && !tabsScroll.isHiddenOrHasHiddenAncestor,"header independent of sidebar")
        if let e = active?.editor {
            e.layoutSubtreeIfNeeded()
            let drawn = e.frames
            toggleFocus()
            require(e.joiningCommit,"focus layout waits for its picture")
            e.layoutSubtreeIfNeeded()
            require(e.frames == drawn+1 && (e.layer as! CAMetalLayer).presentsWithTransaction && !e.joiningCommit,"focus draws with its new frame")
        } else { toggleFocus() }
        design.motion.clock.finish()
        require(tabsScroll.isHiddenOrHasHiddenAncestor,"focus hides header")
        hiddenSide = false
        toggleFocus()
        toggleSetting("Horizontal tabs",false,from:design.horizontalTabs)
        require(!DesignParts().horizontalTabs && tabsScroll.superview === sidebar && !design.section.isHidden && !design.title.isHidden && book.scroll.frame.minY == treeY,"restore vertical layout")
        let verticalSlide = TabSlide(self,index:2)
        verticalSlide.move(to:0)
        require(design.tabRows[0].layer?.transform.m42 == 32 && design.tabRows[2].layer?.transform.m42 == 0,"vertical slot")
        verticalSlide.finish()
        togglePin(tabs[0])
        let pinnedSlide = TabSlide(self,index:1)
        pinnedSlide.move(to:0)
        require(design.tabRows[0].layer?.transform.m42 == 0,"pinned tab stays put")
        pinnedSlide.finish()
        togglePin(tabs[0])
        print("PASS horizontal tabs, files sidebar, overflow, pin, drag, focus and vertical layout")
        do {
            let pill = design.pill, e = active!.editor, text = e.string, spot = e.selectedRange()
            let was = (dict.object(forKey:"statusPill"),dict.object(forKey:"noStatusPill"))
            func write(_ s:String) { e.write(s,over:NSRange(location:0,length:e.buffer.count)) }
            require(App.measure("One two,\nthree 🐠🇳🇱") == (3,17),"word and character count \(App.measure("One two,\nthree 🐠🇳🇱"))")
            for item in PillItem.allCases { setPill(item,[.position,.selection,.lines].contains(item)) }
            setPill(on:true)
            write("first\nsecond 🐠 line\nthird")
            e.goToLine("2:4")
            updatePill()
            require(pill.texts == ["Ln 2, Col 4","3 lines"] && !pill.isHidden,"pill position \(pill.texts)")
            e.setSelectedRange((e.string as NSString).range(of:"second 🐠"))
            updatePill()
            require(pill.texts.contains("8 selected"),"pill selection \(pill.texts)")
            e.setCarets([Caret(anchor:0,head:2),Caret(anchor:6,head:9)],main:1)
            updatePill()
            require(pill.texts == ["2 cursors","5 selected","3 lines"],"pill cursors \(pill.texts)")
            let card = design.card.frame
            require(card.contains(pill.frame) && card.maxX-pill.frame.maxX == 16 && card.maxY-pill.frame.maxY == 10,"pill in the bottom right corner")
            require(canvas.hitTest(canvas.convert(NSPoint(x:pill.frame.midX,y:pill.frame.midY),to:canvas.superview)) === pill,"pill takes clicks")
            // The last line must scroll clear of the pill.
            write(String(repeating:"line\n",count:200)+"end")
            e.move(to:e.buffer.count)
            let last = e.padY+CGFloat(e.layoutEngine.locate(e.head).visual+1)*e.lineH-e.scrollY
            require(last <= e.bounds.height-(card.maxY-pill.frame.minY),"last line clears the pill")
            toggleFocus()
            design.motion.clock.finish()
            require(pill.isHidden && e.covered == 0,"focus hides the pill")
            toggleFocus()
            design.motion.clock.finish()
            require(!pill.isHidden && pill.alphaValue == 1,"pill returns after focus")
            setMode(.read)
            require(pill.texts == ["201 lines"],"reading view hides the caret position")
            setMode(.write)
            toggleSetting("Selected characters",false,from:true)
            require(design.pill.items == [.position,.lines] && dict.stringArray(forKey:"statusPill") == ["position","lines"],"pill settings")
            toggleSetting("Selected characters",true,from:false)
            toggleSetting("Show status pill",false,from:true)
            require(pill.isHidden && e.covered == 0 && StatusPill.menuItem?.state == .off,"pill off")
            require(pillMenu().items.filter { $0.state == .on }.count == 3,"pill menu marks")
            togglePill()
            for (key,value) in [("statusPill",was.0),("noStatusPill",was.1)] {
                if let value { dict.set(value,forKey:key) } else { dict.removeObject(forKey:key) }
            }
            refresh()
            write(text)
            e.setSelectedRange(spot)
            print("PASS status pill contents, placement, focus, reading view and settings")
        }
#endif
        let order = tabs, original = active!.url
        let recentLabel = "Control-Tab in recent order"
        toggleSetting(recentLabel,true,from:recentControlTab)
        require(recentControlTab && App().recentControlTab,"save Ctrl-Tab setting")
        selectTab(1); selectTab(6); selectTab(3)
        controlTab(backwards:false)
        require(active?.url == order[6],"Control-Tab returns to the previous tab")
        finishTabCycle()
        controlTab(backwards:false)
        require(active?.url == order[3],"second Control-Tab returns to the starting tab")
        controlTab(backwards:false)
        require(active?.url == order[1],"held Control reaches third most recent")
        controlTab(backwards:true)
        require(active?.url == order[3],"Control-Shift-Tab reverses direction")
        controlTab(backwards:false)
        finishTabCycle()
        controlTab(backwards:false)
        require(active?.url == order[6],"skip intermediate tabs on release")
        finishTabCycle()
        switchTab(1)
        require(active?.url == order[7] && tabs == order,"bracket shortcut uses visible order")
        settings()
        controlTab(backwards:false)
        finishTabCycle()
        require(!showingPage && active?.url == order[7],"back from settings")
        controlTab(backwards:false)
        finishTabCycle()
        require(currentPage?.tab == .settings,"return to settings")
        closeNote()
        let recentSession = App()
        _ = recentSession.loadSession(sessionData()!)
        require(recentSession.tabHistory == tabHistory && !tabHistory.contains(.page(.settings)),"session restores tab history without closed pages")
        let first = active!.url
        for _ in 1...order.count { controlTab(backwards:false) }
        require(active?.url == first && tabHistory.count == order.count,"cycle through every tab beyond cache size")
        finishTabCycle()
        toggleSetting(recentLabel,false,from:recentControlTab)
        controlTab(backwards:false)
        require(active?.url == order[8] && !cyclingTabs,"normal circular Control-Tab")
        openNote(original)
        print("PASS recent Control-Tab, reverse, session, utility tabs and visible order")
        let editor = active!.editor
        editor.write("One one once ONE 🐠",over:NSRange(location:0,length:editor.buffer.count))
        editor.move(to:0)
        require(NoteQuery(text:"one",whole:true).ranges(in:editor.string).count == 3,"whole words")
        require(NoteQuery(text:"one",exactCase:true).ranges(in:editor.string).count == 1,"match case")
        findBar.query.stringValue = "one"
        findBar.show(replace:true)
        let picker = Picker()
        picker.panel = NSPanel()
        picker.files = tabs
        picker.contents = FolderSearch(active)
        picker.field.stringValue = "one"
        picker.filter()
        DispatchQueue.main.asyncAfter(deadline:.now()+0.55) { [self] in
            require(picker.contents!.hits.count == 11,"folder matches \(picker.contents!.hits.count)")
            require(editor.matches.count == 3 && editor.head == 3,"inline matches")
            findBar.next()
            require(editor.head == 7,"next")
            findBar.previous()
            require(editor.head == 3,"previous")
            editor.undoStack.removeAllActions()
            findBar.replacement.stringValue = "$1"
            findBar.replaceAll()
            require(editor.string == "$1 $1 once $1 🐠","replace all")
            editor.undo(nil)
            require(editor.string == "One one once ONE 🐠","undo")
            findBar.dismiss()
            require(editor.matches.isEmpty && flush(),"clear")
            print("PASS folder search including draft, inline navigation, literal replacement and undo")
            let parser = Renderer()
            let sample = "See [[Another note]] and $x^2$.\n\n$$\n\\frac{a}{b}\n$$\n\n"
            let table = "| Item | Price |\n| --- | --- |\n| Pear | 20 |\n"
            let composed = parser.render(sample+table,file:root,style:style,width:420)
            let storage = NSTextStorage(attributedString:composed.content)
            let target = (storage.string as NSString).range(of:"Another note")
            require(target.location != NSNotFound && storage.attribute(.link,at:target.location,effectiveRange:nil) as? String == "leafwiki:Another note","wiki preview link")
            let hasTeX = fm.isExecutableFile(atPath:"/Library/TeX/texbin/pdflatex")
            if hasTeX {
                require(storage.string.filter { $0 == "\u{fffc}" }.count == 2,"inline and display math "+storage.string)
                let revised = parser.render(sample.replacingOccurrences(of:"x^2",with:"x^3")+table,file:root,style:style,width:420,previous:composed.blocks)
                require(revised.content.containsAttachments(in:NSRange(location:0,length:revised.content.length)),"changed formula updates incrementally")
            }
            require(!FormulaImage.allowed(#"\input{file}"#) && !FormulaImage.allowed(#"\write18{bad}"#),"TeX command restrictions")
            let literal = parser.render("Inline `$x$`\n\n~~~\n[[Another note]] $x$\n~~~",file:root,style:style,width:420)
            require(literal.content.string.contains("[[Another note]] $x$") && literal.content.string.contains("Inline $x$"),"code kept literal")
            print("PASS preview equations, wiki links, code and safe command filtering")
            let shifted = "Extra paragraph\n\n"+sample+table
            let change = parser.render(shifted,file:root,style:style,width:420,previous:composed.blocks)
            change.apply(to:storage)
            require(change.blocks.last?.tableLine == 8,"table line after incremental edit \(String(describing:change.blocks.last?.tableLine))")
            editor.write(shifted,over:NSRange(location:0,length:editor.buffer.count))
            // The test loads the entire note and edits the cell in one event.
            // Separate those undo groups as they would be for real input.
            while editor.undoStack.groupingLevel > 0 { editor.undoStack.endUndoGrouping() }
            editor.undoStack.removeAllActions()
            setMode(.split)
#if DESIGN
            // beginCell hit-tests only the visible area. Reveal the pane first.
            design.motion.clock.finish()
#endif
            let view = reader as! MarkdownReader
            view.textStorage!.setAttributedString(storage)
            previewBlocks = change.blocks
            previewHasTables = true
            view.revision = active!.revision
            let lm = view.layoutManager!, box = view.textContainer!
            lm.ensureLayout(for:box)
            let price = (storage.string as NSString).range(of:"20")
            let rect = lm.boundingRect(forGlyphRange:lm.glyphRange(forCharacterRange:price,actualCharacterRange:nil),in:box)
            let point = NSPoint(x:rect.midX+view.textContainerOrigin.x,y:rect.midY+view.textContainerOrigin.y)
            require(view.beginCell(at:point),"begin editing preview cell")
            let field = view.subviews.compactMap { $0 as? NSTextField }.first!
            require(field.stringValue == "20","correct source cell")
            field.currentEditor()?.string = "7|8"
            view.finishCell()
            require(editor.string.hasSuffix("| Pear | 7\\|8 |\n"),"table cell edit escapes pipes")
            view.undo(nil)
            require(editor.string == shifted,"preview table edit undo")
            setMode(.write)
            print("PASS double-click cell mapping, escaped pipes and undo")
            let commands = availableCommands()
            require(commands.contains { $0.action == #selector(newWindow) } && commands.contains { $0.action == #selector(toggleSplit) },"palette actions")
            let names = WikiNote.list(root,open:[])
            require(names.contains { $0.name == "Tab 2" },"wiki folder lookup")
            editor.write("[[]]",over:NSRange(location:0,length:editor.buffer.count))
            editor.move(to:2)
            editor.updateWiki()
            editor.wiki?.notes = names
            editor.wiki?.display()
            let chosen = editor.wiki?.names.first ?? ""
            editor.wiki?.accept()
            require(!chosen.isEmpty && editor.string == "[["+chosen+"]]","wiki completion replaces paired brackets")
            let originalTabs = tabs
            newWindow()
            let other = App.controllers.last!
            require(other !== self && other.workspaceFree && !other.showSide && other.tabs.count == 1 && other.active?.editor.string == "","blank standalone window")
            require(App.menuOwner === other && other.lineNumbersItem?.target === other,"standalone command routing")
            require(other.isDraft(other.active!.url),"standalone draft")
            let board = NSPasteboard.withUniqueName()
            let png = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:3,pixelsHigh:2,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            board.setData(png.representation(using:.png,properties:[:]),forType:.png)
            let draftNote = other.active!
            require(draftNote.editor.pasteImage(from:board),"clipboard image")
            board.releaseGlobally()
            let relative = String(draftNote.editor.string.dropFirst("![Image](".count).dropLast())
            require(relative.hasPrefix("assets/") && fm.fileExists(atPath:draftsFolder.appendingPathComponent(relative).path),"draft image saved")
            let destination = root.appendingPathComponent("Moved.md")
            require(other.moveDraft(draftNote.url,to:destination) != nil && fm.fileExists(atPath:root.appendingPathComponent(relative).path),"image copied with draft")
            other.window.close()
            window.makeKeyAndOrderFront(nil)
            require(tabs == originalTabs,"preserve parent tabs")
            require(App.controllers.count == 1,"closed window removed")
            require(App.menuOwner === self && lineNumbersItem?.target === self,"restore window menus without workspace interference")
            // A folderless window closes with its last tab. The main window stays open.
            newWindow()
            let blank = App.controllers.last!
            let shortcut = menuBar?.items.compactMap { $0.submenu }.flatMap { $0.items }.first { $0.action == #selector(closeWindow) }
            require(shortcut?.keyEquivalent == "w" && shortcut?.keyEquivalentModifierMask == [.command,.shift],"Close Window shortcut")
            blank.closeNote()
            require(App.controllers.count == 1 && !blank.window.isVisible,"closing the last tab closes a folderless window")
            window.makeKeyAndOrderFront(nil)
            require(window.isVisible && tabs == originalTabs && App.menuOwner === self,"main window unaffected")
            // Untitled notes come back at launch without a saved tab, with the
            // text typed just before a crash, and quitting never asks about them.
            let savedRecovery = recoveryFolder
            recoveryFolder = fm.temporaryDirectory.appendingPathComponent("LeafCheck-Recovery-"+UUID().uuidString,isDirectory:true)
            try! fm.createDirectory(at:recoveryFolder,withIntermediateDirectories:true)
            try? fm.removeItem(at:draftsFolder)
            try! fm.createDirectory(at:draftsFolder,withIntermediateDirectories:true)
            let lost = draftsFolder.appendingPathComponent("Untitled.md").standardizedFileURL
            let crashed = draftsFolder.appendingPathComponent("Untitled 2.md").standardizedFileURL
            let emptyDraft = draftsFolder.appendingPathComponent("Untitled 3.md").standardizedFileURL
            try! "kept for months".write(to:lost,atomically:true,encoding:.utf8)
            usleep(20000)
            try! Data().write(to:crashed)
            try! Data().write(to:emptyDraft)
            let snapshot = try! JSONEncoder().encode(RecoveryFile(path:crashed.path,text:"typed before the crash",date:Date()))
            try! snapshot.write(to:recoveryFile(crashed))
            require(adoptDrafts() == [lost,crashed] && tabs.suffix(2) == [lost,crashed],"untitled notes without a tab are reopened")
            require((try? String(contentsOf:crashed,encoding:.utf8)) == "typed before the crash" && !fm.fileExists(atPath:recoveryFile(crashed).path),"text typed before a crash is restored")
            require(!fm.fileExists(atPath:emptyDraft.path) && adoptDrafts().isEmpty,"empty untitled notes are dropped and nothing is added twice")
            openNote(crashed)
            require(active?.editor.string == "typed before the crash" && unsaved(crashed),"restored note opens with its text and stays marked unsaved")
            newWindow()
            let side = App.controllers.last!
            side.active!.editor.write("second window",over:NSRange(location:0,length:0))
            let sideDraft = side.active!.url
            require(applicationShouldTerminate(NSApp) == .terminateNow,"quitting does not ask about untitled notes")
            disk.sync {}
            require((try? String(contentsOf:sideDraft,encoding:.utf8)) == "second window" && fm.fileExists(atPath:lost.path),"untitled notes are kept on quit")
            side.window.close()
            window.makeKeyAndOrderFront(nil)
            closeTab(lost,confirmed:true); closeTab(crashed,confirmed:true)
            openNote(originalTabs.first!)
            try? fm.removeItem(at:recoveryFolder)
            recoveryFolder = savedRecovery
            try? fm.removeItem(at:draftsFolder)
            // Settings: a closed page is reused, switches are the light kind, and
            // an unchanged folder does not rebuild the sidebar rows.
            closedPages.removeAll()
            showPage(.settings)
            let firstPage = currentPage!
            func toggles(_ v:NSView) -> [Toggle] { (v as? Toggle).map { [$0] } ?? v.subviews.flatMap(toggles) }
            func systemSwitches(_ v:NSView) -> Int { (v is NSSwitch ? 1:0)+v.subviews.map(systemSwitches).reduce(0,+) }
            require(toggles(firstPage).count >= 10 && systemSwitches(firstPage) == 0,"Settings uses light switches")
            let lineToggle = toggles(firstPage).first { $0.accessibilityLabel() == "Line numbers" }!
            let hadNumbers = style.lineNumbers
            lineToggle.performClick(nil)
            require(style.lineNumbers != hadNumbers && lineToggle.state == (style.lineNumbers ? .on:.off),"a switch click changes its setting")
            lineToggle.performClick(nil)
            require(style.lineNumbers == hadNumbers,"and back")
            closePage(firstPage)
            require(pages.isEmpty && closedPages[.settings] === firstPage,"closed Settings page is kept")
            showPage(.settings)
            require(currentPage === firstPage && pages.count == 1 && closedPages.isEmpty,"reopening reuses the page")
            closePage(firstPage)
            openNote(originalTabs.first!)
            book.refresh()      // list what the checks above added
            let rowBefore = book.tree.view(atColumn:0,row:0,makeIfNecessary:true)
            book.refresh()
            require(book.tree.view(atColumn:0,row:0,makeIfNecessary:true) === rowBefore,"unchanged folder keeps its sidebar rows")
            let extra = root.appendingPathComponent("AAA first.md")
            try! "x".write(to:extra,atomically:true,encoding:.utf8)
            book.refresh()
            require((0..<book.tree.numberOfRows).contains { (book.tree.item(atRow:$0) as? Entry)?.url.lastPathComponent == "AAA first.md" },"a new file still appears in the sidebar")
            try! fm.removeItem(at:extra)
            book.refresh()
            // Tab rows are updated in place, not rebuilt, when the tab changes.
            openNote(originalTabs[0])
            let keptRows = design.tabRows
            openNote(originalTabs[1])
            require(design.tabRows.count == keptRows.count && zip(design.tabRows,keptRows).allSatisfy { $0 === $1 },"switching tabs keeps the tab rows")
            require(design.tabRows.filter(\.current).count == 1 && design.tabRows.first(where:\.current)?.button?.title == originalTabs[1].deletingPathExtension().lastPathComponent,"the current row follows the tab")
            showPage(.settings)
            require(design.tabRows.filter(\.current).first?.button?.title == "Settings","the Settings row is current")
            if let current = currentPage { closePage(current) }
            let tabRowCount = tabsView.subviews.compactMap { $0 as? HoverRow }.count
            require(tabRowCount == design.tabRows.count && tabRowCount == tabs.count+(headerTabs ? 0:1),"no stale tab rows are left")
            // A refresh must not touch the window colour, appearance or title when
            // nothing changed: each change makes every control update.
            let colourBefore = window.backgroundColor, lookBefore = window.appearance
            refresh()
            require(window.backgroundColor == colourBefore && window.appearance === lookBefore,"refresh leaves an unchanged window alone")
            openNote(originalTabs[0])
            // A page prepared in the background must come up in front of the sheet.
            closedPages.values.forEach { $0.removeFromSuperview() }
            closedPages.removeAll()
            prewarmSettings(force:true)
            let warmed = closedPages[.settings]
            require(warmed != nil && warmed!.isHidden && warmed!.superview === canvas,"Settings is prepared hidden")
            canvas.addSubview(warmed!,positioned:.below,relativeTo:nil)
            showPage(.settings)
            canvas.layoutSubtreeIfNeeded()
            require(currentPage === warmed && !warmed!.isHidden && canvas.subviews.last === warmed,"a prepared page is shown in front of everything")
            require(warmed!.frame.width > 300 && warmed!.frame.height > 200 && toggles(warmed!).contains { $0.frame.width > 0 && !$0.isHiddenOrHasHiddenAncestor },"and it is laid out with visible rows")
            closePage(warmed!)
            openNote(originalTabs[0])
            print("PASS Settings page reuse, light switches and sidebar refresh")
            // Dropped files open as tabs; folders and pictures do not.
            let dropFolder = fm.temporaryDirectory.appendingPathComponent("LeafDrop-"+UUID().uuidString)
            try! fm.createDirectory(at:dropFolder,withIntermediateDirectories:true)
            let dropA = dropFolder.appendingPathComponent("Dropped one.md"), dropB = dropFolder.appendingPathComponent("Dropped two.txt")
            let dropPicture = dropFolder.appendingPathComponent("Picture.png"), dropCode = dropFolder.appendingPathComponent("script.py")
            for file in [dropA,dropB,dropPicture,dropCode] { try! "dropped".write(to:file,atomically:true,encoding:.utf8) }
            require(App.opensAsNote(dropA) && App.opensAsNote(dropB) && App.opensAsNote(dropCode),"text files can be dropped")
            require(!App.opensAsNote(dropPicture) && !App.opensAsNote(dropFolder) && !App.opensAsNote(dropFolder.appendingPathComponent("missing.md")),"pictures, folders and missing files are refused")
            let dragBoard = NSPasteboard.withUniqueName()
            dragBoard.clearContents()
            dragBoard.writeObjects([dropA as NSURL,dropFolder as NSURL,dropPicture as NSURL,dropB as NSURL])
            let found = App.notes(in:dragBoard).map { $0.standardizedFileURL.path }
            require(found == [dropA,dropB].map { $0.standardizedFileURL.path },"only notes are taken from a drag")
            dragBoard.releaseGlobally()
            let tabsBeforeDrop = tabs
            require(!openDropped([]) && tabs == tabsBeforeDrop,"an empty drop does nothing")
            require(openDropped([dropA,dropB]),"dropped files are accepted")
            let droppedNames = tabs.map(\.lastPathComponent)
            require(droppedNames.contains("Dropped one.md") && droppedNames.contains("Dropped two.txt") && active?.url.lastPathComponent == "Dropped two.txt","dropped files open as tabs and the last one is shown")
            require(responds(to:#selector(App.performDragOperation(_:))) && responds(to:#selector(App.draggingEntered(_:))),"the window delegate handles drags")
            for name in ["Dropped one.md","Dropped two.txt"] { if let url = tabs.first(where:{ $0.lastPathComponent == name }) { closeTab(url,confirmed:true) } }
            require(tabs.count == tabsBeforeDrop.count,"dropped tabs close again")
            try? fm.removeItem(at:dropFolder)
            openNote(originalTabs[0])
            print("PASS dropped files open as tabs")
            print("PASS untitled notes survive a crash, a restart and quitting")
            print("PASS command discovery, wiki completion, independent windows, assets and first save")
            // A conflict is reported once. Autosave keeps trying and recovers.
            let clash = root.appendingPathComponent("Clash.md").standardizedFileURL
            try! "base".write(to:clash,atomically:true,encoding:.utf8)
            openNote(clash)
            let mine = active!
            func edit(_ text:String) { mine.editor.write(text,over:NSRange(location:0,length:0)) }
            func dotIsOrange() -> Bool {
                design.tabRows.first { $0.current }?.dot?.layer?.backgroundColor == NSColor.systemOrange.cgColor
            }
            try! "theirs".write(to:clash,atomically:true,encoding:.utf8)
            edit("one ")
            answer = .alertSecondButtonReturn; asked = 0
            startSave()
            DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { [self] in
                require(asked == 1 && mine.dirty && mine.failure != nil && dotIsOrange(),"a conflict is reported and marked")
                require(saveDelay?.isValid == true,"another try is scheduled")
                edit("two ")
                startSave()
                DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { [self] in
                    require(asked == 1 && mine.dirty && (try? String(contentsOf:clash,encoding:.utf8)) == "theirs","later tries stay quiet and never overwrite")
                    try! "base".write(to:clash,atomically:true,encoding:.utf8)
                    startSave()
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { [self] in
                        require(asked == 1 && !mine.dirty && mine.failure == nil && !dotIsOrange(),"autosave recovers")
                        require((try? String(contentsOf:clash,encoding:.utf8)) == "two one base","recovered text is on disk")
                        // Save As in a conflict leaves no snapshot behind.
                        try! "theirs".write(to:clash,atomically:true,encoding:.utf8)
                        edit("three ")
                        writeRecovery(wait:true)
                        require(pendingRecoveries().contains { $0.note == clash },"snapshot during a conflict")
                        let copy = root.appendingPathComponent("Clash copy.md").standardizedFileURL
                        require(saveCopy(mine,to:copy) && active?.url == copy && active?.editor.string == "three two one base","Save As keeps the edits")
                        require(!pendingRecoveries().contains { $0.note == clash } && (try? String(contentsOf:clash,encoding:.utf8)) == "theirs","and leaves the other version alone")
                        print("PASS autosave after a conflict, Save As and its recovery snapshot")
                        try? fm.removeItem(at:root)
                        print("PASS feature checks")
                        exit(0)
                    }
                }
            }
        }
    }
}
