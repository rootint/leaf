#if !BLIND
import AppKit

extension Editor {
    func editingMenu(at point:NSPoint) -> NSMenu {
        window?.makeFirstResponder(self)
        let pos = characterIndexForInsertion(at:point)
        let r = selectedRange()
        if r.length == 0 || pos < r.location || pos > NSMaxRange(r) { move(to:pos) }
        let menu = NSMenu()
        menu.autoenablesItems = false
        func item(_ name:String,_ selector:Selector,_ enabled:Bool = true) {
            let item = menu.addItem(withTitle:name,action:selector,keyEquivalent:"")
            item.target = self
            item.isEnabled = enabled
        }
        item("Undo",#selector(undo(_:)),undoStack.canUndo)
        item("Redo",#selector(redo(_:)),undoStack.canRedo)
        menu.addItem(.separator())
        item("Cut",#selector(cut(_:)),head != anchor)
        item("Copy",#selector(copy(_:)),head != anchor)
        item("Paste",#selector(paste(_:)))
        item("Select All",#selector(selectAll(_:)))
        menu.addItem(.separator())
        let md = NSMenu(title:"Markdown")
        WritingCommand.fill(md,editor:self)
        menu.addItem(withTitle:"Markdown",action:nil,keyEquivalent:"").submenu = md
        let find = menu.addItem(withTitle:head == anchor ? "Find…":"Find Selection",action:#selector(App.findInNote),keyEquivalent:"")
        find.target = window?.delegate
        return menu
    }
}

final class FileContextMenu:NSMenu, NSMenuDelegate {
    private weak var app:App?
    private let tab:URL?
    private var targetURL:URL?
    init(app:App,url:URL?) {
        self.app = app
        tab = url
        super.init(title:"Note")
        delegate = self
    }
    required init(coder:NSCoder) { fatalError() }
    func menuNeedsUpdate(_ menu:NSMenu) {
        removeAllItems()
        guard let app else { return }
        let tree = app.book.tree
        let entry = tree.clickedRow >= 0 ? tree.item(atRow:tree.clickedRow) as? Entry:nil
        let url = tab ?? entry?.url ?? app.book.root.url
        targetURL = url
        func item(_ title:String,_ action:Selector) {
            let i = addItem(withTitle:title,action:action,keyEquivalent:"")
            i.target = self
        }
        let isRoot = tab == nil && entry == nil
        if let tab {
            item("Close Tab",#selector(closeTab))
            if app.tabCount > 1 { item("Close Other Tabs",#selector(closeOthers)) }
            item(app.pinned.contains(tab) ? "Unpin Tab":"Pin Tab",#selector(togglePin))
        } else {
            if entry?.folder == false { item("Open Note",#selector(openFile)) }
            item("New Note Here",#selector(createNote))
            item("New Folder",#selector(createFolder))
        }
        if !isRoot {
            addItem(.separator())
            item("Rename…",#selector(rename))
            item("Duplicate",#selector(duplicate))
            item("Move to…",#selector(moveItem))
            item("Move to Trash",#selector(trash))
        }
        addItem(.separator())
        item("Reveal in Finder",#selector(reveal))
        item("Copy Path",#selector(copyPath))
    }
    @objc private func togglePin() { if let tab { app?.togglePin(tab) } }
    @objc private func createFolder() {
        guard let url = targetURL else { return }
        app?.createFolder(in:url.hasDirectoryPath ? url:url.deletingLastPathComponent())
    }
    @objc private func rename() { if let url = targetURL { app?.renameItem(url) } }
    @objc private func duplicate() { if let url = targetURL { app?.duplicateItem(url) } }
    @objc private func moveItem() { if let url = targetURL { app?.moveItem(url) } }
    @objc private func trash() { if let url = targetURL { app?.trashItem(url) } }
    @objc private func closeTab() { if let tab { app?.closeTab(tab) } }
    @objc private func closeOthers() {
        guard let app,let tab else { return }
        if app.showingPage || app.active?.url != tab { app.openNote(tab) }
        guard app.active?.url == tab else { return }
        app.pages.removeAll()
        app.drawTabs()
        for url in app.tabs where url != tab && !app.pinned.contains(url) { app.closeTab(url) }
    }
    @objc private func openFile() { if let url = targetURL { app?.openNote(url) } }
    @objc private func createNote() {
        guard let url = targetURL else { return }
        app?.createNoteFile(in:url.hasDirectoryPath ? url:url.deletingLastPathComponent())
    }
    @objc private func reveal() {
        if let url = targetURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
    @objc private func copyPath() {
        if let url = targetURL {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.path,forType:.string)
        }
    }
}
#endif
