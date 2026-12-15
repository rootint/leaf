import AppKit

extension App {
    func test() {
        let log = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("TrialCheck.log")
        func record(_ text:String) { try? (text+"\n").write(to:log,atomically:true,encoding:.utf8) }
        record("Running")
        guard let n = active,book.root.url.lastPathComponent.hasPrefix("LeafCheck-") else { exit(4) }
        let editor = n.editor
        var seen = Set<Int>()
        var count = 0
        var expected = editor.string
        var initial = editor.selectedRange()
        let run = Timer(timeInterval:0.25,repeats:true) { timer in
            let target = (count%3)+1
            if count == 3 { self.toggleFocus() }
            if count == 6 { self.toggleFocus(); self.toggleSplit() }
            if count < 3 {
                self.trials.selectedSegment = target-1
                self.selectTrial()
            } else { self.nextTrial() }
            let actual = editor.liveVariant()
            guard self.window.firstResponder === editor.input, actual >= 0,
                  actual == Int(Trials.order[target-1]), self.trials.selectedSegment == target-1,
                  editor.string == expected, editor.selectedRange() == initial,
                  let input = editor.input as? NSTextInputClient else { record("FAIL switch"); exit(5) }
            seen.insert(actual)
            let sample = "Hello ➜ 🦋 "
            expected = (expected as NSString).replacingCharacters(in:initial,with:sample)
            input.insertText(sample,replacementRange:initial)
            initial = editor.selectedRange()
            guard editor.string == expected,n.dirty else { record("FAIL edit"); exit(6) }
            count += 1
            guard count == 9 else { return }
            timer.invalidate()
            DispatchQueue.main.asyncAfter(deadline:.now()+2.1) {
                guard seen.count == 3, Painter.shared.completed > 0, Painter.shared.error == nil,
                      self.reader != nil, !n.dirty,
                      (try? String(contentsOf:n.url,encoding:.utf8)) == expected else { record("FAIL final"); exit(7) }
                record("PASS Three distinct configurations, stable assignment, nine switches, focus, selection, text input, split preview, autosave.")
                try? fm.removeItem(at:n.url)
                if (try? fm.contentsOfDirectory(atPath:self.book.root.url.path))?.isEmpty == true { try? fm.removeItem(at:self.book.root.url) }
                exit(0)
            }
        }
        RunLoop.main.add(run,forMode:.common)
    }
}
