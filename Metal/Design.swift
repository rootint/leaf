#if DESIGN
import AppKit

// The Leaf Metal Design look: one tinted chrome colour for the window, the
// note in a rounded card, and tabs in the sidebar or the header.

// Cover the four corners in the existing border layer. The window chrome
// is solid, so neither scrolling surface needs a full-size rounded mask.
final class CardFrame: NSView {
    var hairline = NSColor.white
    var surround:NSColor?
    let radius:CGFloat = 10
    override var isFlipped:Bool { true }
    override func hitTest(_ point:NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect:NSRect) {
        let inner = NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:radius,yRadius:radius)
        if let surround {
            let outside = NSBezierPath(rect:bounds)
            outside.append(inner)
            outside.windingRule = .evenOdd
            surround.setFill()
            outside.fill()
        }
        hairline.setStroke()
        inner.lineWidth = 1
        inner.stroke()
    }
}

// A mouse wheel and a two-finger swipe can both pan a crowded header.
final class DesignTabScroll: NSScrollView {
    var horizontal = false
    override func scrollWheel(with event:NSEvent) {
        guard horizontal, let documentView else { super.scrollWheel(with:event); return }
        let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
        let delta = (abs(dx) > abs(dy) ? dx:dy)*(event.hasPreciseScrollingDeltas ? 1:32)
        let limit = max(0,documentView.frame.width-contentSize.width)
        contentView.scroll(to:NSPoint(x:(contentView.bounds.minX-delta).clamped(0...limit),y:0))
        reflectScrolledClipView(contentView)
    }
}

// A tab with a rounded highlight on hover and for the current tab.
final class HoverRow: Panel {
    var button:TabButton?
    var accessory:NSButton?
    var current = false, keepAccessory = false
    var icon:NSImageView?, iconName = ""
    // A row with no close button or unsaved mark, such as "New Note".
    var plain = false
    var tint = NSColor.white
    // Shown in place of the close button while the note has unsaved changes.
    var dot:NSView?
    var unsaved = false { didSet { if unsaved != oldValue { paint(hovering) } } }
    private var hovering = false
    private var area:NSTrackingArea?
    // The icon and padding belong to the same click and drag target as the title.
    override func hitTest(_ point:NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit === accessory ? hit:button ?? hit
    }
    func paint(_ hover:Bool) {
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = tint.withAlphaComponent(current ? 0.11:hover ? 0.055:0).cgColor
        hovering = hover
        accessory?.isHidden = plain || !(hover || (keepAccessory && !unsaved))
        dot?.isHidden = plain || !unsaved || hover
    }
    func repaint() { paint(hovering) }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        area = NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect],owner:self)
        addTrackingArea(area!)
    }
    override func mouseEntered(with event:NSEvent) { paint(true) }
    override func mouseExited(with event:NSEvent) { paint(false) }
}

final class DesignParts {
    var horizontalTabs = Style.defaults.bool(forKey:"horizontalTabs")
    var stripWidth:CGFloat = 0
    var tabRows = [HoverRow](), dividers = [NSView]()
    private static var symbols = [String:NSImage]()
    static func symbol(_ name:String,_ label:String?) -> NSImage {
        if let image = symbols[name] { return image }
        let image = NSImage(systemSymbolName:name,accessibilityDescription:label) ?? NSImage()
        symbols[name] = image
        return image
    }
    let motion = PaneMotion(), pill = StatusPill(frame:.zero)
    var changingFullScreen = false
    var selectedTab = NSRect.zero
    let overflow = NSButton(image:NSImage(systemSymbolName:"chevron.down",accessibilityDescription:"Show all tabs")!,target:nil,action:nil)
    let card = Panel(), frame = CardFrame(), title = NSTextField(labelWithString:"")
    let search = NSButton(title:"",target:nil,action:nil)
    let section = NSTextField(labelWithString:"Tabs")
    let searchBox = Panel(), searchIcon = NSImageView(), searchLabel = NSTextField(labelWithString:"Search notes")
}

extension App {
    // The sidebar and header use the editor's background colour.
    // The note is a sheet on a slightly darker window.
    var chrome:NSColor { style.bg.blended(withFraction:style.dark ? 0.17:0.03,of:.black) ?? style.bg }
    // Keep lines within the focus width outside focus mode too. On unless turned off.
    var limitWidth:Bool { !dict.bool(forKey:"wideLines") }
    var headerTabs:Bool { workspaceFree || design.horizontalTabs }
#if EXPERIMENT
    // Experimental uses a shadow behind the card, so keep its individual masks.
    func fit(_ view:NSView?,_ card:NSRect) {
        guard let view else { return }
        view.wantsLayer = true
        guard let layer = view.layer else { return }
        let f = view.frame
        let l = abs(f.minX-card.minX) < 1, r = abs(f.maxX-card.maxX) < 1
        var t = abs(f.minY-card.minY) < 1, b = abs(f.maxY-card.maxY) < 1
        if !view.isFlipped { swap(&t,&b) }
        var corners:CACornerMask = []
        if !focusVisible {
            if l && t { corners.insert(.layerMinXMinYCorner) }
            if r && t { corners.insert(.layerMaxXMinYCorner) }
            if l && b { corners.insert(.layerMinXMaxYCorner) }
            if r && b { corners.insert(.layerMaxXMaxYCorner) }
        }
        layer.cornerRadius = corners.isEmpty ? 0:design.frame.radius
        layer.cornerCurve = .continuous
        layer.maskedCorners = corners
        layer.masksToBounds = !corners.isEmpty
    }
#endif
    var tabRows:Int { tabCount+1 }
    private var hasPinDivider:Bool { !pinned.isEmpty && pinned.count < tabCount }
    private var tabListHeight:CGFloat { CGFloat(tabRows)*32+(hasPinDivider ? 11:0) }

    func buildDesign() {
        let d = design
        canvas.addSubview(d.card,positioned:.below,relativeTo:nil)
        canvas.addSubview(d.frame)
        d.frame.wantsLayer = true
        d.frame.layer?.zPosition = 50
        buildPill()
        d.title.font = .systemFont(ofSize:13,weight:.semibold)
        d.title.lineBreakMode = .byTruncatingMiddle
        top.addSubview(d.title)
        d.searchBox.wantsLayer = true
        d.searchBox.layer?.cornerRadius = 8
        d.searchBox.layer?.cornerCurve = .continuous
        d.searchIcon.image = NSImage(systemSymbolName:"magnifyingglass",accessibilityDescription:nil)
        d.searchIcon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize:12.5,weight:.medium)
        d.searchLabel.font = .systemFont(ofSize:13)
        d.search.target = self
        d.search.action = #selector(quickOpen)
        d.search.isBordered = false
        d.search.isTransparent = true
        d.search.focusRingType = .none
        d.search.toolTip = "Quick Open  ⌘P"
        d.search.setAccessibilityLabel("Search notes")
        for v in [d.searchIcon,d.searchLabel,d.search] as [NSView] { d.searchBox.addSubview(v) }
        sidebar.addSubview(d.searchBox)
        d.section.font = .systemFont(ofSize:11,weight:.semibold)
        sidebar.addSubview(d.section)
        d.overflow.target = self
        d.overflow.action = #selector(showTabList(_:))
        d.overflow.toolTip = "Show all tabs"
        d.overflow.isBordered = false
        d.overflow.symbolConfiguration = NSImage.SymbolConfiguration(pointSize:11,weight:.medium)
        top.addSubview(d.overflow)
        tabsScroll.autohidesScrollers = true
        tabsScroll.scrollerStyle = .overlay
        folderTitle.font = .systemFont(ofSize:11,weight:.semibold)
        modes.segmentStyle = .automatic
        for b in actions { b.symbolConfiguration = NSImage.SymbolConfiguration(pointSize:14,weight:.medium) }
        window.isMovableByWindowBackground = true
    }
    func refreshDesign() {
        // Focus mode has no sheet, so the whole window takes the editor's colour.
        let d = design, c = focusVisible ? style.bg:chrome
        // The window colour used to be set twice on every refresh, once by the
        // shared code and once here, and each change made every control in the
        // window update. It is now set here only, and only when it changes.
        if window.backgroundColor != c { window.backgroundColor = c }
        canvas.fill(c)
        let bezel = style.fg.withAlphaComponent(0.28)
        if modes.selectedSegmentBezelColor != bezel { modes.selectedSegmentBezelColor = bezel }
        top.fill(.clear)
        sidebar.fill(.clear)
        rule.isHidden = true
        sideRule.isHidden = true
        d.card.fill(style.bg)
        d.card.layer?.cornerRadius = d.frame.radius
        d.card.layer?.cornerCurve = .continuous
        d.card.isHidden = focusVisible
        d.frame.hairline = style.fg.withAlphaComponent(style.dark ? 0.10:0.14)
#if !EXPERIMENT
        d.frame.surround = c
#endif
        d.frame.isHidden = focusVisible
        d.frame.needsDisplay = true
        if d.title.stringValue != window.title { d.title.stringValue = window.title }
        d.title.textColor = style.fg.withAlphaComponent(0.85)
        d.overflow.contentTintColor = style.dim
        d.searchIcon.contentTintColor = style.dim
        d.searchLabel.textColor = style.dim
        d.section.textColor = style.dim
        folderTitle.stringValue = book.root.url.lastPathComponent
        book.rowInset = 0
        book.textDrop = 2
        book.rowColor = style.fg.withAlphaComponent(0.10)
        refreshPill()
#if EXPERIMENT
        refreshExperiment()
#endif
    }
    // AppKit moves the controls into a separate, auto-revealing title bar.
    // Hand them back before the animation, even if Focus hid them earlier.
    func windowWillEnterFullScreen(_ notification:Notification) {
        design.motion.clock.finish()
        design.changingFullScreen = true
        setWindowButtonsHidden(false)
    }
    func windowWillExitFullScreen(_ notification:Notification) {
        design.motion.clock.finish()
        design.changingFullScreen = true
    }
    private func finishFullScreenChange() {
        design.changingFullScreen = false
        arrangeDesign()
    }
    func windowDidEnterFullScreen(_ notification:Notification) { finishFullScreenChange() }
    func windowDidExitFullScreen(_ notification:Notification) { finishFullScreenChange() }
    func windowDidFailToEnterFullScreen(_ window:NSWindow) { finishFullScreenChange() }
    func windowDidFailToExitFullScreen(_ window:NSWindow) { finishFullScreenChange() }

    // Only the windowed header shares its row with the traffic lights.
    private func layoutWindowButtons() -> CGFloat {
        guard !design.changingFullScreen, !window.styleMask.contains(.fullScreen) else { return 0 }
        setWindowButtonsHidden(focusVisible)
        guard !focusVisible, let close = window.standardWindowButton(.closeButton),
              let mini = window.standardWindowButton(.miniaturizeButton),
              let zoom = window.standardWindowButton(.zoomButton), let bar = close.superview else { return 0 }
        let step = mini.frame.minX-close.frame.minX
        for (i,b) in [close,mini,zoom].enumerated() {
            let origin = NSPoint(x:18+CGFloat(i)*step,y:max(0,bar.bounds.height-22-b.frame.height/2))
            if b.frame.origin != origin { b.setFrameOrigin(origin) }
        }
        return zoom.frame.maxX
    }
    func arrangeDesign() {
        let w = canvas.bounds.width, h = canvas.bounds.height
        guard w > 0 && h > 0 && actions.count >= 5 else { return }
        let d = design, motion = d.motion, state = motion.state
        let left = min(250,max(196,w*0.22)).rounded()
        let visible = (left*state.side).rounded()
        let chrome = 1-state.focus
        let header:CGFloat = 44, centre:CGFloat = 22, cy = centre-14
        let margin = (6*chrome).rounded()
        let cardX = (visible+6*(chrome-state.side)).rounded()
        let y = (header*chrome).rounded()
        let card = NSRect(x:cardX,y:y,width:max(1,w-cardX-margin),height:max(1,h-y-margin))
        let moving = motion.clock.running
        if !moving || (!focusVisible && motion.progress == 0) { motion.lights = layoutWindowButtons() }
        let lights = motion.lights
        sidebar.isHidden = state.side == 0 && !showSide
        top.isHidden = chrome == 0 && focusVisible
        // The sheet rises behind the fading header in Focus.
        top.layer?.zPosition = moving && state.focus > 0 ? 51:0
        top.alphaValue = chrome
        sidebar.alphaValue = chrome
        d.card.isHidden = top.isHidden
        d.frame.isHidden = top.isHidden
        d.frame.alphaValue = chrome*chrome
        divider.isHidden = showingPage || (state.split == 0 && !(previewing && mode == .split))
        divider.alphaValue = state.split
        if !moving && !previewing && preview != nil { removePreview() }
        sidebar.frame = NSRect(x:visible-left,y:0,width:left,height:h)
        // Bridge the two hosts in canvas coordinates so the toggle always
        // stays between the window buttons and the leading tab.
        let floating = moving && (showSide || state.side > 0)
        let toggle = actions[2], host:NSView = floating ? canvas:(showSide ? sidebar:top)
        if toggle.superview !== host { host.addSubview(toggle) }
        let toggleX = ((lights+10)*(1-state.side)+(left-35)*state.side).rounded()
        toggle.frame = NSRect(x:toggleX,y:cy,width:30,height:28)
        toggle.alphaValue = floating ? chrome:1
        toggle.layer?.zPosition = floating ? 52:0
        let inner = max(1,left-20)
        let horizontal = headerTabs
        let filesTop:CGFloat
        if horizontal {
            filesTop = header+10
        } else {
            d.searchBox.frame = NSRect(x:10,y:header+4,width:inner,height:32)
            d.section.frame = NSRect(x:19,y:header+52,width:max(1,inner-20),height:15)
            let listTop = header+73, room = max(64,h-listTop-8)
            let tabsHeight = min(tabListHeight,(room*0.5).rounded())
            tabsScroll.frame = NSRect(x:10,y:listTop,width:inner,height:tabsHeight)
            filesTop = listTop+tabsHeight+18
            actions[1].frame = NSRect(x:left-31,y:filesTop-6,width:26,height:26)
        }
        let folderX = left-(horizontal ? 31:58)
        folderTitle.frame = NSRect(x:19,y:filesTop,width:max(1,folderX-26),height:15)
        actions[0].frame = NSRect(x:folderX,y:filesTop-6,width:26,height:26)
        book.scroll.frame = NSRect(x:10,y:filesTop+24,width:inner,height:max(1,h-filesTop-32))

        // Use the existing title area for tabs so the note keeps its full height.
        let topX = visible, area = w-topX
        top.frame = NSRect(x:topX,y:0,width:area,height:header)
        actions[4].frame = NSRect(x:area-margin-32,y:cy,width:30,height:28)
        actions[3].frame = NSRect(x:area-margin-66,y:cy,width:30,height:28)
        modes.isHidden = true
        let titleX = (8*state.side+(lights+50)*(1-state.side)).rounded()
        if horizontal {
            let controls = showingPage ? actions[4].frame.minX:actions[3].frame.minX
            d.searchBox.frame = NSRect(x:controls-34,y:cy,width:30,height:28)
            actions[1].frame = NSRect(x:controls-68,y:cy,width:30,height:28)
            let available = max(1,actions[1].frame.minX-titleX-6)
            let overflow = d.stripWidth > available
            d.overflow.isHidden = !overflow
            d.overflow.frame = NSRect(x:titleX+available-26,y:cy,width:26,height:28)
            let width = max(1,available-(overflow ? 30:0))
            let resized = tabsScroll.frame.width != width
            tabsScroll.frame = NSRect(x:titleX,y:centre-15,width:width,height:30)
            if resized && !d.selectedTab.isEmpty { tabsView.scrollToVisible(d.selectedTab) }
        } else {
            d.title.frame = NSRect(x:titleX,y:centre-8.5,width:max(1,area-titleX-(showingPage ? 60:96)),height:17)
        }
        d.searchIcon.frame = NSRect(x:horizontal ? 7:10,y:horizontal ? 6:8,width:16,height:16)
        d.searchLabel.frame = NSRect(x:33,y:8,width:max(1,inner-41),height:17)
        d.search.frame = d.searchBox.bounds
        d.card.frame = card
        d.frame.frame = card
        empty.frame = NSRect(x:card.minX,y:card.midY-15,width:card.width,height:30)
        if !findBar.isHidden {
            // The find bar floats over the top right corner, so opening it
            // does not move the text.
            let width = min(500,max(300,card.width-36))
            findBar.frame = NSRect(x:card.maxX-width-18,y:card.minY+12,width:width,height:findBar.barHeight)
        }
#if EXPERIMENT
        let height = max(1,card.maxY-y-arrangeFooter(card))
#else
        let height = max(1,card.maxY-y)
#endif
        arrangePill(card,bottom:y+height)
        if let currentPage {
            currentPage.frame = NSRect(x:card.minX,y:y,width:card.width,height:height)
            // The page is clear over the rounded sheet. Masking it to round its
            // corners would make the system redraw the whole page off screen
            // for every frame, which is costly at full-screen size.
            currentPage.layer?.masksToBounds = false
            currentPage.layer?.cornerRadius = 0
            return
        }
#if EXPERIMENT
        defer { fit(active?.scroll,card); fit(preview,card) }
#endif
        let split = previewing && mode == .split
        let edgeX:CGFloat = focusVisible ? 0:6
        let targetLeft = showSide ? left:edgeX
        let targetTop:CGFloat = focusVisible ? 0:header
        let targetWidth = max(1,w-targetLeft-edgeX)
        func divided(_ width:CGFloat) -> CGFloat { (width*ratio).clamped(210...max(210,width-210)).rounded() }
        let width = split ? divided(targetWidth):targetWidth
        let x = (card.maxX-state.split*(card.width-divided(card.width))-state.read*card.width).rounded()
        let targetHeight = max(1,h-targetTop-edgeX-(card.height-height))
        if let n = active {
            n.scroll.isHidden = state.read == 1 && previewing && mode == .read
            let column = floor(n.editor.layoutEngine.advance*CGFloat(style.columns))+12
            let inset = focus ? max(24,((targetWidth-column)/2).rounded()):0
            n.editor.hideNumbers = focus
            n.editor.dimOthers = focus
            // In split view the pill sits over the preview instead.
            n.editor.covered = split ? 0:pillRoom
            // In focus mode the view runs to the window's edge, where the scroll bar sits.
            let editorSize = NSSize(width:max(1,width-inset),height:targetHeight)
            // Keep lines at a readable length and centre the column in the sheet.
            let edge:CGFloat = split ? 18:28
            let side = limitWidth ? max(edge,((width-column)/2).rounded(.down)):edge
#if EXPERIMENT
            let above:CGFloat = 36
#else
            let above:CGFloat = 24
#endif
            let pad = NSSize(width:focus ? 0:side,height:focus ? max(45,h*0.105):above)
            n.editor.configureViewport(size:editorSize,inset:pad,right:focus ? inset:0)
            var origin = NSPoint(x:targetLeft+inset,y:targetTop)
            if moving {
                origin.x += ((motion.source.x-origin.x-n.editor.textX)*(1-motion.progress)).rounded()
                origin.y += ((motion.source.y-origin.y-n.editor.padY)*(1-motion.progress)).rounded()
            }
            if origin != n.scroll.frame.origin { n.scroll.setFrameOrigin(origin) }
            if moving {
                let viewport = NSRect(x:card.minX,y:y,width:max(0,x-card.minX),height:height)
                motion.clip(n.scroll,to:viewport,in:canvas)
            }
        }
        divider.frame = NSRect(x:x-4,y:y,width:9,height:height)
        if let preview {
            let size = previewing ? NSSize(width:max(1,targetWidth-(split ? width:0)-1),height:targetHeight):preview.frame.size
            preview.frame = NSRect(origin:NSPoint(x:x+1,y:y),size:size)
            if moving { motion.clip(preview,to:card,in:canvas) }
            preview.alphaValue = chrome
            guard previewing else { return }
            let pad = max(22,(preview.frame.width-760)/2)
            // The reader keeps its top margin and puts the rest below the text.
            let inset = NSSize(width:pad,height:max(24,(24+pillRoom)/2))
            if reader?.textContainerInset != inset { reader?.textContainerInset = inset }
            if abs(lastWidth-preview.frame.width) > 2 {
                lastWidth = preview.frame.width
                requestPreview()
            }
        }
    }
    @objc func showTabList(_ sender:NSButton) {
        let menu = NSMenu()
        for row in tabsView.subviews.compactMap({ $0 as? HoverRow }) {
            guard let button = row.button, button.tag < tabCount else { continue }
            let item = menu.addItem(withTitle:button.title,action:#selector(chooseTab(_:)),keyEquivalent:"")
            item.target = self
            item.tag = button.tag
            item.toolTip = button.toolTip
            item.state = row.current ? .on:.off
        }
        menu.popUp(positioning:nil,at:NSPoint(x:0,y:sender.bounds.maxY),in:sender)
    }
    @objc func chooseTab(_ item:NSMenuItem) { selectTab(item.tag) }

    func drawDesignTabs() {
        let d = design, horizontal = headerTabs
        let host = horizontal ? top:sidebar
        if tabsScroll.superview !== host || tabsScroll.horizontal != horizontal {
            for view in [tabsScroll,d.searchBox,actions[1]] as [NSView] where view.superview !== host { host.addSubview(view) }
            tabsScroll.horizontal = horizontal
            tabsScroll.hasVerticalScroller = !horizontal
            tabsScroll.contentView.scroll(to:.zero)
        }
        d.title.isHidden = horizontal
        d.section.isHidden = horizontal
        d.searchLabel.isHidden = horizontal
        d.searchBox.layer?.backgroundColor = style.fg.withAlphaComponent(horizontal ? 0:0.07).cgColor
        d.overflow.isHidden = true
        if !horizontal { arrangeDesign() }
        // Rows are kept and updated in place. Creating the system buttons again
        // on every refresh made each tab change and every Settings open slow.
        d.dividers.forEach { $0.removeFromSuperview() }
        d.dividers.removeAll()
        tabMarkers.removeAll()
        dirtyShown = Set(tabs.filter(unsaved))
        var offset:CGFloat = 0
        var selected = NSRect.zero
        var labels = tabs.map { (name:$0.deletingPathExtension().lastPathComponent,tip:$0.path,current:!showingPage && $0 == active?.url,icon:"doc.text") }
        labels += pages.map { ($0.tab.title,$0.tab.title,$0 === currentPage,$0.tab.symbol) }
        var used = 0
        func row(_ name:String,_ icon:String,_ current:Bool,_ action:Selector,_ tag:Int) -> HoverRow {
            let font = NSFont.systemFont(ofSize:13,weight:current ? .medium:.regular)
            let width = horizontal ? (ceil((name as NSString).size(withAttributes:[.font:font]).width)+64).clamped(106...216):max(1,tabsScroll.bounds.width)
            let r:HoverRow
            if used < d.tabRows.count { r = d.tabRows[used] }
            else {
                r = HoverRow(frame:.zero)
                let image = NSImageView(frame:NSRect(x:9,y:7,width:16,height:16))
                image.symbolConfiguration = NSImage.SymbolConfiguration(pointSize:12.5,weight:.medium)
                r.addSubview(image)
                r.icon = image
                let b = TabButton(title:name,target:self,action:action)
                b.isBordered = false
                b.alignment = .left
                r.addSubview(b)
                r.button = b
                let close = NSButton(image:DesignParts.symbol("xmark","Close"),target:self,action:#selector(closeClick(_:)))
                close.isBordered = false
                close.symbolConfiguration = NSImage.SymbolConfiguration(pointSize:9,weight:.semibold)
                r.addSubview(close)
                r.accessory = close
                let dot = NSView(frame:.zero)
                dot.wantsLayer = true
                dot.layer?.cornerRadius = 3.5
                dot.toolTip = "Unsaved changes"
                r.addSubview(dot)
                r.dot = dot
                d.tabRows.append(r)
                tabsView.addSubview(r)
            }
            used += 1
            r.frame = NSRect(x:horizontal ? offset:0,y:horizontal ? 0:offset,width:width,height:30)
            // A row that was dragged keeps its lifted look until it is laid out again.
            if r.alphaValue != 1 { r.alphaValue = 1 }
            r.layer?.zPosition = 0
            offset += horizontal ? width+3:32
            r.current = current
            r.tint = style.fg
            if r.iconName != icon { r.iconName = icon; r.icon?.image = DesignParts.symbol(icon,nil) }
            r.icon?.contentTintColor = current ? style.accent:style.dim
            if let b = r.button {
                if b.title != name { b.title = name }
                if b.action != action { b.action = action }
                b.tag = tag
                if b.font != font { b.font = font }
                b.contentTintColor = current ? style.fg:style.fg.withAlphaComponent(0.72)
                let mode:NSLineBreakMode = horizontal ? .byTruncatingMiddle:.byTruncatingTail
                if b.lineBreakMode != mode { b.lineBreakMode = mode }
                b.frame = NSRect(x:31,y:4,width:max(1,width-31-28),height:22)
            }
            r.accessory?.frame = NSRect(x:width-25,y:6,width:18,height:18)
            r.accessory?.contentTintColor = style.dim
            r.dot?.frame = NSRect(x:width-19.5,y:11.5,width:7,height:7)
            r.dot?.layer?.backgroundColor = style.fg.withAlphaComponent(0.8).cgColor
            return r
        }
        func tip(_ view:NSView?,_ text:String?) { if let view, view.toolTip != text { view.toolTip = text } }
        for (i,label) in labels.enumerated() {
            let isPinned = pinnedTab(i)
            let r = row(label.name,isPinned ? "pin.fill":label.icon,label.current,#selector(tabClick(_:)),i)
            tip(r.button,label.tip)
            let menu = tabs.indices.contains(i) ? FileContextMenu(app:self,url:tabs[i]):nil
            r.button?.menu = menu
            r.menu = menu
            r.accessory?.tag = i
            tip(r.accessory,"Close "+label.name)
            r.plain = false
            r.keepAccessory = horizontal && label.current
            if tabs.indices.contains(i) {
                r.unsaved = dirtyShown.contains(tabs[i])
                tabMarkers[tabs[i]] = { [weak r] on in r?.unsaved = on }
            } else { r.unsaved = false }
            r.repaint()
            if label.current { selected = r.frame }
            if hasPinDivider && i == pinned.count-1 {
                let frame = horizontal ? NSRect(x:offset+3,y:6,width:1,height:18)
                    :NSRect(x:9,y:offset+3,width:max(1,r.bounds.width-18),height:1)
                let line = Panel(frame:frame)
                line.fill(style.fg.withAlphaComponent(0.10))
                tabsView.addSubview(line)
                d.dividers.append(line)
                offset += 11
            }
        }
        if horizontal {
            d.stripWidth = max(0,offset-3)
            d.selectedTab = selected
        } else {
            let add = row("New Note","plus",false,#selector(newNote),Int.max)
            add.button?.contentTintColor = style.dim
            tip(add.button,nil)
            add.button?.menu = nil
            add.menu = nil
            add.plain = true
            add.keepAccessory = false
            add.unsaved = false
            add.repaint()
        }
        for extra in d.tabRows[used...] { extra.removeFromSuperview() }
        d.tabRows.removeSubrange(used...)
        if horizontal {
            tabsView.frame = NSRect(x:0,y:0,width:max(1,d.stripWidth),height:30)
            arrangeDesign()
        } else {
            tabsView.frame = NSRect(x:0,y:0,width:max(1,tabsScroll.bounds.width),height:max(offset,tabsScroll.bounds.height))
        }
        markFailure()
        if selected != .zero { tabsView.scrollToVisible(selected) }
    }
}

// The command palette: a borderless, blurred panel for Quick Open and Find in Folder.
final class CommandPanel: NSPanel {
    override var canBecomeKey:Bool { true }
}

extension Picker {
    private static func roundedMask(_ radius:CGFloat) -> NSImage {
        let side = radius*2+1
        let image = NSImage(size:NSSize(width:side,height:side),flipped:false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect:rect,xRadius:radius,yRadius:radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top:radius,left:radius,bottom:radius,right:radius)
        image.resizingMode = .stretch
        return image
    }
    func designLayout(_ scroll:NSScrollView) {
        let style = Style(), deep = contents != nil
        let size = NSSize(width:deep ? 740:660,height:deep ? 520:440), radius:CGFloat = 18
        panel.setContentSize(size)
        if let host {
            // Upper part of the main window, like a browser's command bar.
            let f = host.frame
            panel.setFrameOrigin(NSPoint(x:(f.midX-size.width/2).rounded(),y:(f.maxY-size.height-max(70,f.height*0.14)).rounded()))
        } else { panel.center() }
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        let root = Panel(frame:NSRect(origin:.zero,size:size))
        let blur = NSVisualEffectView(frame:root.bounds)
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.maskImage = Self.roundedMask(radius)
        root.addSubview(blur)
        let tint = Panel(frame:root.bounds)
        tint.fill(style.bg.withAlphaComponent(0.8))
        tint.layer?.cornerRadius = radius
        tint.layer?.cornerCurve = .continuous
        tint.layer?.borderWidth = 1
        tint.layer?.borderColor = style.fg.withAlphaComponent(0.14).cgColor
        root.addSubview(tint)
        let w = size.width, h = size.height
        let icon = NSImageView(frame:NSRect(x:22,y:22,width:22,height:22))
        icon.image = NSImage(systemSymbolName:"magnifyingglass",accessibilityDescription:nil)
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize:17,weight:.medium)
        icon.contentTintColor = style.dim
        root.addSubview(icon)
        field.frame = NSRect(x:56,y:18,width:w-78,height:30)
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize:22)
        field.textColor = style.fg
        field.placeholderAttributedString = NSAttributedString(string:commands != nil ? "Search commands":deep ? "Search in notes":"Search notes",
            attributes:[.font:NSFont.systemFont(ofSize:22),.foregroundColor:style.dim.withAlphaComponent(0.7)])
        root.addSubview(field)
        let header = NSTextField(labelWithString:commands != nil ? "Commands":deep ? "Find in Folder":"Notes")
        header.font = .systemFont(ofSize:12.5,weight:.medium)
        header.textColor = style.dim
        header.frame = NSRect(x:20,y:68,width:w-40,height:16)
        root.addSubview(header)
        status = header
        scroll.frame = NSRect(x:8,y:92,width:w-16,height:h-92-56)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.borderType = .noBorder
        table.backgroundColor = .clear
        table.style = .plain
        table.rowHeight = deep ? 56:40
        table.intercellSpacing = .zero
        table.gridStyleMask = []
        table.focusRingType = .none
        table.tableColumns[0].width = w-16
        table.action = #selector(confirm)
        root.addSubview(scroll)
        // Key hints in the bottom corners.
        func keycap(_ text:String,_ x:CGFloat,_ parent:NSView,_ y:CGFloat) -> CGFloat {
            let label = NSTextField(labelWithString:text)
            label.font = .systemFont(ofSize:11.5,weight:.medium)
            label.textColor = style.dim
            label.alignment = .center
            let width = max(22,label.intrinsicContentSize.width+10)
            let cap = Panel(frame:NSRect(x:x,y:y,width:width,height:20))
            cap.fill(style.fg.withAlphaComponent(0.10))
            cap.layer?.cornerRadius = 5
            label.frame = NSRect(x:0,y:3,width:width,height:15)
            cap.addSubview(label)
            parent.addSubview(cap)
            return width
        }
        func caption(_ text:String,_ x:CGFloat,_ parent:NSView,_ y:CGFloat,_ color:NSColor) -> CGFloat {
            let label = NSTextField(labelWithString:text)
            label.font = .systemFont(ofSize:13,weight:.medium)
            label.textColor = color
            let width = ceil(label.intrinsicContentSize.width)+4
            label.frame = NSRect(x:x,y:y,width:width,height:17)
            parent.addSubview(label)
            return width
        }
        let pill = Panel(frame:NSRect(x:w-12-104,y:h-12-34,width:104,height:34))
        pill.fill(style.fg.withAlphaComponent(0.07))
        pill.layer?.cornerRadius = 17
        pill.layer?.borderWidth = 1
        pill.layer?.borderColor = style.fg.withAlphaComponent(0.10).cgColor
        var x:CGFloat = 16
        x += caption(commands == nil ? "Open":"Run",x,pill,8,style.fg)+9
        x += keycap("↩",x,pill,7)+12
        pill.frame = NSRect(x:w-12-x,y:h-12-34,width:x,height:34)
        root.addSubview(pill)
        var left:CGFloat = 20
        left += keycap("↑↓",left,root,h-12-27)+7
        left += caption("Navigate",left,root,h-12-26,style.dim)+16
        left += keycap("esc",left,root,h-12-27)+7
        _ = caption("Close",left,root,h-12-26,style.dim)
        panel.contentView = root
        panel.invalidateShadow()
    }
    func designCell(_ row:Int,width:CGFloat) -> NSView {
        if commands != nil { return commandCell(row,width:width) }
        let style = Style()
        let url = matches[row], path = String(url.path.dropFirst(base.count))
        let folder = (path as NSString).deletingLastPathComponent
        let name = url.deletingPathExtension().lastPathComponent
        let deep = contents != nil, height:CGFloat = deep ? 56:40
        let cell = Panel(frame:NSRect(x:0,y:0,width:width,height:height))
        let icon = NSImageView(frame:NSRect(x:14,y:(height-18)/2,width:18,height:18))
        icon.image = NSImage(systemSymbolName:"doc.text",accessibilityDescription:nil)
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize:14,weight:.medium)
        icon.contentTintColor = style.fg.withAlphaComponent(0.8)
        cell.addSubview(icon)
        let title = NSMutableAttributedString(string:name,attributes:[.font:NSFont.systemFont(ofSize:15),.foregroundColor:style.fg])
        var detail = folder
        if deep, contents!.hits.indices.contains(row) { detail = path+", line "+String(contents!.hits[row].line) }
        if !detail.isEmpty {
            title.append(NSAttributedString(string:"   "+detail,attributes:[.font:NSFont.systemFont(ofSize:14),.foregroundColor:style.dim]))
        }
        let label = NSTextField(labelWithAttributedString:title)
        label.lineBreakMode = .byTruncatingTail
        label.frame = NSRect(x:44,y:deep ? 8:10,width:max(1,width-60),height:20)
        cell.addSubview(label)
        if deep, contents!.hits.indices.contains(row) {
            let sample = NSTextField(labelWithString:contents!.hits[row].snippet)
            sample.font = .systemFont(ofSize:13)
            sample.textColor = style.dim
            sample.lineBreakMode = .byTruncatingTail
            sample.frame = NSRect(x:44,y:29,width:max(1,width-60),height:18)
            cell.addSubview(sample)
        }
        return cell
    }
}
#endif
