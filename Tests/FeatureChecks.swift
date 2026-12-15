import AppKit

// Isolated functional checks. Runs only in the feature test bundle.
extension App {
    func test() {
        let path = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("FeatureCheck.log").path
        freopen(path,"w",stdout); setbuf(stdout,nil)
        let root = book.root.url
        guard isTesting,root.lastPathComponent.hasPrefix("LeafCheck-"),var note = active,
              note.url.deletingLastPathComponent().resolvingSymlinksInPath().path == root.resolvingSymlinksInPath().path else { print("FAIL unsafe test path"); exit(2) }
        var e = note.editor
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
        print("PASS untitled notes: create, name, save and discard")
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
            func findSwitch(_ view:NSView) -> NSSwitch? {
                if let control = view as? NSSwitch, control.accessibilityLabel() == label { return control }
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
        toggleFocus()
        require(tabsScroll.isHiddenOrHasHiddenAncestor,"focus hides header")
        hiddenSide = false
        toggleFocus()
        toggleSetting("Horizontal tabs",false,from:design.horizontalTabs)
        require(!DesignParts().horizontalTabs && tabsScroll.superview === sidebar && !design.section.isHidden && !design.title.isHidden && book.scroll.frame.minY == treeY,"restore vertical layout")
        print("PASS horizontal tabs, files sidebar, overflow, pin, drag, focus and vertical layout")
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
            try? fm.removeItem(at:root)
            print("PASS feature checks")
            exit(0)
        }
    }
}
