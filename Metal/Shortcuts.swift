#if !BLIND
import AppKit

struct Binding:Codable,Equatable {
    let key:String
    let mask:UInt
    init(_ key:String,_ flags:NSEvent.ModifierFlags) {
        self.key = key
        mask = flags.rawValue
    }
    init(_ item:NSMenuItem) { self.init(item.keyEquivalent,item.keyEquivalentModifierMask) }
    var flags:NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue:mask) }
    var display:String {
        if key.isEmpty { return "Unassigned" }
        var result = ""
        for (f,label) in [(NSEvent.ModifierFlags.control,"⌃"),(.option,"⌥"),(.shift,"⇧"),(.command,"⌘")] {
            if flags.contains(f) { result += label }
        }
        let named = ["\r":"↩","\u{F700}":"↑","\u{F701}":"↓","\u{F702}":"←","\u{F703}":"→"]
        return result + (named[key] ?? key.uppercased())
    }
    func assign(_ item:NSMenuItem) {
        item.keyEquivalent = key
        item.keyEquivalentModifierMask = flags
    }
}

final class Shortcuts:NSObject {
    private var items = [NSMenuItem]()
    private var defaults = [Binding]()
    private let key = "shortcuts.v1"
    private(set) var names = [String]()
    var count:Int { items.count }
    func group(_ i:Int) -> String { items[i].menu?.title ?? "" }
    func label(_ i:Int) -> String { Binding(items[i]).display }
    func customized(_ i:Int) -> Bool { Binding(items[i]) != defaults[i] }
    func assigned(_ i:Int) -> Bool { !items[i].keyEquivalent.isEmpty }
    private var menuItems = [NSMenuItem]()
    private var windowCommands = [NSMenuItem]()
    func route(to app:App) {
        for item in windowCommands { item.target = app }
    }
    func install(_ bar:NSMenu) {
        func collect(_ menu:NSMenu) {
            for item in menu.items {
                if let sub = item.submenu { collect(sub) }
                else if item.action != nil { menuItems.append(item) }
            }
        }
        collect(bar)
        windowCommands = menuItems.filter { $0.target is App }
        items = menuItems.filter { !$0.keyEquivalent.isEmpty && $0.title != "Quit Leaf" && $0.title != "Hide Leaf" && $0.title != "Keyboard Shortcuts…" }
        names = items.map { $0.title }
        defaults = items.map { Binding($0) }
        if let data = UserDefaults.standard.data(forKey:key),
           let saved = try? JSONDecoder().decode([String:Binding].self,from:data) {
            for item in items { saved[item.title]?.assign(item) }
        }
    }
    private func persist() {
        var saved = [String:Binding]()
        for i in items.indices where customized(i) { saved[names[i]] = Binding(items[i]) }
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data,forKey:key)
        }
    }
    func clear(_ index:Int) { Binding("",[]).assign(items[index]); persist() }
    func reset(_ index:Int) -> String? { assign(defaults[index],to:index) }
    func resetAll() {
        for i in items.indices { defaults[i].assign(items[i]) }
        persist()
    }
    func record(_ event:NSEvent,at index:Int) -> String? {
        let flags = event.modifierFlags.intersection([.command,.option,.control,.shift])
        guard flags.contains(.command) || flags.contains(.control) else { return "Include Command or Control." }
        // The active input source may be Cyrillic while Command shortcuts
        // still use a Latin layout. Record the same key AppKit dispatches.
        var value = event.characters(byApplyingModifiers:.command)?.lowercased() ?? ""
        if value.utf8.count != 1 {
            let keys:[UInt16:String] = [
                0:"a",1:"s",2:"d",3:"f",4:"h",5:"g",6:"z",7:"x",8:"c",9:"v",11:"b",
                12:"q",13:"w",14:"e",15:"r",16:"y",17:"t",24:"=",27:"-",30:"]",
                31:"o",32:"u",33:"[",34:"i",35:"p",37:"l",38:"j",39:"'",40:"k",
                41:";",42:"\\",43:",",44:"/",45:"n",46:"m",47:"."
            ]
            value = keys[event.keyCode] ?? value
        }
        guard value.utf16.count == 1 else { return "Choose a single key with Command or Control." }
        if event.keyCode == 48 && flags.contains(.control) { return "Control-Tab switches tabs." }
        if [48,49,51,53,117].contains(event.keyCode) { return "Choose a letter, number or symbol." }
        return assign(Binding(value,flags),to:index)
    }
    private func assign(_ input:Binding,to index:Int) -> String? {
        let conflict = items.indices.first { $0 != index && Binding(items[$0]) == input }
        let fixed = menuItems.first { !items.contains($0) && Binding($0) == input }
        if conflict != nil || fixed != nil || input == Binding("k",.command) {
            let name = conflict.map { names[$0] } ?? fixed?.title ?? "the ⌘K chord"
            return input.display+" is already used by "+name
        }
        input.assign(items[index])
        persist()
        return nil
    }
    func updateTips(_ app:App) {
        func label(_ name:String,_ action:Selector) -> String {
            guard let item = items.first(where:{ $0.action == action }),!item.keyEquivalent.isEmpty else { return name }
            return name+"  "+Binding(item).display
        }
        for button in app.actions {
            guard let tip = button.toolTip,let action = button.action else { continue }
            let updated = label(tip.components(separatedBy:"  ")[0],action)
            button.toolTip = updated
            button.setAccessibilityLabel(updated)
        }
        app.modes.setToolTip(label("Read",#selector(App.togglePreview)),forSegment:1)
        app.modes.setToolTip(label("Split preview",#selector(App.toggleSplit)),forSegment:2)
        app.empty.stringValue = [
            label("New note",#selector(App.newNote)),
            label("Open file",#selector(App.openFile)),
            label("Open folder",#selector(App.openFolder))
        ].joined(separator:"          ")
    }
}
extension App {
    @objc func editShortcuts() { showPage(.shortcuts) }
}
#endif
