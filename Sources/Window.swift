import AppKit

class Panel: NSView {
    override var isFlipped: Bool { true }
    func fill(_ color:NSColor) { wantsLayer = true; layer?.backgroundColor = color.cgColor }
}
final class Canvas: Panel {
    var redraw:(()->Void)?
    override func layout() { super.layout(); redraw?() }
}
final class Grip: Panel {
    var drag:((CGFloat)->Void)?
    override func resetCursorRects() { addCursorRect(bounds,cursor:.resizeLeftRight) }
    override func mouseDragged(with event:NSEvent) { drag?(event.locationInWindow.x) }
    override func draw(_ dirtyRect:NSRect) {
        NSColor.separatorColor.setFill()
        NSRect(x:floor(bounds.midX),y:0,width:1,height:bounds.height).fill()
    }
}
enum Mode: Int { case write, read, split }

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextViewDelegate, NSTextStorageDelegate {
    var style = Style()
    var window:NSWindow!
    var book:Explorer!
    var active:Note?
    var notes = [URL:Note]()
    var tabs = [URL]()
    var recency = [URL]()
#if METAL_EDITOR && !BLIND
    var recentControlTab = Style.defaults.bool(forKey:"recentControlTab")
    var tabHistory = [TabID]()
    var cyclingTabs = false
    var positions = [URL:TabPosition]()
    var closedTabs = [TabPosition]()
    var pendingPreviewY:CGFloat?
    lazy var findBar = NoteFindBar(self)
    var shortcuts = Shortcuts()
    var displaySyncItem:NSMenuItem?
    var pages = [PreferencePage]()
    var currentPage:PreferencePage?
    var closedPages = [PreferenceTab:PreferencePage]()
    var restoredPages = [PreferenceTab]()
    var restoredPage:PreferenceTab?
#if METAL_EDITOR && !BLIND
    var pinned = Set<URL>()
    var watches = [URL:FileWatch]()
    var folderWatch:FolderWatch?
    var missing = Set<URL>()
    var recoveryTimer:Timer?
    var recoveryDue:Date?
    var discard:(URL) throws->Void = { try fm.trashItem(at:$0,resultingItemURL:nil) }
    lazy var recoveryFolder:URL = App.defaultRecoveryFolder()
    lazy var draftsFolder:URL = App.defaultRecoveryFolder().deletingLastPathComponent().appendingPathComponent("Drafts",isDirectory:true)
    var draftTargets = [URL:URL]()
#endif
    var showingPage:Bool { currentPage != nil }
#if DESIGN
    let design = DesignParts()
#if EXPERIMENT
    let lab = ExperimentParts()
#endif
#endif
#else
    var showingPage:Bool { false }
#endif
    var mode:Mode = .write
    var focus = false
    var hiddenSide = Style.defaults.bool(forKey:"sideHidden")
    var focusVisible:Bool { focus && !showingPage }
    var showSide:Bool { !workspaceFree && !focusVisible && !hiddenSide }
    var previewing:Bool { !focus && mode != .write && active != nil }
    var ratio:CGFloat = 0.5
    let canvas = Canvas(), sidebar = Panel(), top = Panel(), rule = Panel(), divider = Grip(), sideRule = Panel()
    let folderTitle = NSTextField(labelWithString:"")
    let empty = NSTextField(labelWithString:"")
    let tabsView = Panel()
#if DESIGN
    let tabsScroll = DesignTabScroll()
#else
    let tabsScroll = NSScrollView()
#endif
    let modes = NSSegmentedControl()
#if BLIND
    let trials = NSSegmentedControl()
    let trialLabel = NSTextField(labelWithString:"TEST")
    let trialBadge = NSTextField(labelWithString:"")
    var badgeTimer:Timer?
#endif
    var actions = [NSButton]()
    var reader:NSTextView?
    var preview:NSScrollView?
    var previewDelay:Timer?, saveDelay:Timer?, periodic:Timer?
    // Tabs currently drawn with the unsaved mark, and how to switch each mark.
    var dirtyShown = Set<URL>()
    var tabMarkers = [URL:(Bool)->Void]()
    var previewBlocks:[PreviewBlock]?
    var previewHasTables = false
    var generation = 0 {
        didSet { previewBlocks = nil; previewHasTables = false }
    }
    var lineNumbersItem:NSMenuItem?
    var rendering = false, rerender = false
    var renderStarted = Date.distantPast
    let previewQueue = DispatchQueue(label:"leaf.markdown",qos:.utility)
    lazy var renderer = Renderer()
    var openRequest:URL?
    var ready = false
    var secondary = false, workspaceFree = false
#if METAL_EDITOR && !BLIND
    static var controllers = [App]()
    var menuBar:NSMenu?
    static weak var menuOwner:App?
#endif
    var isTesting = CommandLine.arguments.contains("--self-test") || Bundle.main.bundleIdentifier?.hasSuffix("Checks") == true
    var lastWidth:CGFloat = 0
    var keys:Any?
    var chord = false
    let dict = Style.defaults
    var pendingChanges = false
    // Shows a question and returns the answer. The checks answer it themselves.
    var ask:(NSAlert)->NSApplication.ModalResponse = { $0.runModal() }
    func applicationDidFinishLaunching(_ notification:Notification) { startWindow() }
    func startWindow() {
        dict.register(defaults:["size":16,"spacing":5,"columns":76])
        style = Style()
#if BLIND
        _ = Painter.shared
        let home = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Trial Notes",isDirectory:true)
#elseif METAL_EDITOR
        let home = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Metal Notes",isDirectory:true)
#else
        let home = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Notes",isDirectory:true)
#endif
        var folder = home
#if METAL_EDITOR
        if isTesting && !secondary {
            folder = fm.temporaryDirectory.appendingPathComponent("LeafCheck-"+UUID().uuidString,isDirectory:true)
            try! fm.createDirectory(at:folder,withIntermediateDirectories:true)
#if BLIND
            try! "A test paragraph.\n\n# Next line\n".write(to:folder.appendingPathComponent("Typing.md"),atomically:true,encoding:.utf8)
#else
            try! "# Metal input test\n\nStart here.   **Highlight**   =>   !=   ->\n".write(to:folder.appendingPathComponent("Typing.md"),atomically:true,encoding:.utf8)
#endif
        }
#endif
        if !workspaceFree, !isTesting, let saved = dict.string(forKey:"folder"), fm.fileExists(atPath:saved) {
            folder = URL(fileURLWithPath:saved,isDirectory:true)
        }
#if METAL_EDITOR && !BLIND
        // A standalone copy has no sample workspace beside the app. Use the
        // existing folderless mode so drafts never depend on the install path.
        if !workspaceFree && !fm.fileExists(atPath:folder.path) { workspaceFree = true }
#endif
        if workspaceFree { folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true) }
        book = Explorer(folder)
        book.choose = { [weak self] url in self?.openNote(url) }
        if !secondary { menus() }
        window = NSWindow(contentRect:NSRect(x:0,y:0,width:1120,height:760),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        window.titleVisibility = .hidden
#if DESIGN
        window.styleMask.insert(.fullSizeContentView)
#endif
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.delegate = self
#if METAL_EDITOR && !BLIND
        window.registerForDraggedTypes([.fileURL])
#endif
        window.minSize = NSSize(width:680,height:400)
        window.contentView = canvas
        window.center()
        if !isTesting && !secondary { window.setFrameAutosaveName("LeafMain") }
        buildUI()
        let last = secondary ? nil:dict.string(forKey:"last").map{URL(fileURLWithPath:$0)}
        var initial = openRequest ?? (isTesting ? nil:last.flatMap{fm.fileExists(atPath:$0.path) ? $0:nil})
        if initial == nil && !workspaceFree { initial = book.root.children().first(where:{!$0.folder})?.url }
#if METAL_EDITOR && !BLIND
        App.controllers.append(self)
        if !isTesting && !secondary, let data = dict.data(forKey:WorkspaceSession.key) {
            let selected = loadSession(data)
            initial = openRequest ?? selected ?? (tabs.isEmpty && last != nil ? initial:nil)
            if let url = openRequest, !tabs.contains(url.standardizedFileURL) { mode = .write; focus = false }
        }
        if !isTesting && !secondary, let first = adoptDrafts().first, initial == nil || tabs.isEmpty { initial = first }
#endif
        ready = true
#if METAL_EDITOR && !BLIND
        if workspaceFree && initial == nil && tabs.isEmpty && restoredPages.isEmpty { newDraft() }
        if !secondary { FontList.warm() }
#endif
        if let initial { openNote(initial) }
        if active == nil { refresh() }
#if METAL_EDITOR && !BLIND
        restorePages()
        if !isTesting && !secondary { DispatchQueue.main.async { [weak self] in self?.offerRecovery() } }
#endif
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        takeFocus()
#if METAL_EDITOR
        if isTesting && !secondary { DispatchQueue.main.asyncAfter(deadline:.now()+4) { self.test() } }
#else
        if isTesting { DispatchQueue.main.asyncAfter(deadline:.now()+3) { self.test() } }
#endif
    }
    func application(_ sender:NSApplication, openFile filename:String) -> Bool {
        let url = URL(fileURLWithPath:filename)
#if METAL_EDITOR && !BLIND
        if let app = NSApp.mainWindow?.delegate as? App ?? App.controllers.last { app.openNote(url); return true }
#endif
        if ready { openNote(url) } else { openRequest = url }
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
#if METAL_EDITOR && !BLIND
    func applicationDidResignActive(_ notification:Notification) {
        for app in App.controllers { app.prewarmSettings() }
    }
#endif
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
#if METAL_EDITOR && !BLIND
        for app in App.controllers where !app.finishSession(quitting:true) { return .terminateCancel }
        return .terminateNow
#else
        return finishSession() ? .terminateNow:.terminateCancel
#endif
    }
    private func finishSession(quitting:Bool = false) -> Bool {
        window.makeFirstResponder(nil)
#if METAL_EDITOR && !BLIND
        // Quitting never asks about untitled notes. They are kept and come
        // back at the next launch. Closing a single window still asks.
        if secondary && !quitting {
            for url in tabs where isDraft(url) {
                guard resolveDraft(url,closingWindow:true) else { takeFocus(); return false }
                if tabs.contains(url) { closeTab(url,confirmed:true) }
            }
        }
#endif
        guard flush() else { return false }
#if METAL_EDITOR && !BLIND
        saveSession()
#endif
        return true
    }
    func windowShouldClose(_ sender:NSWindow) -> Bool { finishSession() }
    func windowDidResignKey(_ notification:Notification) {
        if let n = active, n.dirty, saveOnBlur || mustAutosave(n) { startSave() }
#if METAL_EDITOR && !BLIND
        finishTabCycle()
        currentPage?.cancelRecording()
        saveSession()
#endif
    }
    func windowDidBecomeKey(_ notification:Notification) {
#if METAL_EDITOR && !BLIND
        activateMenus()
#endif
        guard ready, !isTesting, !pendingChanges else { return }
        book.refresh()
        if !showingPage, let n = active,!n.dirty,n.changedOnDisk(),fm.fileExists(atPath:n.url.path) {
            openNote(n.url,reload:true)
        }
#if METAL_EDITOR && !BLIND
        reportMissing()
#endif
    }
    @discardableResult
    func button(_ icon:String,_ tip:String,_ action:Selector,_ parent:NSView) -> NSButton {
        let b = NSButton(image:NSImage(systemSymbolName:icon,accessibilityDescription:tip)!,target:self,action:action)
        b.isBordered = false
        b.imagePosition = .imageOnly
        b.toolTip = tip
        b.bezelStyle = .toolbar
        b.focusRingType = .none
        b.setAccessibilityLabel(tip)
        parent.addSubview(b)
        actions.append(b)
        return b
    }
    func buildUI() {
        for v in [empty,sidebar,sideRule,top,rule,divider] { canvas.addSubview(v) }
        canvas.redraw = { [weak self] in self?.arrange() }
#if METAL_EDITOR && !BLIND
        canvas.addSubview(findBar)
        book.tree.menu = FileContextMenu(app:self,url:nil)
#endif
        sidebar.addSubview(folderTitle)
        folderTitle.font = .systemFont(ofSize:11,weight:.semibold)
        folderTitle.lineBreakMode = .byTruncatingMiddle
        sidebar.addSubview(book.scroll)
        empty.alignment = .center
        empty.font = .systemFont(ofSize:16)
        empty.stringValue = "⌘N   New note          ⌘O   Open file          ⇧⌘O   Open folder"
        button("folder", "Open folder  ⇧⌘O", #selector(openFolder),sidebar)
        button("plus","New note  ⌘N",#selector(newNote),sidebar)
        button("sidebar.left","Toggle sidebar  ⌘B",#selector(toggleSide),top)
        button("viewfinder","Focus mode  ⇧⌘F",#selector(toggleFocus),top)
        button("gearshape","Settings  ⌘,",#selector(settings),top)
        modes.segmentCount = 3
        modes.segmentStyle = .separated
        modes.trackingMode = .selectOne
        modes.focusRingType = .none
        modes.target = self
        modes.action = #selector(changeMode)
        for (i,s) in ["square.and.pencil","book","rectangle.split.2x1"].enumerated() {
            let tip = ["Write","Read  ⇧⌘V","Split preview  ⌥⌘V"][i]
            modes.setImage(NSImage(systemSymbolName:s,accessibilityDescription:tip),forSegment:i)
            modes.setToolTip(tip,forSegment:i)
            modes.setWidth(30,forSegment:i)
        }
        top.addSubview(modes)
#if METAL_EDITOR && !BLIND
        shortcuts.updateTips(self)
#endif
#if BLIND
        installTrials()
#endif
        tabsScroll.drawsBackground = false
        tabsScroll.automaticallyAdjustsContentInsets = false
        tabsScroll.documentView = tabsView
        top.addSubview(tabsScroll)
#if DESIGN
        buildDesign()
#endif
        divider.drag = { [weak self] x in
            guard let self else { return }
#if DESIGN
            self.design.motion.clock.finish()
            let card = self.design.card.frame
            self.ratio = ((x-card.minX)/max(1,card.width)).clamped(0.25...0.75)
            self.arrange()
            return
#else
            let left = self.top.frame.minX
            self.ratio = ((x-left)/(self.canvas.bounds.width-left)).clamped(0.25...0.75)
            self.arrange()
#endif
        }
        NotificationCenter.default.addObserver(self,selector:#selector(scrollChanged(_:)),name:NSView.boundsDidChangeNotification,object:nil)
#if METAL_EDITOR && !BLIND
        // One keyboard monitor for the whole application, regardless of window count.
        if secondary { return }
        let events:NSEvent.EventTypeMask = [.keyDown,.flagsChanged,.leftMouseDown,.rightMouseDown,.otherMouseDown]
#else
        let events:NSEvent.EventTypeMask = .keyDown
#endif
        keys = NSEvent.addLocalMonitorForEvents(matching:events) { [weak self] event in
#if METAL_EDITOR && !BLIND
            guard let app = App.menuOwner else { return event }
            if event.type != .keyDown {
                if event.type != .flagsChanged || !event.modifierFlags.contains(.control) { app.finishTabCycle() }
                return event
            }
#else
            guard let app = self else { return event }
#endif
            guard event.window === app.window else { return event }
            let flags = event.modifierFlags.intersection([.command,.option,.control,.shift])
#if METAL_EDITOR && !BLIND
            let controlTab = event.keyCode == 48 && (flags == .control || flags == [.control,.shift])
            if !controlTab { app.finishTabCycle() }
            if app.currentPage?.handle(event) == true { return nil }
            if event.keyCode == 53, let e = app.active?.editor, app.window.firstResponder === e, !e.hasMarkedText(), e.collapseCarets() { return nil }
            if event.keyCode == 53 && !app.findBar.isHidden {
                app.findBar.dismiss()
                return nil
            }
            if controlTab {
                app.controlTab(backwards:flags.contains(.shift))
                return nil
            }
#endif
            if app.chord {
                app.chord = false
                if event.keyCode == 9 { app.toggleSplit(); return nil }
                if event.keyCode == 6 { app.toggleFocus(); return nil }
            }
            if event.keyCode == 40 && flags == .command {
                app.chord = true
                DispatchQueue.main.asyncAfter(deadline:.now()+1.3) { app.chord = false }
                return nil
            }
            if event.keyCode == 53 && app.focusVisible { app.toggleFocus(); return nil }
            return event
        }
    }
    func refresh(transition:TimeInterval = 0) {
#if DESIGN
        design.motion.begin(self,seconds:transition)
#endif
        // Assigning an appearance, even the same one, makes every control in the
        // window work out its look again, so only assign it when it changes.
        let look:NSAppearance.Name = style.dark ? .darkAqua:.aqua
        if window.appearance?.name != look { window.appearance = NSAppearance(named:look) }
#if !DESIGN
        if window.backgroundColor != style.bg { window.backgroundColor = style.bg }
#endif
        var name = active?.url.lastPathComponent ?? "Leaf"
#if METAL_EDITOR && !BLIND
        if let currentPage { name = currentPage.tab.title }
#endif
        if window.title != name { window.title = name }
        let shown = showingPage ? nil:active?.url
        if window.representedURL != shown { window.representedURL = shown }
#if METAL_EDITOR && !BLIND
        recordTabVisit()
#endif
        canvas.fill(style.bg)
        top.fill(style.bg)
        sidebar.fill(style.side)
        rule.fill(style.line)
        sideRule.fill(style.line)
        folderTitle.stringValue = book.root.url.lastPathComponent.uppercased()
        folderTitle.toolTip = book.root.url.path
        folderTitle.textColor = style.dim
        actions.forEach { $0.contentTintColor = style.dim }
        book.style = style
        book.refresh(scan:false)
        modes.selectedSegment = mode.rawValue
#if METAL_EDITOR && !BLIND
        syncWatches()
#endif
#if DESIGN
        refreshDesign()
#else
        modes.selectedSegmentBezelColor = style.theme == 2 ? style.accent : nil
#endif
        empty.textColor = style.dim
        empty.isHidden = showingPage || active != nil
        modes.isHidden = showingPage
        actions[3].isHidden = showingPage
#if !DESIGN
        top.isHidden = focusVisible
        sidebar.isHidden = !showSide
        sideRule.isHidden = !showSide
        rule.isHidden = focusVisible
        setWindowButtonsHidden(focusVisible)
        active?.scroll.isHidden = showingPage || (previewing && mode == .read)
        divider.isHidden = showingPage || !previewing || mode != .split
#else
        if showingPage { active?.scroll.isHidden = true }
#endif
        if previewing && preview == nil {
#if METAL_EDITOR && !BLIND
            let view = MarkdownReader(usingTextLayoutManager:false)
            view.app = self
#else
            let view = NSTextView(usingTextLayoutManager:false)
#endif
            view.isEditable = false
            view.isRichText = true
            view.isSelectable = true
            view.textContainerInset = NSSize(width:26,height:24)
            // Estimated line heights can place wrapped table rows outside
            // the scrollable document, especially after narrowing a split.
            view.layoutManager?.allowsNonContiguousLayout = false
            reader = view
            let scroll = makeScroll(view)
            canvas.addSubview(scroll,positioned:.below,relativeTo:divider)
            scroll.contentView.postsBoundsChangedNotifications = true
            preview = scroll
        } else if !previewing && preview != nil {
#if DESIGN
            if !design.motion.clock.running { removePreview() }
#else
            removePreview()
#endif
        }
        preview?.isHidden = showingPage
        arrange()
        drawTabs()
        if !showingPage && previewing { requestPreview(now:true) }
    }
    func removePreview() {
        preview?.removeFromSuperview()
        preview = nil
        reader = nil
        generation += 1
        previewDelay?.invalidate()
        previewQueue.async { [renderer] in
            renderer.cache.removeAllObjects()
#if METAL_EDITOR && !BLIND
            renderer.tokens.reset()
#endif
        }
    }
    func setWindowButtonsHidden(_ hidden:Bool) {
        for kind in [NSWindow.ButtonType.closeButton,.miniaturizeButton,.zoomButton] {
            if let button = window.standardWindowButton(kind), button.isHidden != hidden {
                button.isHidden = hidden
            }
        }
    }
    func arrange() {
#if DESIGN
        arrangeDesign()
#else
        let w = canvas.bounds.width, h = canvas.bounds.height
        guard w > 0 && h > 0 && actions.count >= 5 else { return }
        let left:CGFloat = showSide ? min(222,w*0.24):0
        var header:CGFloat = focusVisible ? 0:42
#if METAL_EDITOR && !BLIND
        if !findBar.isHidden {
            findBar.frame = NSRect(x:left,y:header,width:w-left,height:findBar.barHeight)
            header += findBar.barHeight
        }
#endif
        let area = w-left
        sidebar.frame = NSRect(x:0,y:0,width:left,height:h)
        sideRule.frame = NSRect(x:left-1,y:0,width:1,height:h)
        folderTitle.frame = NSRect(x:15,y:14,width:max(1,left-87),height:17)
        actions[0].frame = NSRect(x:left-65,y:8,width:27,height:26)
        actions[1].frame = NSRect(x:left-35,y:8,width:27,height:26)
        book.scroll.frame = NSRect(x:5,y:47,width:max(1,left-10),height:max(1,h-47))
        top.frame = NSRect(x:left,y:0,width:area,height:header)
        rule.frame = NSRect(x:left,y:header-1,width:area,height:1)
        actions[2].frame = NSRect(x:8,y:7,width:30,height:28)
        actions[3].frame = NSRect(x:area-74,y:7,width:30,height:28)
        actions[4].frame = NSRect(x:area-40,y:7,width:30,height:28)
        modes.frame = NSRect(x:area-190,y:6,width:108,height:29)
#if BLIND
        trials.frame = NSRect(x:area-318,y:6,width:112,height:29)
        trialLabel.frame = NSRect(x:area-363,y:14,width:43,height:16)
        trialLabel.isHidden = area < 625
        trialLabel.textColor = style.dim
        trialBadge.frame = NSRect(x:(w-104)/2,y:14,width:104,height:27)
        tabsScroll.frame = NSRect(x:44,y:0,width:max(1,area-(area < 625 ? 368:415)),height:42)
#else
        tabsScroll.frame = NSRect(x:44,y:0,width:max(1,area-242),height:42)
#endif
        empty.frame = NSRect(x:left,y:h/2,width:area,height:30)
#if METAL_EDITOR && !BLIND
        if let currentPage {
            tabsScroll.frame.size.width = max(1,area-92)
            currentPage.frame = NSRect(x:left,y:header,width:area,height:max(0,h-header))
            return
        }
#endif
        let split = previewing && mode == .split
        let width = split ? (area*ratio).clamped(210...max(210,area-210)).rounded() : area
        let x = split ? left+width:left
        if let n = active {
            let column = floor(("M" as NSString).size(withAttributes:[.font:style.font]).width * CGFloat(style.columns))+12
            let inset = focus ? max(24,((area-column)/2).rounded()):0
#if METAL_EDITOR && !BLIND
            // In focus mode the gutter hangs into the left margin so the column stays centred.
            n.editor.hideNumbers = focus
            n.editor.dimOthers = focus
            let hang = focus ? min(inset,n.editor.textX-5) : 0
#else
            let hang:CGFloat = 0
#endif
            n.scroll.frame = NSRect(x:left+inset-hang,y:header,width:max(1,width-2*inset+hang),height:h-header)
            let pad = NSSize(width:focus ? 0:split ? 18:28,height:focus ? max(45,h*0.105):24)
            if n.editor.textContainerInset != pad { n.editor.textContainerInset = pad }
        }
        divider.frame = NSRect(x:x-4,y:header,width:9,height:h-header)
        if let preview {
            preview.frame = NSRect(x:x+1,y:header,width:w-x-1,height:h-header)
            let pad = max(22,(preview.frame.width-760)/2)
            let inset = NSSize(width:pad,height:24)
            if reader?.textContainerInset != inset { reader?.textContainerInset = inset }
            if abs(lastWidth-preview.frame.width) > 2 {
                lastWidth = preview.frame.width
                requestPreview()
            }
        }
#endif
    }
    func drawTabs() {
#if DESIGN
        drawDesignTabs()
#else
        tabsView.subviews.forEach { $0.removeFromSuperview() }
        tabMarkers.removeAll()
        dirtyShown = Set(tabs.filter(unsaved))
        var x:CGFloat = 0
        var selected = NSRect.zero
        var labels = tabs.map { (name:$0.lastPathComponent,tip:$0.path,current:!showingPage && $0 == active?.url,icon:String?.none) }
#if METAL_EDITOR && !BLIND
        labels += pages.map { ($0.tab.title,$0.tab.title,$0 === currentPage,$0.tab.symbol) }
#endif
        for (i,label) in labels.enumerated() {
            let isCurrent = label.current
#if METAL_EDITOR && !BLIND
            let b = TabButton(title:label.name,target:self,action:#selector(tabClick(_:)))
#else
            let b = NSButton(title:label.name,target:self,action:#selector(tabClick(_:)))
#endif
            let isPinned = pinnedTab(i)
            b.isBordered = false
            b.tag = i
            b.toolTip = label.tip
            if let icon = label.icon {
                b.image = NSImage(systemSymbolName:icon,accessibilityDescription:nil)
                b.imagePosition = .imageLeading
                b.imageHugsTitle = true
            }
#if METAL_EDITOR && !BLIND
            if tabs.indices.contains(i) { b.menu = FileContextMenu(app:self,url:tabs[i]) }
#endif
            b.font = .systemFont(ofSize:13,weight:isCurrent ? .medium:.regular)
            b.contentTintColor = isCurrent ? style.fg:style.dim
            b.lineBreakMode = .byTruncatingMiddle
            let width = min(label.icon == nil ? 190:226,max(96,b.intrinsicContentSize.width+37))
            b.frame = NSRect(x:x+6,y:5,width:width-32,height:31)
            tabsView.addSubview(b)
#if METAL_EDITOR && !BLIND
            let closeAction = isPinned ? #selector(unpinClick(_:)):#selector(closeClick(_:))
#else
            let closeAction = #selector(closeClick(_:))
#endif
            let close = NSButton(image:NSImage(systemSymbolName:isPinned ? "pin.fill":"xmark",accessibilityDescription:isPinned ? "Unpin":"Close")!,target:self,action:closeAction)
            close.isBordered = false
            close.tag = i
            // An unsaved note shows a dot where its close button is.
            let fg = style.fg, rest = isPinned ? style.accent:style.dim
            let mark:(Bool)->Void = { [weak close] on in
                let symbol = on ? "circle.fill":isPinned ? "pin.fill":"xmark"
                close?.image = NSImage(systemSymbolName:symbol,accessibilityDescription:on ? "Unsaved":isPinned ? "Unpin":"Close")
                close?.symbolConfiguration = NSImage.SymbolConfiguration(pointSize:on ? 7:9,weight:.medium)
                close?.contentTintColor = on ? fg:rest
            }
            if tabs.indices.contains(i) {
                tabMarkers[tabs[i]] = mark
                mark(dirtyShown.contains(tabs[i]))
            } else { mark(false) }
            close.toolTip = (isPinned ? "Unpin ":"Close ")+label.name
            close.frame = NSRect(x:x+width-24,y:12,width:17,height:17)
            tabsView.addSubview(close)
            if isCurrent {
                let v = Panel(frame:NSRect(x:x,y:39,width:width,height:2))
                v.fill(style.accent)
                tabsView.addSubview(v)
                selected = NSRect(x:x,y:0,width:width,height:41)
            }
            x += width
        }
        tabsView.frame = NSRect(x:0,y:0,width:max(x,tabsScroll.bounds.width),height:42)
        tabsView.scrollToVisible(selected)
#endif
    }
}
