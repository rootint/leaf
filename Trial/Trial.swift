import AppKit
import QuartzCore

enum Trials {
    static var number = 1
    static let order:[UInt8] = {
        guard let url = Bundle.main.url(forResource:"Trial",withExtension:"dat"),
              let data = try? Data(contentsOf:url), data.sorted() == [0,1,2] else {
            fatalError("Missing or invalid trial assignment")
        }
        return Array(data)
    }()
}

// Each switch transfers only the document, selection and viewport. The inactive
// renderer is released and never receives keystrokes or paints in the background.
final class TrialEditor: NSView, NSTextViewDelegate, NSTextStorageDelegate {
    private let file:URL
    private var style:Style
    private var native:NativeEditor?
    private var paper:NSScrollView?
    private var gpu:Editor?
    private let highlighter = Highlighter()
    private var current = 0
    var onChange:(()->Void)?
    var onScroll:(()->Void)?
    var onEscape:(()->Void)?
    var input:NSView { if let native { return native }; return gpu! }
    var string:String { native?.string ?? gpu!.string }
    var textContainerInset = NSSize(width:28,height:24) {
        didSet {
            native?.textContainerInset = textContainerInset
            gpu?.textContainerInset = textContainerInset
        }
    }
    var scrollFraction:CGFloat {
        if let n = native,let p = paper {
            return (p.contentView.bounds.minY / max(1,n.frame.height-p.contentSize.height)).clamped(0...1)
        }
        return gpu?.scrollFraction ?? 0
    }
    override var isFlipped:Bool { true }
    init(_ text:String,_ style:Style,_ file:URL) {
        self.style = style
        self.file = file
        super.init(frame:NSRect(x:0,y:0,width:800,height:580))
        install(Trials.number,text:text)
    }
    required init?(coder:NSCoder) { fatalError() }

    private func install(_ number:Int,text:String) {
        let kind = Trials.order[number-1]
        current = number
        if kind == 0 {
            let view = NativeEditor(usingTextLayoutManager:true)
            highlighter.reset()
            view.note = file
            view.configure(text,paint:highlighter)
            view.applyStyle(style,paint:highlighter)
            view.textContainerInset = textContainerInset
            view.setSelectedRange(NSRange(location:0,length:0))
            let scroll = makeScroll(view)
            scroll.frame = bounds
            scroll.autoresizingMask = [.width,.height]
            scroll.contentView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self,selector:#selector(didScroll),name:NSView.boundsDidChangeNotification,object:scroll.contentView)
            native = view
            paper = scroll
            view.onEscape = { [weak self] in self?.onEscape?() }
            view.delegate = self
            view.textStorage?.delegate = self
            addSubview(scroll)
        } else {
            let view = Editor(text,style)
            view.note = file
            view.setDisplaySync(kind == 1)
            view.frame = bounds
            view.textContainerInset = textContainerInset
            view.autoresizingMask = [.width,.height]
            view.onChange = { [weak self] in self?.onChange?() }
            view.onScroll = { [weak self] in self?.onScroll?() }
            view.onEscape = { [weak self] in self?.onEscape?() }
            gpu = view
            addSubview(view)
        }
    }
    func showTrial(_ number:Int) {
        guard number != current else { return }
        unmarkText()
        let selection = selectedRange(), progress = scrollFraction, text = string
        if window?.firstResponder === input { window?.makeFirstResponder(nil) }
        if let p = paper {
            NotificationCenter.default.removeObserver(self,name:NSView.boundsDidChangeNotification,object:p.contentView)
            native?.delegate = nil
            native?.textStorage?.delegate = nil
            p.removeFromSuperview()
            paper = nil
            native = nil
        }
        gpu?.removeFromSuperview()
        gpu = nil
        install(number,text:text)
        if let p = paper,let n = native {
            n.setSelectedRange(selection)
            p.layoutSubtreeIfNeeded()
            p.contentView.scroll(to:NSPoint(x:0,y:progress*max(0,n.frame.height-p.contentSize.height)))
            p.reflectScrolledClipView(p.contentView)
        } else if let g = gpu {
            g.scrollY = progress*g.maxY
            g.setSelectedRange(selection)
        }
        scrollRangeToVisible(selection)
    }
    func apply(_ value:Style) {
        style = value
        native?.applyStyle(value,paint:highlighter)
        gpu?.apply(value)
    }
    func hasMarkedText() -> Bool { native?.hasMarkedText() ?? gpu?.hasMarkedText() ?? false }
    func unmarkText() {
        guard hasMarkedText() else { return }
        native?.unmarkText()
        gpu?.unmarkText()
    }
    func selectedRange() -> NSRange { native?.selectedRange() ?? gpu!.selectedRange() }
    func scrollRangeToVisible(_ r:NSRange) {
        native?.scrollRangeToVisible(r)
        gpu?.scrollRangeToVisible(r)
    }
    @objc private func didScroll() { onScroll?() }
    func textDidChange(_ notification:Notification) { onChange?() }
    func textStorage(_ storage:NSTextStorage,didProcessEditing editedMask:NSTextStorageEditActions,range:NSRange,changeInLength delta:Int) {
        guard editedMask.contains(.editedCharacters) else { return }
        let pos = storage.mutableString.lineRange(for:NSRange(location:min(range.location,storage.length),length:0)).location
        highlighter.reset(from:pos)
    }

    // Test the actual live AppKit and CAMetalLayer properties, not just the tag.
    func liveVariant() -> Int {
        if let n = native, n.textLayoutManager != nil, gpu == nil { return 0 }
        if let g = gpu, let layer = g.layer as? CAMetalLayer, native == nil { return layer.displaySyncEnabled ? 1:2 }
        return -1
    }
}

extension App {
    func installTrials() {
        trialLabel.font = .systemFont(ofSize:11,weight:.semibold)
        top.addSubview(trialLabel)
        trials.segmentCount = 3
        trials.segmentStyle = .rounded
        trials.trackingMode = .selectOne
        trials.font = .monospacedDigitSystemFont(ofSize:13,weight:.medium)
        trials.focusRingType = .none
        trials.setAccessibilityLabel("Typing test")
        trials.target = self
        trials.action = #selector(selectTrial)
        for i in 0..<3 {
            trials.setLabel(String(i+1),forSegment:i)
            trials.setWidth(33,forSegment:i)
            trials.setToolTip("Test \(i+1)   ⌘\(i+1)",forSegment:i)
        }
        trials.selectedSegment = Trials.number-1
        top.addSubview(trials)
        trialBadge.alignment = .center
        trialBadge.font = .monospacedDigitSystemFont(ofSize:13,weight:.semibold)
        trialBadge.isHidden = true
        canvas.addSubview(trialBadge)
    }
    @objc func selectTrial() { chooseTrial(trials.selectedSegment+1) }
    @objc func selectTrialMenu(_ sender:NSMenuItem) { chooseTrial(sender.tag) }
    @objc func nextTrial() { chooseTrial(Trials.number%3+1) }
    func chooseTrial(_ number:Int) {
        guard (1...3).contains(number) else { return }
        Trials.number = number
        trials.selectedSegment = number-1
        active?.editor.showTrial(number)
        if mode == .read && !focus { setMode(.write) } else { takeFocus() }
        syncScroll()
        badgeTimer?.invalidate()
        trialBadge.isHidden = !focus
        if focus {
            trialBadge.stringValue = "Test \(number)"
            trialBadge.textColor = style.accent
            badgeTimer = Timer.scheduledTimer(withTimeInterval:0.85,repeats:false) { [weak self] _ in self?.trialBadge.isHidden = true }
        }
    }
}
