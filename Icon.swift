import AppKit
for base in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = base * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x: CGFloat(n)/1024, y: CGFloat(n)/1024)
        let bg = NSBezierPath(roundedRect: NSRect(x: 92,y: 92,width: 840,height: 840), xRadius: 194,yRadius: 194)
        NSGradient(starting: NSColor(srgbRed: 0.13, green: 0.16, blue: 0.24, alpha: 1), ending: NSColor(srgbRed: 0.23, green: 0.28, blue: 0.39, alpha: 1))!.draw(in: bg,angle: 90)
        let paper = NSBezierPath()
        paper.move(to: NSPoint(x: 277, y: 242))
        paper.line(to: NSPoint(x: 277, y: 583))
        paper.curve(to: NSPoint(x: 498,y: 782),controlPoint1: NSPoint(x: 277,y: 706),controlPoint2: NSPoint(x: 354,y: 782))
        paper.line(to: NSPoint(x: 747,y: 782))
        paper.line(to: NSPoint(x: 747,y: 440))
        paper.curve(to: NSPoint(x: 526,y: 242),controlPoint1: NSPoint(x: 747,y: 316),controlPoint2: NSPoint(x: 670,y: 242))
        paper.close()
        NSGradient(starting: NSColor(srgbRed: 0.52, green: 0.7, blue: 1, alpha: 1), ending: NSColor(srgbRed: 0.91, green: 0.95, blue: 1, alpha: 1))!.draw(in: paper,angle: 70)
        NSColor(srgbRed: 0.16, green: 0.2, blue: 0.31, alpha: 1).setFill()
        for i in 0...2 { NSBezierPath(roundedRect: NSRect(x: 377,y: 598-i*105,width: i==2 ? 156:270,height: 40),xRadius:20,yRadius:20).fill() }
        try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]+"/icon_\(base)x\(base)"+(scale==2 ? "@2x":"")+".png"))
    }
}
var contents = Data()
func be(_ count:Int) -> Data { var length = UInt32(count).bigEndian; return withUnsafeBytes(of: &length) { Data($0) } }
for (n,code) in [(16,"icp4"),(32,"icp5"),(128,"ic07"),(256,"ic08"),(512,"ic09"),(1024,"ic10")] {
    let path = n == 1024 ? "icon_512x512@2x.png" : "icon_\(n)x\(n).png"
    let bytes = try! Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]+"/"+path))
    contents += Data(code.utf8)+be(bytes.count+8)+bytes
}
try! (Data("icns".utf8)+be(contents.count+8)+contents).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
