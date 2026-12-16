#if !BLIND
import AppKit

enum PreferenceTab:String,Codable {
    case settings, shortcuts
    var title:String { self == .settings ? "Settings":"Keyboard Shortcuts" }
    var symbol:String { self == .settings ? "gearshape":"keyboard" }
}

private final class OptionRow:Panel {
    let title:NSTextField, detail:NSTextField, control:NSControl
    let section:String
    var clear:NSButton?, reset:NSButton?
    var shortcuts:Bool { clear != nil }
    var filterText:String = ""
    var rowHeight:CGFloat { shortcuts ? 44:66 }
    init(_ section:String,_ name:String,_ info:String,_ control:NSControl) {
        self.section = section
        title = NSTextField(labelWithString:name)
        detail = NSTextField(labelWithString:info)
        self.control = control
        super.init(frame:.zero)
        title.font = .systemFont(ofSize:13,weight:.medium)
        detail.font = .systemFont(ofSize:12)
        for label in [title,detail] {
            label.lineBreakMode = .byTruncatingTail
            addSubview(label)
        }
        control.setAccessibilityLabel(name)
        addSubview(control)
        filterText = [section,name,info].joined(separator:" ")
    }
    required init?(coder:NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        let w = bounds.width
        if shortcuts {
            title.frame = NSRect(x:0,y:13,width:max(60,w-224),height:19)
            control.frame = NSRect(x:w-218,y:8,width:148,height:28)
            clear?.frame = NSRect(x:w-63,y:10,width:28,height:24)
            reset?.frame = NSRect(x:w-30,y:10,width:28,height:24)
            detail.isHidden = true
        } else {
            let size = control is NSPopUpButton ? min(244,w*0.42):control is Toggle ? 40.0:82.0
            let textWidth = max(60,w-size-18)
            title.frame = NSRect(x:0,y:13,width:textWidth,height:19)
            detail.frame = NSRect(x:0,y:34,width:textWidth,height:18)
            control.frame = NSRect(x:w-size,y:20,width:size,height:26)
        }
    }
}

final class PreferencePage:Panel, NSSearchFieldDelegate {
    unowned let app:App
    let tab:PreferenceTab
    private let title = NSTextField(labelWithString:"")
    private let search = NSSearchField()
    private let other = NSButton()
    private let resetAll = NSButton()
    private let message = NSTextField(labelWithString:"")
    private let scroll = NSScrollView()
    private let list = Panel()
    private let noResults = NSTextField(labelWithString:"No matching settings")
    private var rows = [OptionRow]()
    private var headers = [String:NSTextField]()
    private var recording:Int?
    private var confirmReset = false
    private let family = NSPopUpButton(), weight = NSPopUpButton(), theme = NSPopUpButton()
    private let size = NSTextField(), spacing = NSTextField(), columns = NSTextField(), dim = NSTextField()
#if DESIGN
    private let horizontalTabs = Toggle()
    private let pill = Toggle(), pillItems = PillItem.allCases.map { (item:$0,toggle:Toggle()) }
#endif
    private let recentTabs = Toggle()
    private let autosave = Toggle(), saveOnBlur = Toggle(), saveDelay = NSTextField()
    private let typewriter = Toggle()
#if DESIGN
    private let limitWidth = Toggle()
#endif
    private let ligatures = Toggle(), numbers = Toggle(), sync = Toggle(), display = Toggle(), anyCase = Toggle(), glide = Toggle()
    private var faces:FaceMenu?
    private var style:Style { app.style }

    init(_ app:App,_ tab:PreferenceTab) {
        self.app = app
        self.tab = tab
        super.init(frame:.zero)
        title.stringValue = tab.title
        title.font = .systemFont(ofSize:24,weight:.semibold)
        let next:PreferenceTab = tab == .settings ? .shortcuts:.settings
        other.title = next.title
        other.image = NSImage(systemSymbolName:next.symbol,accessibilityDescription:nil)
        other.imagePosition = .imageLeading
        other.imageHugsTitle = true
        other.isBordered = false
        other.font = .systemFont(ofSize:13,weight:.medium)
        other.target = self
        other.action = #selector(switchPage)
        search.placeholderString = tab == .settings ? "Search settings":"Search commands or shortcuts"
        search.setAccessibilityLabel(search.placeholderString)
        search.controlSize = .large
        search.delegate = self
        search.sendsSearchStringImmediately = true
        resetAll.title = "Reset All"
        resetAll.target = self
        resetAll.action = #selector(resetBindings)
        resetAll.bezelStyle = .rounded
        resetAll.isHidden = tab != .shortcuts
        message.font = .systemFont(ofSize:12)
        message.lineBreakMode = .byTruncatingTail
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.documentView = list
        for v in [title,other,search,resetAll,message,scroll] as [NSView] { addSubview(v) }
        list.addSubview(noResults)
        if tab == .settings { buildSettings() }
        else { buildBindings() }
        updateValues()
    }
    required init?(coder:NSCoder) { fatalError() }

    @objc private func switchPage() { app.showPage(tab == .settings ? .shortcuts:.settings) }
    func focusSearch() {
        cancelRecording()
        window?.makeFirstResponder(search)
        search.selectText(nil)
    }
    func leave() {
        cancelRecording()
        window?.makeFirstResponder(nil)
        // Hidden, not removed: a removed page loses what it has drawn and
        // has to draw every row again the next time it is shown.
        isHidden = true
    }
    private func add(_ section:String,_ name:String,_ info:String,_ control:NSControl) {
        if headers[section] == nil {
            let header = NSTextField(labelWithString:section)
            header.font = .systemFont(ofSize:15,weight:.semibold)
            list.addSubview(header)
            headers[section] = header
        }
        let row = OptionRow(section,name,info,control)
        rows.append(row)
        list.addSubview(row)
    }
    private func buildSettings() {
        family.addItems(withTitles:FontList.names)
        faces = FaceMenu(weight,current:style.font)
        theme.addItems(withTitles:Style.themes)
        add("Appearance","Color theme","Editor, sidebar and Markdown colors",theme)
        add("Appearance","Line numbers","Show the line number gutter",numbers)
#if DESIGN
        add("Appearance","Horizontal tabs","Show tabs at the top and keep the sidebar for files",horizontalTabs)
        add("Status pill","Show status pill","A small readout at the bottom right of the note. Hidden in focus mode",pill)
        for (item,toggle) in pillItems { add("Status pill",item.title,item.detail,toggle) }
#endif
        add("Navigation","Control-Tab in recent order","Ctrl+Tab returns to the previous tab. Hold Ctrl to keep cycling.",recentTabs)
        add("Typography","Editor font","Choose an installed font family",family)
        add("Typography","Font weight","Available weights for this family",weight)
        add("Typography","Font size","Text size in points, from 12 to 36",size)
        add("Typography","Line height","Multiple of the font height, from 1 to 2.5",spacing)
        add("Typography","Font ligatures","Combine supported character pairs",ligatures)
        add("Writing","Typewriter mode","Keep the current line centered vertically as you type",typewriter)
#if DESIGN
        add("Writing","Limit line width","Keep lines within the focus width and centre the text outside focus mode",limitWidth)
#endif
        add("Writing","Focus width","Writing column in characters, from 32 to 140",columns)
        add("Writing","Scroll preview with editor","Follow the source in split view",sync)
        add("Writing","Focus dimming","Percent to dim other paragraphs in focus mode, 0 to 90. 0 is off",dim)
        add("Writing","Blinking caret","Fade the caret in and out while idle",glide)
        add("Writing","Select next occurrence ignores case","⌘D also matches other capitalisation",anyCase)
        add("Saving","Autosave","Save changes when typing pauses. Off keeps them until ⌘S, or until you switch notes or quit",autosave)
        add("Saving","Autosave delay","Seconds after the last keystroke, from 0.5 to 60",saveDelay)
        add("Saving","Save when Leaf loses focus","Save the note when you switch to another app or window",saveOnBlur)
        add("Rendering","Sync Metal to display","Disable to allow tearing",display)
        for row in rows {
            row.control.target = self
            row.control.action = #selector(settingChanged(_:))
        }
        for f in [size,spacing,columns,dim,saveDelay] {
            f.alignment = .right
            f.delegate = self
            f.usesSingleLineMode = true
            f.bezelStyle = .roundedBezel
            (f.cell as? NSTextFieldCell)?.sendsActionOnEndEditing = true
        }
    }
    @objc private func settingChanged(_ sender:NSControl) {
#if DESIGN
        if sender === horizontalTabs {
            app.design.horizontalTabs = horizontalTabs.state == .on
            app.dict.set(app.design.horizontalTabs,forKey:"horizontalTabs")
            app.drawTabs()
            return
        }
        if sender === pill { app.setPill(on:pill.state == .on); return }
        if let row = pillItems.first(where:{ $0.toggle === sender }) { app.setPill(row.item,row.toggle.state == .on); return }
#endif
        if sender === autosave {
            app.dict.set(autosave.state != .on,forKey:"noAutosave")
            if app.autosaveOn, app.active?.dirty == true { app.startSave() }
            return
        }
        if sender === saveOnBlur { app.dict.set(saveOnBlur.state != .on,forKey:"noSaveOnBlur"); return }
        if sender === saveDelay {
            let text = saveDelay.stringValue.trimmingCharacters(in:.whitespaces).replacingOccurrences(of:",",with:".")
            if let seconds = Double(text), seconds.isFinite { app.dict.set(min(60,max(0.5,seconds)),forKey:"autosaveDelay") }
            else { NSSound.beep() }
            updateValues()
            return
        }
#if DESIGN
        if sender === limitWidth {
            app.dict.set(limitWidth.state != .on,forKey:"wideLines")
            app.arrangeDesign()
            return
        }
#endif
        if sender === recentTabs {
            app.finishTabCycle()
            app.recentControlTab = recentTabs.state == .on
            app.dict.set(app.recentControlTab,forKey:"recentControlTab")
            return
        }
        if sender === family {
            app.style.family = family.titleOfSelectedItem ?? style.family
            faces?.load(app.style.family)
            app.style.face = weight.titleOfSelectedItem ?? ""
        } else if sender === weight {
            faces?.faceChanged()
            app.style.face = weight.titleOfSelectedItem ?? ""
        } else if sender === theme { app.style.theme = max(0,theme.indexOfSelectedItem) }
        else if sender === numbers { app.style.lineNumbers = numbers.state == .on }
        else if sender === ligatures { app.style.ligatures = ligatures.state == .on }
        else if sender === typewriter { app.style.typewriter = typewriter.state == .on }
        else if sender === sync { app.style.sync = sync.state == .on }
        else if sender === anyCase { app.style.ignoreCase = anyCase.state == .on }
        else if sender === glide { app.style.smoothCaret = glide.state == .on }
        else if sender === display,let item = app.displaySyncItem {
            if display.state != item.state { app.toggleMetalSync(item) }
            return
        } else if let field = sender as? NSTextField {
            guard let val = Double(field.stringValue.trimmingCharacters(in:.whitespaces).replacingOccurrences(of:",",with:".")),
                  val.isFinite else { NSSound.beep(); updateValues(); return }
            if field === size { app.style.size = CGFloat(val.rounded()).clamped(12...36) }
            if field === columns { app.style.columns = Int(min(140,max(32,val.rounded()))) }
            if field === dim { app.style.focusDim = Int(min(90,max(0,val.rounded()))) }
            if field === spacing { app.style.lineHeight = CGFloat(val).clamped(1...2.5) }
        }
        app.lineNumbersItem?.state = style.lineNumbers ? .on:.off
        app.applyStyle()
    }
    private func buildBindings() {
        let model = app.shortcuts
        noResults.stringValue = "No matching commands"
        for i in 0..<model.count {
            let b = NSButton(title:"",target:self,action:#selector(beginRecording(_:)))
            b.bezelStyle = .rounded
            b.tag = i
            b.font = .systemFont(ofSize:13,weight:.medium)
            b.toolTip = "Record a shortcut"
            let name = model.names[i]
            add(model.group(i),name,"",b)
            let row = rows[i]
            func icon(_ symbol:String,_ label:String,_ selector:Selector) -> NSButton {
                let button = NSButton(image:NSImage(systemSymbolName:symbol,accessibilityDescription:label+" "+name)!,target:self,action:selector)
                button.tag = i
                button.isBordered = false
                button.toolTip = label+" shortcut"
                button.setAccessibilityLabel(label+" "+name)
                row.addSubview(button)
                return button
            }
            row.clear = icon("xmark","Clear",#selector(clearBinding(_:)))
            row.reset = icon("arrow.counterclockwise","Reset",#selector(resetBinding(_:)))
        }
    }
    // A closed page is kept and shown again, so start it from a clean state.
    func reopen() {
        search.stringValue = ""
        scroll.contentView.scroll(to:.zero)
        needsLayout = true
    }
    func updateValues() {
#if DESIGN
        // The sheet behind the page already has the editor's colour and rounded
        // corners, so the page itself is clear and needs no corner mask.
        fill(.clear)
#else
        fill(style.bg)
#endif
        for row in rows {
            (row.control as? Toggle)?.setColors(on:style.accent,off:style.fg.withAlphaComponent(0.16),
                knobOn:style.bg,knobOff:style.fg.withAlphaComponent(0.8))
        }
        title.textColor = style.fg
        noResults.textColor = style.dim
        other.contentTintColor = style.accent
        for h in headers.values { h.textColor = style.accent }
        for row in rows {
            row.title.textColor = style.fg
            row.detail.textColor = style.dim
        }
        if tab == .settings {
            family.selectItem(withTitle:style.font.familyName ?? style.family)
            faces?.load(family.titleOfSelectedItem ?? style.family,select:style.font.fontName)
            size.stringValue = String(Int(style.size))
            spacing.stringValue = String(format:"%.2f",style.lineHeight)
            columns.stringValue = String(style.columns)
            dim.stringValue = String(style.focusDim)
            theme.selectItem(at:style.theme)
            recentTabs.state = app.recentControlTab ? .on:.off
            autosave.state = app.autosaveOn ? .on:.off
            saveOnBlur.state = app.saveOnBlur ? .on:.off
            saveDelay.stringValue = String(format:"%g",app.autosaveDelay)
            numbers.state = style.lineNumbers ? .on:.off
#if DESIGN
            horizontalTabs.state = app.design.horizontalTabs ? .on:.off
            pill.state = app.design.pill.on ? .on:.off
            for (item,toggle) in pillItems { toggle.state = app.design.pill.items.contains(item) ? .on:.off }
#endif
            ligatures.state = style.ligatures ? .on:.off
            anyCase.state = style.ignoreCase ? .on:.off
            typewriter.state = style.typewriter ? .on:.off
#if DESIGN
            limitWidth.state = app.limitWidth ? .on:.off
#endif
            glide.state = style.smoothCaret ? .on:.off
            sync.state = style.sync ? .on:.off
            display.state = app.dict.bool(forKey:"unsyncedMetal") ? .off:.on
        } else { updateBindings() }
        needsLayout = true
    }
    private func updateBindings(_ error:String? = nil) {
        let model = app.shortcuts
        for (i,row) in rows.enumerated() {
            let active = recording == i
            let key = model.label(i)
            row.filterText = [row.section,row.title.stringValue,key,model.customized(i) ? "modified":""].joined(separator:" ")
            let button = row.control as! NSButton
            button.title = active ? "Press keys…":key
            button.bezelColor = active ? style.accent:nil
            row.title.textColor = model.customized(i) ? style.accent:style.fg
            row.clear?.isEnabled = model.assigned(i)
            row.reset?.isEnabled = model.customized(i)
        }
        resetAll.title = confirmReset ? "Confirm Reset":"Reset All"
        resetAll.isEnabled = rows.indices.contains(where:{ model.customized($0) })
        message.textColor = error != nil ? .systemOrange:style.dim
        message.stringValue = error ?? (recording != nil ? "Press a shortcut with ⌘ or ⌃. Escape cancels.":confirmReset ? "Restore every shortcut to its default?":"Click a shortcut to change it. Changes save automatically.")
        message.toolTip = message.stringValue
        needsLayout = true
    }
    @objc private func beginRecording(_ b:NSButton) {
        window?.makeFirstResponder(self)
        confirmReset = false
        recording = recording == b.tag ? nil:b.tag
        updateBindings()
    }
    override var acceptsFirstResponder:Bool { true }
    override func resignFirstResponder() -> Bool { cancelRecording(); return true }
    func cancelRecording() {
        if recording != nil || confirmReset {
            recording = nil
            confirmReset = false
            updateBindings()
        }
    }
    private func saved() {
        recording = nil
        confirmReset = false
        app.shortcuts.updateTips(app)
        updateBindings()
    }
    func handle(_ event:NSEvent) -> Bool {
        guard let i = recording else { return false }
        if event.keyCode == 53 { cancelRecording(); return true }
        if let problem = app.shortcuts.record(event,at:i) { updateBindings(problem) }
        else { saved() }
        return true
    }
    @objc private func clearBinding(_ sender:NSButton) {
        app.shortcuts.clear(sender.tag)
        saved()
    }
    @objc private func resetBinding(_ sender:NSButton) {
        cancelRecording()
        if let error = app.shortcuts.reset(sender.tag) { updateBindings(error) }
        else { saved() }
    }
    @objc private func resetBindings() {
        if confirmReset { app.shortcuts.resetAll(); saved() }
        else { recording = nil; confirmReset = true; updateBindings() }
    }
    func controlTextDidChange(_ obj:Notification) {
        guard obj.object as? NSSearchField === search else { return }
        cancelRecording()
        scroll.contentView.scroll(to:.zero)
        needsLayout = true
    }
    override func layout() {
        super.layout()
        let padding = max(22,(bounds.width-800)/2)
        let w = max(320,bounds.width-2*padding), keys = tab == .shortcuts
        let linkWidth:CGFloat = keys ? 100:180
        title.frame = NSRect(x:padding,y:24,width:w-linkWidth,height:34)
        other.frame = NSRect(x:padding+w-linkWidth,y:26,width:linkWidth,height:29)
        search.frame = NSRect(x:padding,y:72,width:w,height:32)
        message.isHidden = !keys
        message.frame = NSRect(x:padding+3,y:119,width:w-128,height:20)
        resetAll.frame = NSRect(x:padding+w-122,y:112,width:122,height:29)
        let y0:CGFloat = keys ? 148:114
        scroll.frame = NSRect(x:padding,y:y0,width:w,height:max(0,bounds.height-y0-10))
        let width = max(300,scroll.contentSize.width-14)
        let terms = search.stringValue.lowercased().split(whereSeparator:{ $0.isWhitespace })
        for h in headers.values { h.isHidden = true }
        var y:CGFloat = 0
        for row in rows {
            row.isHidden = !terms.allSatisfy { row.filterText.localizedCaseInsensitiveContains(String($0)) }
            guard !row.isHidden else { continue }
            if let h = headers[row.section], h.isHidden {
                h.isHidden = false
                h.frame = NSRect(x:0,y:y+14,width:width,height:21)
                y += 42
            }
            row.frame = NSRect(x:0,y:y,width:width,height:row.rowHeight)
            y += row.rowHeight
        }
        noResults.isHidden = y > 0
        noResults.frame = NSRect(x:0,y:20,width:width,height:25)
        list.frame = NSRect(x:0,y:0,width:width,height:max(y+24,scroll.contentSize.height))
    }
}
#endif
