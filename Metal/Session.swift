#if !BLIND
import AppKit

// Session metadata only. Opening a workspace does not load every note.
struct TabPosition: Codable {
    let path:String
    let anchor:Int, head:Int, line:Int
    let rowOffset:CGFloat, previewY:CGFloat
    // nil for normal scrolling (including older sessions), false for manual scrolling in typewriter mode.
    let typewriterFollow:Bool?
    init(_ url:URL,editor:Editor? = nil,previewY:CGFloat = 0) {
        path = url.path
        anchor = editor?.anchor ?? 0
        head = editor?.head ?? 0
        self.previewY = previewY
        typewriterFollow = editor.flatMap { $0.style.typewriter ? $0.followsCaret:nil }
        if let e = editor {
            let first = e.buffer.visual.index(Int(max(0,e.scrollY-e.padY)/e.lineH))
            line = first
            rowOffset = e.scrollY/e.lineH-CGFloat(e.buffer.visual.before(first))
        } else {
            line = 0
            rowOffset = 0
        }
    }
    var url:URL { URL(fileURLWithPath:path).standardizedFileURL }
    init(_ other:TabPosition,movedTo url:URL) {
        path = url.path
        anchor = other.anchor; head = other.head; line = other.line
        typewriterFollow = other.typewriterFollow
        rowOffset = other.rowOffset; previewY = other.previewY
    }
    func restore(_ e:Editor) {
        e.head = e.buffer.clamp(head)
        e.anchor = e.buffer.clamp(anchor)
        // A saved scroll offset is only meaningful with the same vertical padding.
        let modeChanged = e.style.typewriter != (typewriterFollow != nil)
        if modeChanged || typewriterFollow == true {
            e.scrollRangeToVisible(e.selectedRange())
            e.schedule()
            return
        }
        let i = min(max(0,line),e.buffer.lines.count-1)
        _ = e.layoutEngine.rows(i)
        e.scrollTo((CGFloat(e.buffer.visual.before(i))+rowOffset)*e.lineH)
    }
}

// Tab identity survives reordering and eviction from the six-note editor cache.
enum TabID: Hashable, Codable {
    case note(URL)
    case page(PreferenceTab)
}

struct WorkspaceSession: Codable {
    let tabs:[TabPosition]
    let selected:String?
    let mode:Int, focus:Bool, ratio:CGFloat
    var utilities:[PreferenceTab]?
    var utility:PreferenceTab?
    var pinned:[String]?
    var history:[TabID]?
    static let key = "workspace.v1"
}

extension App {
    func rememberTab() {
        guard let n = active else { return }
        let y = pendingPreviewY ?? preview?.contentView.bounds.minY ?? positions[n.url]?.previewY ?? 0
        positions[n.url] = TabPosition(n.url,editor:n.editor,previewY:y)
    }
    func sessionData() -> Data? {
        rememberTab()
        let state = WorkspaceSession(tabs:tabs.map { positions[$0] ?? TabPosition($0) },
            selected:active?.url.path,mode:mode.rawValue,focus:focus,ratio:ratio,
            utilities:pages.map(\.tab),utility:currentPage?.tab,
            pinned:tabs.filter { pinned.contains($0) }.map(\.path),history:tabHistory)
        return try? JSONEncoder().encode(state)
    }
    func saveSession() {
        guard ready, !secondary, !isTesting, let data = sessionData() else { return }
        dict.set(data,forKey:WorkspaceSession.key)
    }
    func loadSession(_ data:Data) -> URL? {
        guard let state = try? JSONDecoder().decode(WorkspaceSession.self,from:data) else { return nil }
        for item in state.tabs {
            let url = item.url
            guard positions[url] == nil, (try? url.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true else { continue }
            tabs.append(url)
            positions[url] = item
        }
        pinned = Set((state.pinned ?? []).map { URL(fileURLWithPath:$0).standardizedFileURL }.filter { tabs.contains($0) })
        orderPinned()
        restoredPages = state.utilities ?? []
        restoredPage = state.utility
        let available = Set(tabs.map(TabID.note)+restoredPages.map(TabID.page))
        tabHistory = (state.history ?? []).filter { available.contains($0) }
        ratio = state.ratio.clamped(0.25...0.75)
        if !tabs.isEmpty {
            mode = Mode(rawValue:state.mode) ?? .write
            focus = state.focus
        }
        let selected = state.selected.map { URL(fileURLWithPath:$0).standardizedFileURL }
        return tabs.first { $0 == selected } ?? tabs.first
    }
    func restorePages() {
        for kind in restoredPages where !pages.contains(where:{ $0.tab == kind }) {
            pages.append(PreferencePage(self,kind))
        }
        if let kind = restoredPage, openRequest == nil { showPage(kind) }
        else if !pages.isEmpty { drawTabs() }
        restoredPages = []
        restoredPage = nil
    }
    func showPage(_ kind:PreferenceTab) {
        if currentPage?.tab == kind { currentPage?.focusSearch(); return }
        guard flush() else { return }
        chord = false
        if currentPage == nil {
            findBar.dismiss()
            rememberTab()
        }
        hidePage()
        let page:PreferencePage
        if let existing = pages.first(where:{ $0.tab == kind }) { page = existing }
        else {
            // Building a page is slow, so a closed one is kept and reused.
            if let kept = closedPages.removeValue(forKey:kind) { page = kept; page.reopen() }
            else { page = PreferencePage(self,kind) }
            pages.append(page)
        }
        currentPage = page
        // A kept page may sit under views that were added after it, or under
        // the sheet, which would cover it now that the page is clear.
        if page.superview !== canvas || canvas.subviews.last !== page { canvas.addSubview(page,positioned:.above,relativeTo:nil) }
        page.isHidden = false
        page.needsLayout = true
        page.updateValues()
        refresh()
        page.focusSearch()
    }
    // Build and lay out the Settings page while Leaf is in the background, so
    // that the first time it opens does not pay for it.
    func prewarmSettings(force:Bool = false) {
        guard ready, force || !isTesting, closedPages[.settings] == nil, !pages.contains(where:{ $0.tab == .settings }) else { return }
        let page = PreferencePage(self,.settings)
        page.isHidden = true
        page.frame = active?.scroll.frame ?? canvas.bounds
        canvas.addSubview(page)
        page.layoutSubtreeIfNeeded()
        closedPages[.settings] = page
    }
    func hidePage() {
        currentPage?.leave()
        currentPage = nil
    }
    func closePage(_ page:PreferencePage) {
        let selected = currentPage === page
        if selected { hidePage() }
        pages.removeAll { $0 === page }
        closedPages[page.tab] = page
        tabHistory.removeAll { $0 == .page(page.tab) }
        if selected,let remaining = pages.last { showPage(remaining.tab); return }
        if closeIfEmpty() { return }
        refresh()
        if selected { takeFocus() }
    }
    var tabCount:Int { tabs.count+pages.count }
    func selectTab(_ i:Int) {
        if tabs.indices.contains(i) { openNote(tabs[i]) }
        else if pages.indices.contains(i-tabs.count) { showPage(pages[i-tabs.count].tab) }
    }
    private var selectedTabID:TabID? {
        if let currentPage { return .page(currentPage.tab) }
        return active.map { .note($0.url) }
    }
    func recordTabVisit() {
        // At launch the note behind a restored utility tab opens first.
        if restoredPage != nil && openRequest == nil && currentPage == nil { return }
        guard !cyclingTabs, let current = selectedTabID, tabHistory.first != current else { return }
        tabHistory.removeAll { $0 == current }
        tabHistory.insert(current,at:0)
    }
    func finishTabCycle() {
        guard cyclingTabs else { return }
        cyclingTabs = false
        recordTabVisit()
    }
    func controlTab(backwards:Bool) {
        guard tabCount > 1 else { return }
        let step = backwards ? -1:1
        guard recentControlTab else { switchTab(step); return }
        // Freeze the order until Control is released. Only the final choice
        // becomes the most recent tab. Include unvisited restored tabs last.
        let open = tabs.map(TabID.note)+pages.map { TabID.page($0.tab) }
        var remaining = Set(open)
        tabHistory = tabHistory.filter { remaining.remove($0) != nil }
        tabHistory += open.filter { remaining.contains($0) }
        guard let current = selectedTabID, let i = tabHistory.firstIndex(of:current) else { return }
        let target = tabHistory[(i+tabHistory.count+step)%tabHistory.count]
        guard let index = open.firstIndex(of:target) else { return }
        cyclingTabs = true
        selectTab(index)
    }
    @objc func cycleTab(_ item:NSMenuItem) { switchTab(item.tag) }
    func switchTab(_ delta:Int) {
        guard tabCount > 0 else { return }
        let current = pages.firstIndex(where:{ $0 === currentPage }).map { tabs.count+$0 }
            ?? tabs.firstIndex(where:{ $0 == active?.url }) ?? 0
        selectTab((current+tabCount+delta)%tabCount)
    }
    @objc func selectTabNumber(_ item:NSMenuItem) {
        selectTab(item.tag == 9 ? tabCount-1:item.tag-1)
    }
    @objc func reopenTab() {
        while let last = closedTabs.popLast() {
            if tabs.contains(last.url) || !fm.fileExists(atPath:last.path) { continue }
            positions[last.url] = last
            openNote(last.url)
            return
        }
        NSSound.beep()
    }
}
#endif
