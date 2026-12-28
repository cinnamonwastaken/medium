import AppKit; import Metal
let a = CommandLine.arguments, scene = Int(a[1])!, N = Int(a[2])!, spp = Int(a[3])!, out = a[4], dir = a[5]
var err: Unmanaged<CFError>?; CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../launcher/Resources/Fonts/BricolageGrotesque.ttf").standardizedFileURL as CFURL, .process, &err)
func font(_ s: CGFloat) -> NSFont { NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: "Bricolage Grotesque", NSFontDescriptor.AttributeName(rawValue: "NSCTFontVariationAttribute"): [2003265652: 800]]), size: s)! }
let M = 1024
/// Words as a field of distances, 4 units wide.
func field(_ lines: [(String, CGFloat, CGFloat)]) -> [Float] {
    var px = [UInt8](repeating: 0, count: M * M); let c = CGContext(data: &px, width: M, height: M, bitsPerComponent: 8, bytesPerRow: M, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    for (t, size, y) in lines { let s = NSAttributedString(string: t, attributes: [.font: font(size * 256), .foregroundColor: NSColor.white, .kern: -0.012 * size * 256]); let w = s.size().width; s.draw(at: NSPoint(x: (1024 - w) / 2, y: (y + 2) * 256)) }
    c.flush()
    func edt(_ inside: Bool) -> [Float] { var g = [Float](repeating: 0, count: M * M); for i in 0..<M*M { g[i] = (px[i] > 127) == inside ? 0 : 1e12 }
        func one(_ f: [Float]) -> [Float] { let n = f.count; var d = f, v = [Int](repeating: 0, count: n), z = [Float](repeating: 0, count: n + 1), k = 0; z[0] = -1e20; z[1] = 1e20
            for q in 1..<n { func x(_ k: Int) -> Float { ((f[q] + Float(q*q)) - (f[v[k]] + Float(v[k]*v[k]))) / Float(2*q - 2*v[k]) }; var s = x(k); while s <= z[k] { k -= 1; s = x(k) }; k += 1; v[k] = q; z[k] = s; z[k+1] = 1e20 }
            k = 0; for q in 0..<n { while z[k+1] < Float(q) { k += 1 }; d[q] = Float((q - v[k]) * (q - v[k])) + f[v[k]] }; return d }
        for x in 0..<M { let r = one((0..<M).map { g[$0*M + x] }); for y in 0..<M { g[y*M + x] = r[y] } }
        for y in 0..<M { let r = one(Array(g[y*M..<(y+1)*M])); for x in 0..<M { g[y*M + x] = r[x] } }
        return g.map { min($0.squareRoot(), 2000) } }
    let i = edt(true), o = edt(false); return (0..<M*M).map { k in (i[k] > 0 ? i[k] - 0.5 : 0.5 - o[k]) / 256 }
}
let W: [([(String, CGFloat, CGFloat)], [(String, CGFloat, CGFloat)], [(String, CGFloat, CGFloat)])] = [
    ([("4 FPS", 0.78, -1.44)], [("IT’S CINEMATIC", 0.44, -1.92)], []),
    ([("NOT A BUG.", 0.50, -1.29)], [("SKILL ISSUE.", 0.55, -1.87)], []),
    ([("WORKS FINE", 0.52, -1.33)], [("ON MY MACHINE", 0.42, -1.85)], []),
    ([("LAST ROUND", 0.52, -1.44)], [("(SAID 5 HOURS AGO)", 0.32, -1.87)], [("04:37", 0.34, -1.205)]),
    ([("COMPILING SHADERS", 0.335, -1.42)], [("3 OF 48,291", 0.50, -1.92)], [])]
let w = W[scene % 100 == 30 ? 4 : scene & 3], f1 = field(w.0), f2 = field(w.1), f3 = field(w.2)
let dev = MTLCreateSystemDefaultDevice()!, lib = try! dev.makeLibrary(source: String(contentsOfFile: dir + "/shader.metal", encoding: .utf8), options: nil), pipe = try! dev.makeComputePipelineState(function: lib.makeFunction(name: "trace")!), q = dev.makeCommandQueue()!
func tex(_ n: Int, _ f: MTLPixelFormat, _ use: MTLTextureUsage) -> MTLTexture { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: n, height: n, mipmapped: false); d.usage = use; d.storageMode = .shared; return dev.makeTexture(descriptor: d)! }
let words = tex(M, .rgba32Float, .shaderRead); var t = [Float](repeating: 0, count: M*M*4); for i in 0..<M*M { t[i*4] = f1[i]; t[i*4+1] = f2[i]; t[i*4+2] = f3[i] }
words.replace(region: MTLRegionMake2D(0, 0, M, M), mipmapLevel: 0, withBytes: &t, bytesPerRow: M * 16)
struct U { var s, w, h, f: Int32 }
func draw(_ kind: Int, _ file: String) {
let acc = tex(N, .rgba32Float, [.shaderRead, .shaderWrite]); let start = Date()
for f in 0..<spp { let c = q.makeCommandBuffer()!, e = c.makeComputeCommandEncoder()!; var u = U(s: Int32(kind), w: Int32(N), h: Int32(N), f: Int32(f)); e.setComputePipelineState(pipe); e.setBytes(&u, length: 16, index: 0); e.setTexture(words, index: 0); e.setTexture(acc, index: 1)
    e.dispatchThreads(MTLSize(width: N, height: N, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1)); e.endEncoding(); c.commit(); c.waitUntilCompleted(); if let x = c.error { print("GPU", x); exit(1) } }
var px = [Float](repeating: 0, count: N*N*4); acc.getBytes(&px, bytesPerRow: N*16, from: MTLRegionMake2D(0, 0, N, N), mipmapLevel: 0)
var o = [UInt8](repeating: 0, count: N*N*4); func tone(_ x: Float) -> Float { let v = x * 0.80; let y = (v * (2.51*v + 0.03)) / (v * (2.43*v + 0.59) + 0.14); return pow(min(max(y, 0), 1), 1/2.2) }
for i in 0..<N*N { let al = min(px[i*4+3] / Float(spp), 1); if al < 0.004 { continue }; for k in 0..<3 { o[i*4+k] = UInt8(tone(px[i*4+k] / Float(spp) / al) * al * 255) }; o[i*4+3] = UInt8(al * 255) }
let im = CGContext(data: &o, width: N, height: N, bitsPerComponent: 8, bytesPerRow: N*4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
try! NSBitmapImageRep(cgImage: im).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: file)); print(scene, String(format: "%.1f s", -start.timeIntervalSinceNow))
}
if out.contains("%d") { for t in stride(from: 0, to: 24, by: 1) { draw(scene + t * 100, out.replacingOccurrences(of: "%d", with: String(format: "%02d", t))) } } else { draw(scene, out) }
