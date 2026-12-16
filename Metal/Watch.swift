#if !BLIND
import AppKit
import CoreServices

// Watches one open file for writes, renames and deletion.
final class FileWatch {
    private let fd:Int32
    private let source:DispatchSourceFileSystemObject
    init?(_ url:URL,_ changed:@escaping ()->Void) {
        fd = open(url.path,O_EVTONLY)
        guard fd >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor:fd,eventMask:[.write,.extend,.delete,.rename,.revoke],queue:.main)
        source.setEventHandler(handler:changed)
        let handle = fd
        source.setCancelHandler { close(handle) }
        source.resume()
    }
    // Where the watched file is now. Follows a rename or a move.
    var path:String? {
        var buffer = [CChar](repeating:0,count:Int(MAXPATHLEN))
        guard fcntl(fd,F_GETPATH,&buffer) == 0 else { return nil }
        return String(cString:buffer)
    }
    deinit { source.cancel() }
}

// Watches the workspace folder so the sidebar follows changes made elsewhere.
final class FolderWatch {
    let url:URL
    private var stream:FSEventStreamRef?
    private let changed:()->Void
    init?(_ url:URL,_ changed:@escaping ()->Void) {
        self.url = url
        self.changed = changed
        var context = FSEventStreamContext(version:0,info:Unmanaged.passUnretained(self).toOpaque(),retain:nil,release:nil,copyDescription:nil)
        let callback:FSEventStreamCallback = { _,info,_,_,_,_ in
            guard let info else { return }
            Unmanaged<FolderWatch>.fromOpaque(info).takeUnretainedValue().changed()
        }
        guard let s = FSEventStreamCreate(nil,callback,&context,[url.path] as CFArray,FSEventStreamEventId(kFSEventStreamEventIdSinceNow),0.4,
                                          FSEventStreamCreateFlags(kFSEventStreamCreateFlagIgnoreSelf)) else { return nil }
        stream = s
        FSEventStreamSetDispatchQueue(s,.main)
        FSEventStreamStart(s)
    }
    deinit {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}

struct RecoveryFile:Codable {
    let path:String, text:String, date:Date
}

extension App {
    // MARK: External changes
    func syncWatches() {
        guard ready, !isTesting else { return }
        for url in watches.keys where !tabs.contains(url) { watches.removeValue(forKey:url) }
        for url in tabs where watches[url] == nil { watch(url) }
        if !workspaceFree && folderWatch?.url != book.root.url {
            folderWatch = FolderWatch(book.root.url) { [weak self] in
                // Other apps created, renamed or removed files. Skip while a menu or sheet is up.
                guard let self else { return }
                guard self.window.attachedSheet == nil, NSApp.modalWindow == nil else { self.book.stale = true; return }
                self.book.refresh()
            }
        }
    }
    private func watch(_ url:URL) {
        watches[url] = FileWatch(url) { [weak self] in
            // Editors often save by replacing the file. Wait for that to finish.
            DispatchQueue.main.asyncAfter(deadline:.now()+0.25) { self?.fileEvent(url) }
        }
    }
    func fileEvent(_ url:URL) {
        guard tabs.contains(url), let old = watches[url] else { return }
        if fm.fileExists(atPath:url.path) {
            // The file may be a new inode after an atomic save. Watch the new one.
            watch(url)
            guard let n = notes[url], n.changedOnDisk() else { return }
            if n !== active { notes.removeValue(forKey:url) }       // reloads when selected
            else if !n.dirty && !pendingChanges && !showingPage { openNote(url,reload:true) }
            // A dirty note keeps its text. The next save reports the conflict.
            return
        }
        if var path = old.path, fm.fileExists(atPath:path), !path.contains("/.Trash/") {
            // The system reports the path with symlinks resolved. Keep the
            // spelling the workspace uses, so the sidebar still matches.
            let root = book.root.url.path, real = book.root.url.resolvingSymlinksInPath().path
            if path.hasPrefix(real+"/") { path = root+path.dropFirst(real.count) }
            if path != url.path {
                retarget(url,URL(fileURLWithPath:path))     // renamed or moved in Finder
                return
            }
        }
        watches.removeValue(forKey:url)
        missing.insert(url)
        if NSApp.isActive { reportMissing() }
    }
    // Tell the user about open notes whose files disappeared.
    func reportMissing() {
        guard !pendingChanges, NSApp.modalWindow == nil else { return }
        for url in missing {
            missing.remove(url)
            guard tabs.contains(url), !fm.fileExists(atPath:url.path) else { continue }
            guard let n = notes[url] else { closeTab(url); continue }
            pendingChanges = true
            let alert = NSAlert()
            alert.messageText = "“\(url.lastPathComponent)” was deleted or moved"
            alert.informativeText = "The file is no longer at \(url.deletingLastPathComponent().path). Keep the note to save it there again, or close the tab."
            alert.addButton(withTitle:"Keep Note")
            alert.addButton(withTitle:"Close Tab")
            let keep = alert.runModal() == .alertFirstButtonReturn
            pendingChanges = false
            if keep {
                n.recreate = true
                book.stale = true
                n.failure = nil
                n.revision += 1
                if n === active { markEdited(true); startSave() }
                else { try? n.flush() }
                syncDirtyMark()
            } else {
                n.saved = n.revision
                clearRecovery(url)
                closeTab(url)
            }
        }
    }

    // MARK: Crash recovery
    static func defaultRecoveryFolder() -> URL {
        let base = fm.urls(for:.applicationSupportDirectory,in:.userDomainMask).first ?? fm.temporaryDirectory
        return base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "Leaf",isDirectory:true).appendingPathComponent("Recovery",isDirectory:true)
    }
    func recoveryFile(_ url:URL) -> URL {
        // Stable across launches, unlike hashValue.
        var hash:UInt64 = 1469598103934665603
        for byte in url.path.utf8 { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
        return recoveryFolder.appendingPathComponent(String(hash,radix:16)+".json")
    }
    // Snapshot unsaved text shortly after typing stops, and at least every
    // three seconds while it continues. Autosave removes the snapshot.
    func scheduleRecovery() {
        guard !isTesting || recoveryFolder.path.contains("LeafCheck-") else { return }
        let now = Date()
        if recoveryDue == nil { recoveryDue = now.addingTimeInterval(3) }
        recoveryTimer?.invalidate()
        let delay = max(0.05,min(0.5,recoveryDue!.timeIntervalSince(now)))
        recoveryTimer = Timer.scheduledTimer(withTimeInterval:delay,repeats:false) { [weak self] _ in self?.writeRecovery() }
    }
    func writeRecovery(wait:Bool = false) {
        recoveryTimer?.invalidate()
        recoveryDue = nil
        guard let n = active, n.dirty, !n.editor.hasMarkedText() else { return }
        let file = recoveryFile(n.url), folder = recoveryFolder
        let record = RecoveryFile(path:n.url.path,text:n.editor.string,date:Date())
        let version = n.revision
        let work = { [weak n] in
            // Skip when a save finished in the meantime.
            guard let n, n.saved < version, let data = try? JSONEncoder().encode(record) else { return }
            try? fm.createDirectory(at:folder,withIntermediateDirectories:true)
            try? data.write(to:file,options:.atomic)
        }
        if wait { disk.sync(execute:work) } else { disk.async(execute:work) }
    }
    func clearRecovery(_ url:URL) {
        let file = recoveryFile(url)
        disk.async { try? fm.removeItem(at:file) }
    }
    func moveRecovery(_ old:URL,_ new:URL) {
        let a = recoveryFile(old), b = recoveryFile(new)
        disk.async {
            guard let data = try? Data(contentsOf:a), let r = try? JSONDecoder().decode(RecoveryFile.self,from:data) else { return }
            if let moved = try? JSONEncoder().encode(RecoveryFile(path:new.path,text:r.text,date:r.date)) { try? moved.write(to:b,options:.atomic) }
            try? fm.removeItem(at:a)
        }
    }
    // Snapshots that differ from the file on disk, oldest first.
    func pendingRecoveries() -> [(file:URL,note:URL,text:String,date:Date)] {
        disk.sync {}
        let files = (try? fm.contentsOfDirectory(at:recoveryFolder,includingPropertiesForKeys:nil)) ?? []
        var result = [(file:URL,note:URL,text:String,date:Date)]()
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf:file), let r = try? JSONDecoder().decode(RecoveryFile.self,from:data) else {
                try? fm.removeItem(at:file)
                continue
            }
            let note = URL(fileURLWithPath:r.path).standardizedFileURL
            var current = try? String(contentsOf:note,encoding:.utf8)
            if current?.hasPrefix("\u{feff}") == true { current?.removeFirst() }
            if current == r.text { try? fm.removeItem(at:file); continue }
            result.append((file,note,r.text,r.date))
        }
        return result.sorted { $0.date < $1.date }
    }
    // Put recovered text back into its note as an ordinary undoable edit.
    @discardableResult func recover(_ note:URL,_ text:String) -> Bool {
        if !fm.fileExists(atPath:note.path) {
            do {
                try fm.createDirectory(at:note.deletingLastPathComponent(),withIntermediateDirectories:true)
                try text.write(to:note,atomically:true,encoding:.utf8)
            } catch { showError(error); return false }
            book.stale = true
            openNote(note)
            return active?.url == note
        }
        openNote(note)
        guard let n = active, n.url == note else { return false }
        n.editor.write(text,over:NSRange(location:0,length:n.editor.buffer.count))
        n.editor.move(to:0)
        return true
    }
    func offerRecovery() {
        let found = pendingRecoveries()
        guard !found.isEmpty else { return }
        let format = DateFormatter()
        format.dateStyle = .medium
        format.timeStyle = .short
        for item in found {
            pendingChanges = true
            let alert = NSAlert()
            alert.messageText = "Recover unsaved changes to “\(item.note.lastPathComponent)”?"
            alert.informativeText = "Leaf quit before saving edits made on \(format.string(from:item.date)). Recovering replaces the note's text, and you can undo it."
            alert.addButton(withTitle:"Recover")
            alert.addButton(withTitle:"Discard")
            alert.window.appearance = window.appearance
            let choice = alert.runModal()
            pendingChanges = false
            if choice != .alertFirstButtonReturn || recover(item.note,item.text) { try? fm.removeItem(at:item.file) }
        }
    }
}
#endif
