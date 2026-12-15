#if !BLIND
import AppKit

// Untitled notes. A new note opens in a tab at once and is kept in a private
// drafts folder, so autosave, the session and crash recovery all cover it.
// The first save asks where it should live.
extension App {
    func isDraft(_ url:URL) -> Bool {
        url.standardizedFileURL.path.hasPrefix(draftsFolder.standardizedFileURL.path+"/")
    }
    @discardableResult func newDraft(in folder:URL? = nil) -> URL? {
        guard flush() else { return nil }
        do {
            try fm.createDirectory(at:draftsFolder,withIntermediateDirectories:true)
            var url = draftsFolder.appendingPathComponent("Untitled.md"), n = 2
            while fm.fileExists(atPath:url.path) {
                url = draftsFolder.appendingPathComponent("Untitled \(n).md")
                n += 1
            }
            try Data().write(to:url,options:.withoutOverwriting)
            url = url.standardizedFileURL
            if let folder { draftTargets[url] = folder }
            if mode == .read { mode = .write }
            openNote(url)
            return url
        } catch { showError(error); return nil }
    }
    private func draftText(_ url:URL) -> String {
        if let n = notes[url] { return n.editor.string }
        return (try? String(contentsOf:url,encoding:.utf8)) ?? ""
    }
    // A file name from the first line of text, like Sublime Text.
    func suggestedName(_ text:String) -> String {
        let line = text.split(whereSeparator:\.isNewline).first { !$0.trimmingCharacters(in:.whitespaces).isEmpty } ?? ""
        var name = line.trimmingCharacters(in:CharacterSet(charactersIn:"#>*_`-+ \t"))
        name = name.replacingOccurrences(of:"/",with:"-").replacingOccurrences(of:":",with:"-")
        name = String(name.prefix(60)).trimmingCharacters(in:CharacterSet(charactersIn:". "))
        return name.isEmpty ? "Untitled":name
    }
    // Keep pasted images reachable when the first save moves a draft, or
    // Save As writes a copy elsewhere. Only copy Leaf-generated image names.
    func copyAssets(_ source:URL,to target:URL,text:String) throws {
        let from = source.deletingLastPathComponent(), to = target.deletingLastPathComponent()
        guard from != to, text.contains("assets/image-") else { return }
        let pattern = try NSRegularExpression(pattern:#"assets/image-[0-9a-f-]{36}\.png"#)
        for match in pattern.matches(in:text,range:NSRange(location:0,length:text.utf16.count)) {
            let path = (text as NSString).substring(with:match.range)
            let file = from.appendingPathComponent(path), dest = to.appendingPathComponent(path)
            guard (try? file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true else { continue }
            if fm.fileExists(atPath:dest.path), fm.contentsEqual(atPath:file.path,andPath:dest.path) { continue }
            try fm.createDirectory(at:dest.deletingLastPathComponent(),withIntermediateDirectories:true)
            try fm.copyItem(at:file,to:dest)
        }
    }
    // Ask for a location and move the draft there. Returns the new location.
    @discardableResult func saveDraft(_ url:URL) -> URL? {
        guard tabs.contains(url) else { return nil }
        if active?.url == url && !flush() { return nil }
        let panel = NSSavePanel()
        panel.directoryURL = draftTargets[url] ?? (workspaceFree ? nil:book.root.url)
        panel.nameFieldStringValue = suggestedName(draftText(url))+".md"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, var target = panel.url else { return nil }
        if target.pathExtension.isEmpty { target.appendPathExtension("md") }
        return moveDraft(url,to:target)
    }
    @discardableResult func moveDraft(_ url:URL,to target:URL) -> URL? {
        do {
            if active?.url == url && !flush() { return nil }
            disk.sync {}
            try copyAssets(url,to:target,text:draftText(url))
            // The save panel has already asked about replacing an existing file.
            if fm.fileExists(atPath:target.path) { try fm.removeItem(at:target) }
            try fm.moveItem(at:url,to:target)
            draftTargets.removeValue(forKey:url)
            retarget(url,target)
            return target.standardizedFileURL
        } catch { showError(error); return nil }
    }
    // Called before an untitled tab closes. False keeps the tab open.
    func resolveDraft(_ url:URL,closingWindow:Bool = false) -> Bool {
        if draftText(url).trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || isTesting { return true }
        if showingPage || active?.url != url { openNote(url) }
        pendingChanges = true
        let alert = NSAlert()
        alert.messageText = "Save “\(suggestedName(draftText(url)))”?"
        alert.informativeText = "This note has not been saved to a file yet."
        alert.addButton(withTitle:"Save…")
        alert.addButton(withTitle:"Cancel")
        alert.addButton(withTitle:"Delete").hasDestructiveAction = true
        alert.window.appearance = window.appearance
        let choice = alert.runModal()
        pendingChanges = false
        if choice == .alertThirdButtonReturn { return true }
        if choice == .alertFirstButtonReturn, let saved = saveDraft(url) {
            if closingWindow { return true }
            closeTab(saved)
        }
        return false
    }
    // Remove what is left of an untitled note after its tab closed.
    func discardDraft(_ url:URL) {
        guard isDraft(url) else { return }
        closedTabs.removeAll { $0.url == url }
        draftTargets.removeValue(forKey:url)
        watches.removeValue(forKey:url)
        clearRecovery(url)
        if let n = notes[url] { n.saved = n.revision }
        disk.async { try? fm.removeItem(at:url) }
    }
}
#endif
