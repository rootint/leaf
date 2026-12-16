import AppKit

extension App {
    func openNote(_ file:URL,reload:Bool = false) {
        let url = file.absoluteURL.standardizedFileURL
        guard flush() else { book.reveal(active?.url); return }
        do {
            let n:Note
            if !reload,let cached = notes[url],!cached.changedOnDisk() { n = cached }
            else {
                n = try Note(url,style:style)
                notes[url] = n
            }
#if METAL_EDITOR && !BLIND
            hidePage()
            rememberTab()
            findBar.noteWillChange()
            pendingPreviewY = positions[url]?.previewY
#endif
            active?.scroll.removeFromSuperview()
#if METAL_EDITOR
            active?.editor.onChange = nil
            active?.editor.onScroll = nil
#if DESIGN
            active?.editor.onCaret = nil
            n.editor.onCaret = { [weak self] in self?.updatePill() }
#endif
#else
            active?.editor.delegate = nil
            active?.editor.textStorage?.delegate = nil
#endif
            active = n
#if BLIND
            n.editor.showTrial(Trials.number)
#endif
            if !tabs.contains(url) { tabs.append(url) }
            recency.removeAll { $0 == url }
            recency.append(url)
            while recency.count > 6 { notes.removeValue(forKey:recency.removeFirst()) }
#if METAL_EDITOR
            n.editor.onChange = { [weak self,weak n] in
                guard let self,let n,self.active === n else { return }
                self.didEdit(n)
            }
            n.editor.onScroll = { [weak self] in
                if self?.mode == .split { self?.syncScroll() }
            }
#else
            n.editor.delegate = self
            n.editor.textStorage?.delegate = self
#endif
            n.editor.onEscape = { [weak self] in if self?.focus == true { self?.toggleFocus() } }
            canvas.addSubview(n.scroll,positioned:.below,relativeTo:divider)
#if !METAL_EDITOR
            n.scroll.contentView.postsBoundsChangedNotifications = true
#endif
            book.current = url
            if !isTesting && !secondary { dict.set(url.path,forKey:"last") }
            markEdited(false)
            generation += 1
            refresh()
#if METAL_EDITOR && !BLIND
            positions[url]?.restore(n.editor)
            findBar.noteDidChange()
#endif
            takeFocus()
        } catch { showError(error) }
    }
    func takeFocus() {
#if METAL_EDITOR && !BLIND
        if let currentPage { currentPage.focusSearch(); return }
#endif
        if previewing && mode == .read { window.makeFirstResponder(reader); return }
#if BLIND
        window.makeFirstResponder(active?.editor.input)
#else
        window.makeFirstResponder(active?.editor)
#endif
    }
    func showError(_ error:Error) {
        pendingChanges = true
        _ = ask(NSAlert(error:error))
        pendingChanges = false
    }
    // Saving preferences. Untitled notes always save to their private drafts folder.
    var autosaveOn:Bool { !dict.bool(forKey:"noAutosave") }
    var saveOnBlur:Bool { !dict.bool(forKey:"noSaveOnBlur") }
    var autosaveDelay:Double {
        let seconds = dict.double(forKey:"autosaveDelay")
        return seconds > 0 ? min(60,max(0.5,seconds)):1.5
    }
    func mustAutosave(_ n:Note) -> Bool {
#if METAL_EDITOR && !BLIND
        return isDraft(n.url)
#else
        return false
#endif
    }
    // A note with changes that are not in its file yet. An untitled note
    // counts as unsaved until it is given a file, like in Sublime Text.
    func unsaved(_ url:URL) -> Bool {
#if METAL_EDITOR && !BLIND
        if isDraft(url) {
            if let n = notes[url] { return n.editor.buffer.count > 0 }
            return ((try? fm.attributesOfItem(atPath:url.path))?[.size] as? NSNumber)?.intValue ?? 0 > 0
        }
#endif
        return notes[url]?.dirty == true
    }
    // The Design build marks unsaved notes on their tabs only. The system's
    // dot in the close button makes the title bar lay its buttons out again.
    func markEdited(_ on:Bool) {
#if !DESIGN
        if window.isDocumentEdited != on { window.isDocumentEdited = on }
#endif
    }
    // The unsaved dot turns orange, and the tab's tip says why, while saving fails.
    func markFailure() {
#if DESIGN
        for row in design.tabRows {
            guard let b = row.button, tabs.indices.contains(b.tag) else { continue }
            let url = tabs[b.tag], problem = url == active?.url ? active?.failure:nil
            row.dot?.layer?.backgroundColor = (problem == nil ? style.fg.withAlphaComponent(0.8):NSColor.systemOrange).cgColor
            let tip = url.path+(problem.map { "\nNot saved. "+$0.localizedDescription } ?? "")
            if b.toolTip != tip { b.toolTip = tip }
        }
#endif
    }
    // Update only the marks that changed, without rebuilding the tabs.
    func syncDirtyMark() {
        let now = Set(tabs.filter(unsaved))
        guard now != dirtyShown else { return }
        for url in now.symmetricDifference(dirtyShown) { tabMarkers[url]?(now.contains(url)) }
        dirtyShown = now
    }
    func flush() -> Bool {
#if METAL_EDITOR && !BLIND
        (reader as? MarkdownReader)?.finishCell()
#endif
#if METAL_EDITOR
        active?.editor.unmarkText()
#endif
        cancelSaveTimers()
        guard let n = active,n.dirty else { return true }
        do {
            try n.flush()
            markEdited(false)
            syncDirtyMark()
#if METAL_EDITOR && !BLIND
            clearRecovery(n.url)
#endif
            markFailure()
            return true
        } catch {
            n.failure = error
            return resolve(n,error:error)
        }
    }
    func resolve(_ n:Note,error:Error) -> Bool {
        guard !pendingChanges else { return false }
        pendingChanges = true
        defer { pendingChanges = false }
        n.warned = true
        markFailure()
        let a = NSAlert()
        a.messageText = "Couldn’t save \(n.url.lastPathComponent)"
        a.informativeText = error.localizedDescription
        a.addButton(withTitle:"Save As…")
        a.addButton(withTitle:"Keep Editing")
        a.addButton(withTitle:"Discard My Changes").hasDestructiveAction = true
        let r = ask(a)
        if r == .alertFirstButtonReturn { return saveCopy(n) }
        if r == .alertThirdButtonReturn {
#if METAL_EDITOR && !BLIND
            clearRecovery(n.url)
#endif
            n.saved = n.revision
            notes.removeValue(forKey:n.url)
            if fm.fileExists(atPath:n.url.path) { openNote(n.url,reload:true) } else { closeTab(n.url) }
            return true
        }
        return false
    }
    @objc func save() {
        if showingPage { window.makeFirstResponder(nil); return }
#if METAL_EDITOR && !BLIND
        if let n = active, isDraft(n.url) { _ = saveDraft(n.url); return }
#endif
        _ = flush()
    }
    @objc func saveAs() {
#if METAL_EDITOR && !BLIND
        if !showingPage, let n = active, isDraft(n.url) { _ = saveDraft(n.url); return }
#endif
        if !showingPage,let n = active { _ = saveCopy(n) }
    }
    func saveCopy(_ n:Note) -> Bool {
        let p = NSSavePanel()
        p.directoryURL = n.url.deletingLastPathComponent()
        p.nameFieldStringValue = n.url.deletingPathExtension().lastPathComponent + " copy.md"
        guard p.runModal() == .OK, let url = p.url else { return false }
        return saveCopy(n,to:url)
    }
    func saveCopy(_ n:Note,to url:URL) -> Bool {
        do {
            disk.sync {}
#if METAL_EDITOR && !BLIND
            try copyAssets(n.url,to:url,text:n.editor.string)
#endif
            try replaceFile(url,Data(n.editor.string.utf8))
            n.saved = n.revision
#if METAL_EDITOR && !BLIND
            // These edits are safe in the new file. A snapshot left behind would
            // offer to put them back over the original at the next launch.
            clearRecovery(n.url)
#endif
            book.stale = true
            notes.removeValue(forKey:n.url)
            openNote(url,reload:true)
            return true
        } catch { showError(error); return false }
    }
    private func cancelSaveTimers() {
        saveDelay?.invalidate()
        periodic?.invalidate()
        saveDelay = nil
        periodic = nil
    }
    func startSave() {
        guard let n = active else { return }
#if METAL_EDITOR
        guard !n.editor.hasMarkedText() else { return }
#endif
        cancelSaveTimers()
        n.autosave { [weak self,weak n] in
            guard let self,let n,self.active === n else { return }
            self.markEdited(n.dirty)
            self.syncDirtyMark()
#if METAL_EDITOR && !BLIND
            if !n.dirty { self.clearRecovery(n.url) }
#endif
            self.markFailure()
            if let error = n.failure {
                if !n.warned { _ = self.resolve(n,error:error) }
                // Keep trying quietly. The save only goes through once the disk
                // is writable again or the conflict is gone.
                if self.active === n, n.dirty, self.saveDelay?.isValid != true, self.autosaveOn || self.mustAutosave(n) {
                    self.saveDelay = Timer.scheduledTimer(withTimeInterval:15,repeats:false) { [weak self] _ in self?.startSave() }
                }
            }
            else if n.dirty && self.saveDelay?.isValid != true { self.startSave() }
        }
    }
#if !METAL_EDITOR
    func textStorage(_ storage:NSTextStorage,didProcessEditing editedMask:NSTextStorageEditActions,range:NSRange,changeInLength delta:Int) {
        guard editedMask.contains(.editedCharacters),let n = active else { return }
        let pos = storage.mutableString.lineRange(for:NSRange(location:min(range.location,storage.length),length:0)).location
        n.paint.reset(from:pos)
    }
    func textDidChange(_ notification:Notification) {
        guard let n = active,notification.object as? Editor === n.editor else { return }
        didEdit(n)
    }
#endif
    func didEdit(_ n:Note) {
        n.revision += 1
#if METAL_EDITOR && !BLIND
        if !findBar.isHidden { findBar.textEdited() }
        scheduleRecovery()
#endif
        markEdited(true)
        syncDirtyMark()
#if DESIGN
        countText()
#endif
#if EXPERIMENT
        scheduleStats()
#endif
        saveDelay?.invalidate()
        if autosaveOn || mustAutosave(n) {
            let delay = mustAutosave(n) ? 1.5:autosaveDelay
            saveDelay = Timer.scheduledTimer(withTimeInterval:delay,repeats:false) { [weak self] _ in self?.startSave() }
            // Bound unsaved work even when typing never pauses.
            if periodic?.isValid != true {
                periodic = Timer.scheduledTimer(withTimeInterval:max(10,delay),repeats:false) { [weak self] _ in self?.startSave() }
            }
        }
        if previewing { requestPreview() }
    }
    func requestPreview(now:Bool = false) {
        previewDelay?.invalidate()
        guard previewing else { return }
        if now { render(); return }
        if -renderStarted.timeIntervalSinceNow > 1 { renderStarted = Date() }
        let delay = min(0.14,max(0.01,0.65+renderStarted.timeIntervalSinceNow))
        previewDelay = Timer.scheduledTimer(withTimeInterval:delay,repeats:false) { [weak self] _ in self?.render() }
    }
    func render() {
        guard previewing,let n = active,let reader,let preview else { return }
        if rendering { rerender = true; return }
        rendering = true
        rerender = false
        renderStarted = Date()
        let ticket = generation, revision = n.revision
        let width = preview.contentSize.width-2*reader.textContainerInset.width-14
        let text = n.editor.string, url = n.url, previous = previewBlocks
        previewQueue.async { [renderer,style,weak self] in
            let result = renderer.render(text,file:url,style:style,width:width,previous:previous)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.rendering = false
                if ticket == self.generation, self.previewing, let reader = self.reader, let storage = reader.textStorage {
                    let pos = self.preview?.contentView.bounds.origin ?? .zero
                    let length = storage.length - (result.range?.length ?? storage.length) + result.content.length
                    let lazyLayout = !result.hasTables && length >= 400_000
                    if reader.layoutManager?.allowsNonContiguousLayout != lazyLayout {
                        reader.layoutManager?.allowsNonContiguousLayout = lazyLayout
                    }
                    result.apply(to:storage)
#if METAL_EDITOR && !BLIND
                    (reader as? MarkdownReader)?.revision = revision
#endif
                    self.previewBlocks = result.blocks
                    self.previewHasTables = result.hasTables
                    if previous == nil {
                        reader.linkTextAttributes = [.foregroundColor:self.style.accent,.underlineStyle:1]
                    }
                    // TextKit reuses the unchanged paragraphs. Finish layout
                    // before restoring the scroll position or syncing heights.
                    if !lazyLayout, let box = reader.textContainer { reader.layoutManager?.ensureLayout(for:box) }
#if METAL_EDITOR && !BLIND
                    let restoringPosition = self.pendingPreviewY != nil
                    reader.scroll(NSPoint(x:pos.x,y:self.pendingPreviewY ?? pos.y))
                    self.pendingPreviewY = nil
                    if self.mode == .split && !restoringPosition { self.syncScroll() }
#else
                    reader.scroll(pos)
                    self.syncScroll()
#endif
                }
                if self.rerender { self.render() }
            }
        }
    }
    @objc func scrollChanged(_ notification:Notification) {
        // AppKit sometimes repaints only a narrow exposed strip through the
        // middle of a cell. Invalidate the viewport, never the entire note.
        if previewHasTables, let clip = notification.object as? NSClipView,
           clip === preview?.contentView, let reader {
            reader.setNeedsDisplay(reader.visibleRect)
            return
        }
#if METAL_EDITOR
        return
#else
        guard previewing,mode == .split,let clip = notification.object as? NSClipView,clip === active?.scroll.contentView else { return }
        syncScroll()
#endif
    }
    func syncScroll() {
        guard style.sync,let src = active?.scroll,let dst = preview,let reader else { return }
#if METAL_EDITOR
        let percent = src.scrollFraction
#else
        let percent = (src.contentView.bounds.minY/max(1,src.documentView!.bounds.height-src.contentSize.height)).clamped(0...1)
#endif
        let y = percent * max(0,reader.frame.height-dst.contentSize.height)
        if abs(dst.contentView.bounds.minY-y) > 0.5 { dst.contentView.scroll(to:NSPoint(x:0,y:y)); dst.reflectScrolledClipView(dst.contentView) }
    }
    func pinnedTab(_ i:Int) -> Bool {
#if METAL_EDITOR && !BLIND
        return tabs.indices.contains(i) && pinned.contains(tabs[i])
#else
        return false
#endif
    }
    @objc func tabClick(_ sender:NSButton) {
#if METAL_EDITOR && !BLIND
        selectTab(sender.tag)
#else
        openNote(tabs[sender.tag])
#endif
    }
    @objc func closeClick(_ sender:NSButton) {
        if tabs.indices.contains(sender.tag) { closeTab(tabs[sender.tag]); return }
#if METAL_EDITOR && !BLIND
        let index = sender.tag-tabs.count
        if pages.indices.contains(index) { closePage(pages[index]) }
#endif
    }
    @objc func closeNote() {
#if METAL_EDITOR && !BLIND
        if let currentPage { closePage(currentPage); return }
#endif
        if let url = active?.url { closeTab(url) } else { window.performClose(nil) }
    }
    @objc func closeWindow() { window.performClose(nil) }
    // A window without a folder has nothing to show once its last tab is gone.
    func closeIfEmpty() -> Bool {
        guard workspaceFree, tabs.isEmpty else { return false }
#if METAL_EDITOR && !BLIND
        guard pages.isEmpty else { return false }
#endif
        window.close()
        return true
    }
    func closeTab(_ url:URL,confirmed:Bool = false) {
        guard let i = tabs.firstIndex(of:url) else { return }
#if METAL_EDITOR && !BLIND
        // An untitled note is saved, deleted or kept open before its tab closes.
        if !confirmed && isDraft(url) && !resolveDraft(url) { return }
#endif
        let current = active?.url == url
        if current && !flush() { return }
#if METAL_EDITOR && !BLIND
        let visible = currentPage?.tab
        if current { rememberTab(); findBar.noteWillChange() }
        closedTabs.append(positions.removeValue(forKey:url) ?? TabPosition(url))
#if METAL_EDITOR && !BLIND
        pinned.remove(url)
        tabHistory.removeAll { $0 == .note(url) }
        missing.remove(url)
        discardDraft(url)
#endif
        if closedTabs.count > 25 { closedTabs.removeFirst() }
#endif
        tabs.removeAll { $0 == url }
        recency.removeAll { $0 == url }
        notes.removeValue(forKey:url)
        if current && active?.url == url {
            active?.scroll.removeFromSuperview()
            active = nil
            generation += 1
            book.current = nil
            if !tabs.isEmpty { openNote(tabs[min(i,tabs.count-1)]) }
            else {
                focus = false
                if !secondary { dict.removeObject(forKey:"last") }
#if METAL_EDITOR && !BLIND
                findBar.dismiss()
#endif
            }
        }
#if METAL_EDITOR && !BLIND
        if let visible, currentPage == nil { showPage(visible); return }
        if active == nil && currentPage == nil, let other = pages.last { showPage(other.tab); return }
#endif
        if closeIfEmpty() { return }
        refresh()
    }
    @objc func openFile() {
        let p = NSOpenPanel()
        p.directoryURL = workspaceFree ? nil:book.root.url
        guard p.runModal() == .OK,let url = p.url else { return }
        openNote(url)
    }
    @objc func openFolder() {
        let p = NSOpenPanel()
        p.directoryURL = workspaceFree ? nil:book.root.url
        p.canChooseFiles = false
        p.canChooseDirectories = true
        guard p.runModal() == .OK,let url = p.url,flush() else { return }
        workspaceFree = false
        book.root = Entry(url)
        if !secondary { dict.set(url.path,forKey:"folder") }
        hiddenSide = false
        focus = false
        refresh()
        if let file = book.root.children().first(where:{!$0.folder}) { openNote(file.url) }
    }
    @objc func newNote() {
#if METAL_EDITOR && !BLIND
        if workspaceFree { newDraft(); return }
#endif
        createNoteFile(in:book.root.url)
    }
    func createNoteFile(in folder:URL) {
#if METAL_EDITOR && !BLIND
        newDraft(in:folder)
#else
        let p = NSSavePanel()
        p.directoryURL = folder
        p.nameFieldStringValue = "Untitled.md"
        p.title = "New note"
        p.prompt = "Create"
        p.canCreateDirectories = true
        guard p.runModal() == .OK,var url = p.url,flush() else { return }
        if url.pathExtension.isEmpty { url.appendPathExtension("md") }
        do {
            try Data().write(to:url,options:.withoutOverwriting)
            mode = .write
            openNote(url)
        } catch { showError(error) }
#endif
    }
    @objc func toggleSide() {
        if workspaceFree { openFolder(); return }
        hiddenSide.toggle()
        if !secondary { dict.set(hiddenSide,forKey:"sideHidden") }
        refresh(transition:0.18)
    }
    @objc func changeMode() { setMode(Mode(rawValue:modes.selectedSegment) ?? .write) }
    func setMode(_ new:Mode) {
        let animateSplit = (mode == .split || new == .split) && !showingPage
        focus = false
#if METAL_EDITOR && !BLIND
        hidePage()
        if new == .read { findBar.dismiss() }
#endif
        mode = new
        refresh(transition:animateSplit ? 0.18:0)
        takeFocus()
    }
    @objc func togglePreview() { setMode(mode == .read ? .write:.read) }
    @objc func toggleSplit() { setMode(mode == .split ? .write:.split) }
    @objc func toggleFocus() {
        guard active != nil else { return }
#if METAL_EDITOR && !BLIND
        hidePage()
#endif
        focus.toggle()
        refresh(transition:0.22)
        takeFocus()
        if let n = active { n.editor.scrollRangeToVisible(n.editor.selectedRange()) }
    }
    func applyStyle() {
        style.save()
        generation += 1
#if METAL_EDITOR && !BLIND
        if showingPage { rememberTab() }
#endif
        for n in notes.values { n.apply(style) }
        refresh()
#if METAL_EDITOR && !BLIND
        if let currentPage {
            if let n = active { positions[n.url]?.restore(n.editor) }
            currentPage.updateValues()
            return
        }
#endif
        takeFocus()
    }
    @objc func bigger() { style.size = min(36,style.size+1); applyStyle() }
    @objc func smaller() { style.size = max(12,style.size-1); applyStyle() }
}
