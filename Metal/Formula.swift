#if METAL_EDITOR && !BLIND
import AppKit

// Mask math and wiki syntax before cmark can consume backslashes or underscores.
// Keep line numbers stable so preview cells still point into the source.
final class PreviewTokens {
    struct Token {
        let raw:String, formula:String?, link:String?
        let display:Bool
    }
    private static let syntax = try! NSRegularExpression(pattern:
        #"(?m)^ {0,3}(\x60{3,}|~{3,})[^\n]*\n(?s:.*?)(?:^ {0,3}\1[ \t]*\r?$|\z)|^(?:    |\t)[^\n]*|(\x60+)(?!\x60)(?s:.+?)\2|(?<!\\)(\[\[([^\[\]\n]+)\]\]|\$\$(?s:.+?)\$\$|\\\[(?s:.+?)\\\]|\\\([^\n]+?\\\)|\$(?![\s$])[^$\r\n]+?(?<![\s\\])\$(?!\d))"#)
    private var tokens = [Unicode.Scalar:Token]()
    private var cache = NSCache<NSString,FormulaImage>()
    private var images = [String:FormulaImage]()
    init() { cache.totalCostLimit = 12*1024*1024 }
    func reset() { images.removeAll(); tokens.removeAll(); cache.removeAllObjects() }
    func prepare(_ source:String,style:Style,width:CGFloat) -> String {
        tokens.removeAll(keepingCapacity:true)
        images.removeAll()
        guard source.contains("$") || source.contains("[[") || source.contains("\\(") || source.contains("\\[") else { return source }
        // Preserve user-defined private-use symbols rather than confusing them with placeholders.
        if source.unicodeScalars.contains(where:{ (0xe000..<0xe000+6000).contains(Int($0.value)) }) { return source }
        let str = source as NSString
        var result = "", start = 0, missing = [String](), seen = Set<String>()
        let prefix = "\(style.size),\(style.theme),\(Int(width)):"
        for m in Self.syntax.matches(in:source,range:NSRange(location:0,length:str.length)) where m.range(at:3).location != NSNotFound {
            guard tokens.count < 6000 else { break }
            let raw = str.substring(with:m.range)
            let wiki = m.range(at:4).location == NSNotFound ? nil:str.substring(with:m.range(at:4))
            let block = raw.hasPrefix("$$") || raw.hasPrefix("\\[")
            let n = raw.hasPrefix("$") && !block ? 1:2
            let formula = wiki == nil ? String(raw.dropFirst(n).dropLast(n)).trimmingCharacters(in:.whitespacesAndNewlines):nil
            let id = Unicode.Scalar(0xe000+tokens.count)!
            tokens[id] = Token(raw:raw,formula:formula,link:wiki,display:block)
            result += str.substring(with:NSRange(location:start,length:m.range.location-start))
            result.unicodeScalars.append(id)
            if block { result += String(repeating:"\n",count:raw.filter(\.isNewline).count) }
            start = NSMaxRange(m.range)
            if let formula, seen.count < 256 {
                let key = (block ? "\\displaystyle ":"")+formula
                if seen.insert(key).inserted {
                    if let image = cache.object(forKey:(prefix+key) as NSString) { images[key] = image }
                    else if FormulaImage.allowed(formula) { missing.append(key) }
                }
            }
        }
        guard start > 0 else { return source }
        result += str.substring(from:start)
        if !missing.isEmpty {
            for (key,image) in FormulaImage.typeset(missing,style:style,width:width) {
                cache.setObject(image,forKey:(prefix+key) as NSString,cost:image.cost)
                images[key] = image
            }
        }
        return result
    }
    func parts(_ text:String,_ emit:(String,Token?)->Void) {
        guard !tokens.isEmpty else { emit(text,nil); return }
        let scalars = text.unicodeScalars
        var start = scalars.startIndex
        for i in scalars.indices {
            if let token = tokens[scalars[i]] {
                if start != i { emit(String(scalars[start..<i]),nil) }
                emit(token.raw,token)
                start = scalars.index(after:i)
            }
        }
        if start != scalars.endIndex { emit(String(scalars[start...]),nil) }
    }
    func image(_ token:Token) -> FormulaImage? {
        guard let formula = token.formula else { return nil }
        return images[(token.display ? "\\displaystyle ":"")+formula]
    }
}

// Use the installed BasicTeX/MacTeX engine only on the preview queue.
// Accept a bounded math vocabulary, never arbitrary TeX source or user files.
final class FormulaImage {
    let image:NSImage, depth:CGFloat, cost:Int
    init(_ image:NSImage,_ depth:CGFloat,_ cost:Int) { self.image = image; self.depth = depth; self.cost = cost }
    private static let commands = Set("""
    frac dfrac tfrac binom dbinom tbinom sqrt root left right big Big bigg Bigg bigl bigr Bigl Bigr
    sum prod coprod int iint iiint oint limits nolimits lim limsup liminf max min sup inf log ln exp
    sin cos tan cot sec csc arcsin arccos arctan sinh cosh tanh det dim mod pmod bmod gcd arg
    alpha beta gamma delta epsilon varepsilon zeta eta theta vartheta iota kappa lambda mu nu xi pi varpi
    rho varrho sigma varsigma tau upsilon phi varphi chi psi omega Gamma Delta Theta Lambda Xi Pi Sigma Upsilon Phi Psi Omega
    cdot cdots ldots dots vdots ddots times div pm mp star ast circ bullet oplus otimes odot cap cup bigcap bigcup
    in notin subset subseteq supset supseteq emptyset varnothing forall exists neg land lor wedge vee setminus
    le leq ge geq neq ne approx sim simeq equiv propto ll gg parallel perp mid colon to mapsto rightarrow leftarrow
    Rightarrow Leftarrow leftrightarrow Leftrightarrow implies iff infty partial nabla ell hbar prime top bot angle
    text textrm textbf operatorname mathrm mathit mathbf mathbb mathcal mathsf mathtt mathfrak boldsymbol
    overline underline hat widehat bar vec dot ddot tilde widetilde overbrace underbrace overset underset
    langle rangle lvert rvert vert Vert lVert rVert lfloor rfloor lceil rceil quad qquad displaystyle textstyle
    """.split(whereSeparator:\.isWhitespace).map(String.init))
    private static let env = try! NSRegularExpression(pattern:#"^\\(begin|end)\{(matrix|pmatrix|bmatrix|vmatrix|Vmatrix|cases|aligned|gathered|smallmatrix)\}"#)
    static func allowed(_ s:String) -> Bool {
        guard !s.isEmpty,s.utf8.count <= 2048,!s.contains("^^") else { return false }
        let a = Array(s.utf8)
        var i = 0, depth = 0, stack = [String]()
        while i < a.count {
            let b = a[i]; i += 1
            if b == 92 {
                let start = i
                while i < a.count && ((65...90).contains(a[i]) || (97...122).contains(a[i])) { i += 1 }
                let cmd = String(decoding:a[start..<i],as:UTF8.self)
                if cmd == "begin" || cmd == "end" {
                    let rest = String(decoding:a[(start-1)...],as:UTF8.self)
                    guard let m = env.firstMatch(in:rest,range:NSRange(location:0,length:rest.utf16.count)) else { return false }
                    let name = (rest as NSString).substring(with:m.range(at:2))
                    if cmd == "begin" { stack.append(name) }
                    else if stack.popLast() != name { return false }
                    i = start-1+m.range.length
                } else if cmd.isEmpty {
                    guard i < a.count,"\\{}|,;:! %_#&".utf8.contains(a[i]) else { return false }
                    i += 1
                } else if !commands.contains(cmd) { return false }
            } else if b == 123 { depth += 1 }
            else if b == 125 { depth -= 1 }
            else if b != 10 && b != 13 && b != 9 && (!(32...126).contains(b) || "%#$".utf8.contains(b)) { return false }
            if depth < 0 || depth > 48 || stack.count > 8 { return false }
        }
        return depth == 0 && stack.isEmpty
    }
    static func typeset(_ keys:[String],style:Style,width:CGFloat) -> [String:FormulaImage] {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("LeafMath-"+UUID().uuidString,isDirectory:true)
        let engine = "/Library/TeX/texbin/pdflatex"
        guard FileManager.default.isExecutableFile(atPath:engine) else { return [:] }
        let preamble = #"""
        \documentclass{article}
        \usepackage{amsmath,amssymb}
        \pagestyle{empty}
        \begin{document}
        \pdfhorigin=1pt \pdfvorigin=1pt
        \newcommand{\leaf}[1]{\setbox0=\hbox{$#1$}\pdfpagewidth=\dimexpr\wd0+2pt\relax\pdfpageheight=\dimexpr\ht0+\dp0+2pt\relax\typeout{LEAF:\the\dp0}\shipout\box0}
        """#
        do {
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false)
            defer { try? FileManager.default.removeItem(at:dir) }
            let tex = preamble+"\n"+keys.map { "\\leaf{"+$0+"}" }.joined(separator:"\n")+"\n\\end{document}\n"
            try tex.write(to:dir.appendingPathComponent("eq.tex"),atomically:true,encoding:.utf8)
            let task = Process()
            task.executableURL = URL(fileURLWithPath:engine)
            task.currentDirectoryURL = dir
            task.environment = ["PATH":"/Library/TeX/texbin:/usr/bin:/bin","HOME":dir.path,"openin_any":"p","openout_any":"p"]
            task.arguments = ["-no-shell-escape","-interaction=batchmode","eq.tex"]
            task.standardInput = FileHandle.nullDevice
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            try task.run()
            DispatchQueue.global().asyncAfter(deadline:.now()+4) { [weak task] in if let task,task.isRunning { task.terminate() } }
            task.waitUntilExit()
            guard let doc = CGPDFDocument(dir.appendingPathComponent("eq.pdf") as CFURL),doc.numberOfPages == keys.count else { return [:] }
            let log = try String(contentsOf:dir.appendingPathComponent("eq.log"),encoding:.utf8)
            let depths = log.components(separatedBy:"\n").filter { $0.hasPrefix("LEAF:") }.map { Double($0.dropFirst(5).dropLast(2)) ?? 0 }
            guard depths.count == keys.count else { return [:] }
            var result = [String:FormulaImage](), budget = 16*1024*1024
            for (i,key) in keys.enumerated() {
                guard let page = doc.page(at:i+1) else { continue }
                let size = page.getBoxRect(.mediaBox).size
                let scale = min(style.size/10,width/max(1,size.width))
                let w = Int(ceil(size.width*scale*2)), h = Int(ceil(size.height*scale*2))
                guard w > 0,h > 0,w <= 8192,h <= 4096,w*h*4 <= budget,
                      let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
                ctx.scaleBy(x:scale*2,y:scale*2)
                ctx.drawPDFPage(page)
                ctx.setBlendMode(.sourceIn)
                ctx.setFillColor(style.fg.cgColor)
                ctx.fill(CGRect(origin:.zero,size:size))
                if let cg = ctx.makeImage() {
                    let img = NSImage(cgImage:cg,size:NSSize(width:CGFloat(w)/2,height:CGFloat(h)/2))
                    result[key] = FormulaImage(img,(depths[i]+1)*scale,w*h*4)
                    budget -= w*h*4
                }
            }
            return result
        } catch { return [:] }
    }
}
#endif
