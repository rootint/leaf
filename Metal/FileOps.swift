#if !BLIND
import AppKit

extension App {
    // Point every open tab, cached note and saved position at a new location
    // after a file or folder moved. Works for a folder that contains tabs.
    func retarget(_ old:URL,_ new:URL) {
        let from = old.standardizedFileURL.path, to = new.standardizedFileURL.path
        func moved(_ url:URL) -> URL? {
            if url.path == from { return URL(fileURLWithPath:to).standardizedFileURL }
            if url.path.hasPrefix(from+"/") { return URL(fileURLWithPath:to+url.path.dropFirst(from.count)).standardizedFileURL }
            return nil
        }
        for url in tabs {
            guard let target = moved(url), target != url else { continue }
            if tabs.contains(target) {
                // The file that was there has been replaced. Keep one tab for it:
                // the one on screen, so unsaved edits stay and report a conflict.
                if active?.url == target {
                    forgetTab(url)
                    if let n = active, !n.dirty, n.changedOnDisk() { openNote(target,reload:true) }
                    continue
                }
                let wasPinned = pinned.contains(target)
                forgetTab(target)
                if wasPinned { pinned.insert(url) }
            }
            if let i = tabs.firstIndex(of:url) { tabs[i] = target }
            if let i = recency.firstIndex(of:url) { recency[i] = target }
            if let i = tabHistory.firstIndex(of:.note(url)) { tabHistory[i] = .note(target) }
            if let p = positions.removeValue(forKey:url) { positions[target] = TabPosition(p,movedTo:target) }
            if pinned.remove(url) != nil { pinned.insert(target) }
            if let n = notes.removeValue(forKey:url) {
                n.url = target
                n.editor.note = target
                notes[target] = n
            }
            watches.removeValue(forKey:url)
            missing.remove(url)
            moveRecovery(url,target)
        }
        if let n = active {
            book.current = n.url
            if !isTesting && !secondary { dict.set(n.url.path,forKey:"last") }
        }
        if let root = moved(book.root.url) ?? (book.root.url.path == from ? new:nil) {
            book.root = Entry(root)
            if !isTesting && !secondary { dict.set(root.path,forKey:"folder") }
        }
        orderPinned()
        book.stale = true
        refresh()
        saveSession()
    }
    // Drop everything kept for a tab whose file was replaced by another one.
    private func forgetTab(_ url:URL) {
        tabs.removeAll { $0 == url }
        recency.removeAll { $0 == url }
        tabHistory.removeAll { $0 == .note(url) }
        notes.removeValue(forKey:url)
        positions.removeValue(forKey:url)
        pinned.remove(url)
        watches.removeValue(forKey:url)
        missing.remove(url)
        clearRecovery(url)
    }
    private func prompt(_ title:String,_ info:String,_ value:String,_ button:String,stem:Bool = false) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = info
        let field = NSTextField(frame:NSRect(x:0,y:0,width:280,height:24))
        field.stringValue = value
        alert.accessoryView = field
        alert.addButton(withTitle:button)
        alert.addButton(withTitle:"Cancel")
        alert.window.initialFirstResponder = field
        alert.window.appearance = window.appearance
        if stem {
            // Select the name without its extension, like Finder.
            DispatchQueue.main.async {
                let length = ((value as NSString).deletingPathExtension as NSString).length
                field.currentEditor()?.selectedRange = NSRange(location:0,length:length)
            }
        }
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains(":") else { NSSound.beep(); return nil }
        return name
    }
    private func isFolder(_ url:URL) -> Bool { (try? url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true }
    // Save the active note first, so the file that moves holds the latest text.
    private func prepare(_ url:URL) -> Bool {
        guard fm.fileExists(atPath:url.path) else { book.refresh(); NSSound.beep(); return false }
        return flush()
    }
    func renameItem(_ url:URL) {
        guard prepare(url), var name = prompt("Rename",url.lastPathComponent,url.lastPathComponent,"Rename",stem:!isFolder(url)) else { return }
        if !isFolder(url) && (name as NSString).pathExtension.isEmpty && !url.pathExtension.isEmpty { name += "."+url.pathExtension }
        let target = url.deletingLastPathComponent().appendingPathComponent(name)
        guard target.path != url.path else { return }
        do {
            // A change of letter case alone is still a rename on a case-insensitive volume.
            if fm.fileExists(atPath:target.path) && target.path.lowercased() != url.path.lowercased() { throw CocoaError(.fileWriteFileExists) }
            try fm.moveItem(at:url,to:target)
            retarget(url,target)
        } catch { showError(error) }
    }
    func duplicateItem(_ url:URL) {
        guard prepare(url) else { return }
        let folder = url.deletingLastPathComponent(), ext = url.pathExtension
        let stem = url.deletingPathExtension().lastPathComponent
        var target = url, n = 1
        repeat {
            let name = stem+(n == 1 ? " copy":" copy \(n)")
            target = folder.appendingPathComponent(ext.isEmpty ? name:name+"."+ext)
            n += 1
        } while fm.fileExists(atPath:target.path)
        do {
            try fm.copyItem(at:url,to:target)
            book.refresh()
            if !isFolder(target) { openNote(target) }
        } catch { showError(error) }
    }
    func moveItem(_ url:URL) {
        guard prepare(url) else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = url.deletingLastPathComponent()
        panel.prompt = "Move"
        panel.message = "Choose a folder for “\(url.lastPathComponent)”"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        relocate(url,into:folder)
    }
    func relocate(_ url:URL,into folder:URL) {
        let target = folder.appendingPathComponent(url.lastPathComponent)
        guard target.standardizedFileURL.path != url.standardizedFileURL.path else { return }
        do {
            if folder.standardizedFileURL.path == url.standardizedFileURL.path || folder.standardizedFileURL.path.hasPrefix(url.standardizedFileURL.path+"/") {
                throw CocoaError(.fileWriteInvalidFileName)
            }
            if fm.fileExists(atPath:target.path) { throw CocoaError(.fileWriteFileExists) }
            // Pasted images are linked by a path next to the note. Copy them, as
            // other notes in the old folder may use the same ones.
            if !isFolder(url), let text = try? String(contentsOf:url,encoding:.utf8) { try copyAssets(url,to:target,text:text) }
            try fm.moveItem(at:url,to:target)
            retarget(url,target)
        } catch { showError(error) }
    }
    // File menu: a new folder next to the current note, or at the top level.
    @objc func newFolder() {
        if workspaceFree { openFolder(); return }
        let here = active.map { $0.url.deletingLastPathComponent() }
        let inside = here.map { $0.path == book.root.url.path || $0.path.hasPrefix(book.root.url.path+"/") } ?? false
        createFolder(in:inside ? here!:book.root.url)
    }
    // The new folder is named in place in the sidebar, without a dialog.
    func createFolder(in folder:URL) {
        if !showSide {
            focus = false
            hiddenSide = false
            if !secondary { dict.set(false,forKey:"sideHidden") }
            refresh()
        }
        book.failed = { [weak self] error in self?.showError(error) }
        book.finished = { [weak self] in self?.takeFocus() }
        book.beginNewFolder(in:folder)
    }
    func trashItem(_ url:URL) {
        guard prepare(url) else { return }
        let path = url.standardizedFileURL.path
        guard path != book.root.url.standardizedFileURL.path else { NSSound.beep(); return }
        let open = tabs.filter { $0.path == path || $0.path.hasPrefix(path+"/") }
        // An untitled note asks first. Cancel keeps it, and Save moves it
        // somewhere else, so either way there is nothing to put in the Trash.
        for tab in open where isDraft(tab) {
            guard resolveDraft(tab) else { return }
        }
        for tab in open { watches.removeValue(forKey:tab) }
        do {
            try discard(url)
            // Every open note was saved above, so closing them writes nothing.
            for tab in open {
                clearRecovery(tab)
                closeTab(tab,confirmed:true)
            }
            book.refresh()
        } catch {
            refresh()       // the notes stay open, so watch their files again
            showError(error)
        }
    }
}
#endif
