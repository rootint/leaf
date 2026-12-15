#if !BLIND
import AppKit

struct FolderHit {
    let file:URL, range:NSRange, line:Int, snippet:String
}

final class FolderSearch {
    let active:URL?, draft:String?
    var hits = [FolderHit]()
    private var work:BlockOperation?
    private let queue = OperationQueue()
    init(_ note:Note?) {
        active = note?.url
        draft = note?.dirty == true ? note?.editor.string:nil
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
    }
    deinit { work?.cancel() }
    func update(_ picker:Picker) {
        work?.cancel()
        hits = []
        picker.matches = []
        picker.table.reloadData()
        let q = NoteQuery(text:picker.field.stringValue)
        picker.note(q.text.isEmpty ? "Find in Folder":"Searching…")
        guard !q.text.isEmpty else { return }
        let job = BlockOperation()
        work = job
        let paths = picker.files
        job.addExecutionBlock { [weak self,weak job,weak picker,active,draft] in
            var list = [FolderHit]()
            for url in paths {
                guard job?.isCancelled == false else { return }
                if list.count >= 1000 { break }
                autoreleasepool {
                    guard let text = (url.standardizedFileURL.path == active?.path ? draft:nil) ?? (try? String(contentsOf:url,encoding:.utf8)) else { return }
                    let clean = text.utf8.starts(with:[239,187,191]) ? String(text.dropFirst()):text
                    let ranges = q.ranges(in:clean,limit:1000-list.count)
                    if ranges.isEmpty { return }
                    let source = clean as NSString
                    var i = 0, number = 1
                    for r in ranges {
                        while i <= r.location && i < source.length {
                            let line = source.lineRange(for:NSRange(location:i,length:0))
                            if NSMaxRange(line) > r.location { break }
                            i = NSMaxRange(line)
                            number += 1
                        }
                        let line = source.lineRange(for:r)
                        let from = max(line.location,r.location-40)
                        let sample = source.substring(with:NSRange(location:from,length:min(150,NSMaxRange(line)-from)))
                        list.append(FolderHit(file:url,range:r,line:number,snippet:sample.trimmingCharacters(in:.whitespacesAndNewlines)))
                    }
                }
            }
            DispatchQueue.main.async { [weak self,weak picker,list,weak job] in
                guard let self,let picker,let job, self.work === job,!job.isCancelled else { return }
                self.hits = list
                picker.matches = list.map(\.file)
                picker.table.reloadData()
                let label = list.isEmpty ? "No results":list.count == 1000 ? "First 1,000 matches":"\(list.count) matches"
                picker.note("Find in Folder — "+label)
                if !list.isEmpty {
                    picker.table.selectRowIndexes([0],byExtendingSelection:false)
                    picker.table.scrollRowToVisible(0)
                }
            }
        }
        queue.addOperation(job)
    }
}

extension App {
    @objc func findInFolder() {
        if workspaceFree { findInNote(); return }
        let picker = Picker(), contents = FolderSearch(active)
        picker.contents = contents
        if let e = active?.editor, (1...256).contains(e.selectedRange().length) {
            let term = e.buffer.text(e.selectedRange())
            if !term.contains(where:{ $0.isNewline }) { picker.field.stringValue = term }
        }
        guard let file = picker.pick(book.root.url,appearance:window.appearance),
              contents.hits.indices.contains(picker.table.selectedRow) else { return }
        let hit = contents.hits[picker.table.selectedRow]
        if mode == .read { setMode(.write) }
        openNote(file)
        guard active?.url.path == file.standardizedFileURL.path,let e = active?.editor else { return }
        let range = e.buffer.valid(hit.range)
        if e.buffer.text(range).caseInsensitiveCompare(picker.field.stringValue) == .orderedSame {
            e.setSelectedRange(range)
        } else { NSSound.beep() }
    }
}
#endif
