#if !BLIND
import AppKit
import UniformTypeIdentifiers

// Files dragged onto a window open as tabs, the same as File > Open.
extension App {
    // The dragged files Leaf can open as notes: Markdown and other plain text.
    // Folders and pictures are left out; a picture dropped on the editor is
    // inserted as an image link by the editor itself.
    static func notes(in board:NSPasteboard) -> [URL] {
        let files = board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL] ?? []
        return files.filter(opensAsNote)
    }
    static func opensAsNote(_ file:URL) -> Bool {
        var folder:ObjCBool = false
        guard fm.fileExists(atPath:file.path,isDirectory:&folder), !folder.boolValue else { return false }
        let ext = file.pathExtension.lowercased()
        if extensions.contains(ext) { return true }
        if ext.isEmpty { return false }
        return UTType(filenameExtension:ext)?.conforms(to:.text) == true
    }
    @discardableResult func openDropped(_ files:[URL]) -> Bool {
        guard !files.isEmpty else { return false }
        for file in files { openNote(file) }
        if !isTesting {
            NSApp.activate(ignoringOtherApps:true)
            window.makeKeyAndOrderFront(nil)
        }
        return true
    }
    // The window forwards drags that no view claims to its delegate.
    @objc func draggingEntered(_ sender:NSDraggingInfo) -> NSDragOperation {
        App.notes(in:sender.draggingPasteboard).isEmpty ? []:.copy
    }
    @objc func draggingUpdated(_ sender:NSDraggingInfo) -> NSDragOperation { draggingEntered(sender) }
    @objc func prepareForDragOperation(_ sender:NSDraggingInfo) -> Bool { true }
    @objc func performDragOperation(_ sender:NSDraggingInfo) -> Bool {
        openDropped(App.notes(in:sender.draggingPasteboard))
    }
}
#endif
