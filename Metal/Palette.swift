#if !BLIND
import AppKit

extension App {
    // Resolve the current menu and first responder only when the palette is opened.
    func availableCommands() -> [NSMenuItem] {
        var items = [NSMenuItem]()
        func scan(_ menu:NSMenu) {
            for item in menu.items where !item.isHidden {
                if let submenu = item.submenu { scan(submenu); continue }
                guard let action = item.action, action != #selector(commandPalette),
                      !(item.target is NSWindow), !item.title.isEmpty,
                      NSApp.target(forAction:action,to:item.target,from:item) != nil else { continue }
                items.append(item)
            }
        }
        if let menuBar { scan(menuBar) }
        return items
    }
    @objc func commandPalette() {
        let picker = Picker()
        picker.host = window
        picker.commands = availableCommands()
        let responder = window.firstResponder
        _ = picker.pick(book.root.url,appearance:window.appearance)
        guard picker.commandResults.indices.contains(picker.table.selectedRow) else { return }
        let item = picker.commandResults[picker.table.selectedRow]
        if let responder { window.makeFirstResponder(responder) }
        if let action = item.action { NSApp.sendAction(action,to:item.target,from:item) }
    }
}

extension Picker {
    func commandCell(_ row:Int,width:CGFloat) -> NSView {
        let item = commandResults[row], h = table.rowHeight
        let cell = Panel(frame:NSRect(x:0,y:0,width:width,height:h))
        let label = NSMutableAttributedString(string:item.title,attributes:[
            .font:NSFont.systemFont(ofSize:14,weight:.medium),.foregroundColor:NSColor.labelColor])
        if let group = item.menu?.title, !group.isEmpty {
            label.append(NSAttributedString(string:"   "+group,attributes:[
                .font:NSFont.systemFont(ofSize:13),.foregroundColor:NSColor.secondaryLabelColor]))
        }
        let title = NSTextField(labelWithAttributedString:label)
        title.lineBreakMode = .byTruncatingTail
        title.frame = NSRect(x:14,y:(h-20)/2,width:width-118,height:20)
        let keys = NSTextField(labelWithString:item.keyEquivalent.isEmpty ? "":Binding(item).display)
        keys.alignment = .right
        keys.textColor = .secondaryLabelColor
        keys.frame = NSRect(x:width-102,y:(h-18)/2,width:86,height:18)
        cell.addSubview(title)
        cell.addSubview(keys)
        return cell
    }
}
#endif
