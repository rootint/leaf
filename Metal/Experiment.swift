#if EXPERIMENT
import AppKit

// Leaf Metal Experimental: design ideas on trial, on top of the Design look.
// A readable centred column, a quiet footer with the note's path and length,
// the note as a sheet on a darker desk, and a calmer sidebar.

final class ExperimentParts {
    let footer = Panel(), rule = Panel()
    let crumb = NSTextField(labelWithString:""), stats = NSTextField(labelWithString:"")
    var timer:Timer?
    var ticket = 0
}

extension App {
    func buildExperiment() {
        let x = lab
        for label in [x.crumb,x.stats] {
            label.font = .systemFont(ofSize:11.5)
            label.lineBreakMode = .byTruncatingHead
            x.footer.addSubview(label)
        }
        x.stats.alignment = .right
        x.stats.font = .monospacedDigitSystemFont(ofSize:11.5,weight:.regular)
        x.footer.addSubview(x.rule)
        canvas.addSubview(x.footer,positioned:.below,relativeTo:design.frame)
        book.hideExtensions = true
    }
    func refreshExperiment() {
        let x = lab, d = design
        if x.footer.superview == nil { buildExperiment() }
        x.footer.fill(style.bg)
        x.rule.fill(style.fg.withAlphaComponent(0.06))
        x.stats.textColor = style.dim.withAlphaComponent(0.85)
        // The sheet has a soft shadow instead of a drawn outline.
        d.frame.hairline = style.fg.withAlphaComponent(style.dark ? 0.06:0.08)
        d.card.layer?.masksToBounds = false
        d.card.layer?.shadowColor = NSColor.black.cgColor
        d.card.layer?.shadowOpacity = style.dark ? 0.45:0.12
        d.card.layer?.shadowRadius = 12
        d.card.layer?.shadowOffset = CGSize(width:0,height:-3)
        // Section labels as small capitals.
        func caps(_ text:String) -> NSAttributedString {
            NSAttributedString(string:text.uppercased(),attributes:[.font:NSFont.systemFont(ofSize:10.5,weight:.semibold),
                .kern:0.9,.foregroundColor:style.dim.withAlphaComponent(0.8)])
        }
        d.section.attributedStringValue = caps("Tabs")
        folderTitle.attributedStringValue = caps(book.root.url.lastPathComponent)
        x.crumb.attributedStringValue = crumbText()
        scheduleStats(now:true)
    }
    // The note's place in the folder, with the note itself emphasised.
    private func crumbText() -> NSAttributedString {
        let text = NSMutableAttributedString()
        guard let url = active?.url, !showingPage else { return text }
        var parts = [String]()
        let root = book.root.url.standardizedFileURL.path, path = url.standardizedFileURL.path
        if isDraft(url) { parts = ["Not saved yet"] }
        else if !workspaceFree && path.hasPrefix(root+"/") {
            parts = [book.root.url.lastPathComponent]+path.dropFirst(root.count+1).split(separator:"/").dropLast().map(String.init)
        } else { parts = [url.deletingLastPathComponent().lastPathComponent] }
        let font = NSFont.systemFont(ofSize:11.5)
        for part in parts {
            text.append(NSAttributedString(string:part,attributes:[.font:font,.foregroundColor:style.dim.withAlphaComponent(0.75)]))
            text.append(NSAttributedString(string:"   ›   ",attributes:[.font:font,.foregroundColor:style.dim.withAlphaComponent(0.45)]))
        }
        text.append(NSAttributedString(string:url.deletingPathExtension().lastPathComponent,
            attributes:[.font:NSFont.systemFont(ofSize:11.5,weight:.medium),.foregroundColor:style.fg.withAlphaComponent(0.8)]))
        return text
    }
    // Lay out the footer at the bottom of the sheet. Returns the height it takes.
    func arrangeFooter(_ card:NSRect) -> CGFloat {
        let x = lab
        let shown = !focusVisible && !showingPage && active != nil
        x.footer.isHidden = !shown
        guard shown else { return 0 }
        let height:CGFloat = 30
        x.footer.frame = NSRect(x:card.minX,y:card.maxY-height,width:card.width,height:height)
        fit(x.footer,card)
        x.rule.frame = NSRect(x:0,y:0,width:card.width,height:1)
        let right = min(260,max(120,card.width*0.4))
        x.stats.frame = NSRect(x:card.width-right-18,y:8,width:right,height:15)
        x.crumb.frame = NSRect(x:18,y:8,width:max(1,card.width-right-54),height:15)
        return height
    }
    // Count off the main thread, after typing pauses.
    func scheduleStats(now:Bool = false) {
        let x = lab
        x.timer?.invalidate()
        x.timer = Timer.scheduledTimer(withTimeInterval:now ? 0:0.4,repeats:false) { [weak self] _ in self?.countWords() }
    }
    private func countWords() {
        let x = lab
        guard let n = active, !showingPage else { x.stats.stringValue = ""; return }
        x.ticket += 1
        let ticket = x.ticket, text = n.editor.string
        DispatchQueue.global(qos:.utility).async { [weak self] in
            var words = 0
            text.enumerateSubstrings(in:text.startIndex...,options:[.byWords,.substringNotRequired]) { _,_,_,_ in words += 1 }
            let minutes = max(1,Int((Double(words)/230).rounded()))
            let count = NumberFormatter.localizedString(from:NSNumber(value:words),number:.decimal)
            let line = words == 0 ? "Empty":"\(count) \(words == 1 ? "word":"words")      \(minutes) min read"
            DispatchQueue.main.async {
                guard let self, self.lab.ticket == ticket else { return }
                self.lab.stats.stringValue = line
            }
        }
    }
}
#endif
