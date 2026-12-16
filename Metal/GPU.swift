import AppKit
import Metal
import QuartzCore

typealias Vec4 = SIMD4<Float>
extension NSColor {
    var rgba: Vec4 {
        let c = usingColorSpace(.sRGB) ?? .white
        return Vec4(Float(c.redComponent),Float(c.greenComponent),Float(c.blueComponent),Float(c.alphaComponent))
    }
}
struct Tile {
    var rect:Vec4
    var uv:Vec4
    var color:Vec4
    init(_ x:Float,_ y:Float,_ w:Float,_ h:Float,_ color:Vec4,uv:Vec4 = Vec4(0,0,1,1)) {
        rect = Vec4(x,y,w,h)
        self.color = color
        self.uv = uv
    }
}
struct GlyphKey: Hashable {
    let font:NSFont
    let glyph:CGGlyph
}
struct Stamp {
    let uv:Vec4
    let dx,dy:Float
    let colored:Bool
}

// The atlas is shared across documents. New glyphs occupy unused regions.
// On rotation allocate a fresh texture so existing commands can finish reading.
final class Atlas {
    let device:MTLDevice
    var texture:MTLTexture!
    var stamps = [GlyphKey:Stamp]()
    var scale:CGFloat = 0
    var generation = 0
    var width = 1024
    private var x = 2, y = 0, shelf = 1
    var overflow = false
    init(_ device:MTLDevice) { self.device = device }

    func prepare(_ factor:CGFloat) {
        guard scale != factor || overflow else { return }
        if overflow { width = min(4096,width*2) }
        generation += 1
        scale = factor
        overflow = false
        stamps.removeAll(keepingCapacity:true)
        x = 2; y = 0; shelf = 1
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:width,height:width,mipmapped:false)
        d.storageMode = .shared
        d.usage = .shaderRead
        texture = device.makeTexture(descriptor:d)!
        var white:UInt32 = 0xffffffff
        texture.replace(region:MTLRegionMake2D(0,0,1,1),mipmapLevel:0,withBytes:&white,bytesPerRow:4)
    }
    func glyph(_ id:CGGlyph, font:NSFont) -> Stamp? {
        let key = GlyphKey(font:font,glyph:id)
        if let prior = stamps[key] { return prior }
        let ct = font as CTFont
        var glyph = id
        let box = CTFontGetBoundingRectsForGlyphs(ct,.horizontal,&glyph,nil,1)
        if box.isEmpty || !box.width.isFinite || !box.height.isFinite {
            let empty = Stamp(uv:.zero,dx:0,dy:0,colored:false)
            stamps[key] = empty
            return empty
        }
        let left = floor(box.minX*scale)-2, bottom = floor(box.minY*scale)-2
        let top = ceil(box.maxY*scale)+2, right = ceil(box.maxX*scale)+2
        let w = Int(right-left), h = Int(top-bottom)
        guard w > 0,h > 0,w <= width,h <= width else { return nil }
        if x+w > width { y += shelf; x = 0; shelf = 0 }
        guard y+h <= width else { overflow = true; return nil }
        guard let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                                  space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setAllowsFontSmoothing(false)
        ctx.setShouldSmoothFonts(false)
        ctx.setShouldAntialias(true)
        ctx.setFillColor(red:1,green:1,blue:1,alpha:1)
        ctx.scaleBy(x:scale,y:scale)
        var at = CGPoint(x:-left/scale,y:-bottom/scale)
        CTFontDrawGlyphs(ct,&glyph,&at,1,ctx)
        texture.replace(region:MTLRegionMake2D(x,y,w,h),mipmapLevel:0,withBytes:ctx.data!,bytesPerRow:w*4)
        let result = Stamp(uv:Vec4(Float(x),Float(y),Float(w),Float(h)),dx:Float(left),dy:Float(-top),
                           colored:font.fontName.contains("Emoji"))
        x += w
        shelf = max(shelf,h)
        stamps[key] = result
        return result
    }
}

final class Painter {
    static let shared = Painter()
    let device:MTLDevice
    let queue:MTLCommandQueue
    let pipeline:MTLRenderPipelineState
    let atlas:Atlas
    private var free = [MTLBuffer]()
    var completed = 0
    var submitted = 0
    var error:String?
    var onPresent:((Double)->Void)?
    private init() {
        guard let gpu = MTLCreateSystemDefaultDevice(),let q = gpu.makeCommandQueue() else { fatalError("Metal device unavailable") }
        device = gpu
        queue = q
        atlas = Atlas(gpu)
        do {
            let url = Bundle.main.url(forResource:"Leaf",withExtension:"metal")!
            let lib = try gpu.makeLibrary(source:String(contentsOf:url,encoding:.utf8),options:nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = lib.makeFunction(name:"textVertex")
            descriptor.fragmentFunction = lib.makeFunction(name:"textFragment")
            let target = descriptor.colorAttachments[0]!
            target.pixelFormat = .bgra8Unorm
            target.isBlendingEnabled = true
            target.sourceRGBBlendFactor = .one
            target.sourceAlphaBlendFactor = .one
            target.destinationRGBBlendFactor = .oneMinusSourceAlpha
            target.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipeline = try gpu.makeRenderPipelineState(descriptor:descriptor)
        } catch { fatalError("Leaf shader: \(error)") }
    }
    func submit(_ layer:CAMetalLayer,_ tiles:[Tile],bg:Vec4,_ ready:@escaping ()->Void) -> Bool {
        guard let drawable = layer.nextDrawable(), let cmd = queue.makeCommandBuffer() else { return false }
        let pass = MTLRenderPassDescriptor()
        let target = pass.colorAttachments[0]!
        target.texture = drawable.texture
        target.loadAction = .clear
        target.clearColor = MTLClearColorMake(Double(bg.x),Double(bg.y),Double(bg.z),1)
        target.storeAction = .store
        let bytes = tiles.count * MemoryLayout<Tile>.stride
        let buf:MTLBuffer
        if let index = free.firstIndex(where:{ $0.length >= bytes }) {
            buf = free.remove(at:index)
        } else {
            guard let b = device.makeBuffer(length:max(65536,bytes),options:.storageModeShared) else { return false }
            buf = b
        }
        guard let enc = cmd.makeRenderCommandEncoder(descriptor:pass) else { return false }
        if bytes > 0 {
            tiles.withUnsafeBytes { src in _ = memcpy(buf.contents(),src.baseAddress!,bytes) }
            var size = SIMD2<Float>(Float(drawable.texture.width),Float(drawable.texture.height))
            enc.setRenderPipelineState(pipeline)
            enc.setVertexBuffer(buf,offset:0,index:0)
            enc.setVertexBytes(&size,length:MemoryLayout<SIMD2<Float>>.stride,index:1)
            enc.setFragmentTexture(atlas.texture,index:0)
            enc.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4,instanceCount:tiles.count)
        }
        enc.endEncoding()
        submitted += 1
        if let callback = onPresent {
            drawable.addPresentedHandler { shown in
                let t = shown.presentedTime
                DispatchQueue.main.async { callback(t) }
            }
        }
        cmd.addCompletedHandler { [weak self] task in
            let problem = task.error?.localizedDescription
            DispatchQueue.main.async {
                if let self {
                    if self.free.count < 3 { self.free.append(buf) }
                    self.completed += 1
                    if let problem { self.error = problem }
                }
                ready()
            }
        }
        if layer.presentsWithTransaction {
            cmd.commit()
            cmd.waitUntilScheduled()
            drawable.present()
        } else {
            cmd.present(drawable)
            cmd.commit()
        }
        return true
    }
}
