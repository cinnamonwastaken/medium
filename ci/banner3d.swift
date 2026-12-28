// Medium's banner as a real 3D scene: cases with thickness, a disc, light from soft boxes, a polished floor.
// Started by ci/banner.py: banner3d <folder with the covers> <picture> <width> <height> <camera x> <camera distance> <height it looks at>
import AppKit
import SceneKit
let a = CommandLine.arguments, art = a[1], out = a[2]
let W = Int(a[3])!, H = Int(a[4])!, camX = Double(a[5])!, camZ = Double(a[6])!, lookY = Double(a[7])!
func col(_ h: Int, _ k: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255)/255, green: CGFloat(h >> 8 & 255)/255, blue: CGFloat(h & 255)/255, alpha: k) }
func image(_ w: Int, _ h: Int, _ d: (CGContext) -> Void) -> NSImage {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    d(c); return NSImage(cgImage: c.makeImage()!, size: NSSize(width: w, height: h)) }
func pic(_ n: String) -> NSImage { NSImage(contentsOfFile: "\(art)/\(n).png")! }
let scene = SCNScene()
// The room: dark plum with a few soft boxes, which is what shines back from plastic and disc.
let room = image(2048, 1024) { c in
    c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [col(0x12080F).cgColor, col(0x4A1C38).cgColor, col(0x2A1026).cgColor] as CFArray, locations: [0, 0.55, 1])!, start: .zero, end: CGPoint(x: 0, y: 1024), options: [])
    func box(_ r: CGRect, _ k: NSColor) { c.saveGState(); c.setShadow(offset: .zero, blur: 70, color: k.cgColor); c.setFillColor(k.cgColor); c.fill(r); c.fill(r); c.restoreGState() }
    box(CGRect(x: 230, y: 560, width: 150, height: 330), col(0xFFF4E6)); box(CGRect(x: 760, y: 800, width: 560, height: 90), col(0xFFE6D6)); box(CGRect(x: 1560, y: 520, width: 110, height: 330), col(0xFF9A8A)); box(CGRect(x: 1840, y: 600, width: 60, height: 240), col(0xB9C8FF)) }
scene.lightingEnvironment.contents = room; scene.lightingEnvironment.intensity = 0.95
func plastic(_ k: NSColor, _ rough: CGFloat) -> SCNMaterial { let m = SCNMaterial(); m.lightingModel = .physicallyBased; m.diffuse.contents = k; m.roughness.contents = rough; m.metalness.contents = 0.0; m.clearCoat.contents = 0.6; m.clearCoatRoughness.contents = 0.12; return m }
func round(_ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ deep: CGFloat, _ cham: CGFloat) -> SCNShape {
    let p = NSBezierPath(roundedRect: NSRect(x: -w/2, y: -h/2, width: w, height: h), xRadius: r, yRadius: r); p.flatness = 0.002
    let s = SCNShape(path: p, extrusionDepth: deep); s.chamferRadius = cham; return s }
let gloss = image(600, 900) { c in
    c.setFillColor(.black); c.fill(CGRect(x: 0, y: 0, width: 600, height: 900))
    c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [0x000000, 0x000000, 0x3A3338, 0x241F24, 0x0A080A, 0x000000].map { col($0).cgColor } as CFArray, locations: [0, 0.5, 0.505, 0.72, 0.9, 1])!, start: CGPoint(x: 560, y: 60), end: CGPoint(x: 60, y: 860), options: [.drawsAfterEndLocation, .drawsBeforeStartLocation]) }
/// Light on a disc: coloured fans that run out from the middle.
let fans = image(1200, 1200) { c in
    let n = 1440; for i in 0..<n { let f = Double(i) / Double(n), g = f * 2 * .pi, e = g + 2 * .pi / Double(n) * 1.5
        func bump(_ at: Double, _ w: Double) -> Double { var d = abs(f - at); d = min(d, 1 - d); return exp(-d * d / w / w) }
        let r = 0.42 * bump(0.07, 0.03) + 0.30 * bump(0.115, 0.03) + 0.42 * bump(0.57, 0.03) + 0.3 * bump(0.615, 0.03)
        let u = 0.42 * bump(0.10, 0.03) + 0.42 * bump(0.60, 0.03), b = 0.45 * bump(0.135, 0.032) + 0.2 * bump(0.07, 0.03) + 0.45 * bump(0.635, 0.032) + 0.2 * bump(0.57, 0.03)
        c.setFillColor(CGColor(srgbRed: r, green: u, blue: b, alpha: 1)); c.move(to: CGPoint(x: 600, y: 600)); c.addLine(to: CGPoint(x: 600 + 860 * cos(g), y: 600 + 860 * sin(g))); c.addLine(to: CGPoint(x: 600 + 860 * cos(e), y: 600 + 860 * sin(e))); c.closePath(); c.fillPath() } }
// One case: a body with a spine, and the printed sleeve behind a clear front.
func box(_ n: String, _ body: Int) -> SCNNode {
    let k = SCNNode(), b = SCNNode(geometry: round(2, 3, 0.07, 0.26, 0.035)); b.geometry!.materials = [plastic(col(body), 0.32)]; k.addChildNode(b)
    let m = SCNMaterial(); m.lightingModel = .physicallyBased; m.diffuse.contents = pic(n); m.diffuse.mipFilter = .linear; m.diffuse.maxAnisotropy = 16; m.roughness.contents = 0.42; m.clearCoat.contents = 0.55; m.clearCoatRoughness.contents = 0.06
    m.emission.contents = pic(n); m.emission.intensity = 0.24
    let pl = SCNPlane(width: 1.86, height: 2.79 * 1.0); pl.cornerRadius = 0.045; pl.cornerSegmentCount = 24; pl.materials = [m]
    let f = SCNNode(geometry: pl); f.position = SCNVector3(0.02, 0, 0.1325); k.addChildNode(f)
    let g = SCNPlane(width: 1.86, height: 2.79); g.cornerRadius = 0.045; g.cornerSegmentCount = 24; let s = SCNMaterial(); s.lightingModel = .constant; s.blendMode = .add; s.writesToDepthBuffer = false; s.diffuse.contents = gloss; g.materials = [s]
    let gn = SCNNode(geometry: g); gn.position = SCNVector3(0.02, 0, 0.1345); k.addChildNode(gn); return k }
func disc(_ n: String) -> SCNNode {
    let R: CGFloat = 1.24, k = SCNNode()
    let print = image(1200, 1200) { c in
        c.addEllipse(in: CGRect(x: 0, y: 0, width: 1200, height: 1200)); c.clip()
        c.draw(pic(n).cgImage(forProposedRect: nil, context: nil, hints: nil)!, in: CGRect(x: -60, y: -420, width: 1320, height: 1980)) }
    let p = NSBezierPath(ovalIn: NSRect(x: -R, y: -R, width: 2*R, height: 2*R)); p.append(NSBezierPath(ovalIn: NSRect(x: -0.1, y: -0.1, width: 0.2, height: 0.2))); p.windingRule = .evenOdd; p.flatness = 0.001
    let edge = SCNNode(geometry: SCNShape(path: p, extrusionDepth: 0.035)); let e = plastic(col(0xE9E4EA), 0.12); e.metalness.contents = 0.85; edge.geometry!.materials = [e]; k.addChildNode(edge)
    func face(_ r: CGFloat, _ hole: CGFloat, _ z: CGFloat, _ m: SCNMaterial) {   // flat ring with the picture laid across the whole disc
        var v: [SCNVector3] = [], t: [CGPoint] = [], i: [Int32] = [], nn: [SCNVector3] = []; let s = 360
        for j in 0...s { let g = CGFloat(j) / CGFloat(s) * 2 * .pi; for q in [hole, r] { v.append(SCNVector3(cos(g)*q, sin(g)*q, z)); t.append(CGPoint(x: 0.5 + cos(g)*q/R/2, y: 0.5 - sin(g)*q/R/2)); nn.append(SCNVector3(0, 0, 1)) } }
        for j in 0..<Int32(s) { let b = j*2; i += [b, b+1, b+3, b, b+3, b+2] }
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: v), SCNGeometrySource(normals: nn), SCNGeometrySource(textureCoordinates: t)], elements: [SCNGeometryElement(indices: i, primitiveType: .triangles)]); g.materials = [m]; k.addChildNode(SCNNode(geometry: g)) }
    let m = SCNMaterial(); m.lightingModel = .physicallyBased; m.diffuse.contents = print; m.diffuse.mipFilter = .linear; m.diffuse.maxAnisotropy = 16; m.metalness.contents = 0.25; m.roughness.contents = 0.22; m.clearCoat.contents = 0.8; m.clearCoatRoughness.contents = 0.04; m.emission.contents = print; m.emission.intensity = 0.14; m.isDoubleSided = true
    face(R - 0.02, 0.3, 0.0185, m)
    let q = SCNMaterial(); q.lightingModel = .constant; q.blendMode = .add; q.writesToDepthBuffer = false; q.diffuse.contents = fans; q.isDoubleSided = true; face(R - 0.02, 0.1, 0.02, q)
    let h = plastic(col(0xF4EEF2), 0.1); h.metalness.contents = 0.7; h.isDoubleSided = true; face(0.285, 0.1, 0.0186, h); return k }
func put(_ n: SCNNode, _ x: Double, _ z: Double, _ turn: Double, y: Double = 1.5) { n.position = SCNVector3(x, y, z); n.eulerAngles = SCNVector3(0, turn * .pi / 180, 0); scene.rootNode.addChildNode(n) }
let hero = box("dunes", 0x2B0F2E); let d = disc("dunes"); d.position = SCNVector3(1.02, 0, -0.06); d.eulerAngles = SCNVector3(0, 0, -0.42); hero.addChildNode(d)
put(hero, 0, 0.55, 17)
put(box("sea", 0x0A1E3A), 2.75, -0.8, -30); put(box("city", 0x1A0B3C), 4.0, -1.6, -34); put(box("space", 0x0B0A1E), 5.2, -2.4, -38)
let floor = SCNFloor(); floor.reflectivity = 0.3; floor.reflectionFalloffEnd = 1.5; floor.reflectionResolutionScaleFactor = 1
let fm = SCNMaterial(); fm.lightingModel = .lambert; fm.diffuse.contents = col(0x34102F); floor.materials = [fm]; scene.rootNode.addChildNode(SCNNode(geometry: floor))
func light(_ t: SCNLight.LightType, _ k: Int, _ i: CGFloat, _ at: SCNVector3, _ to: SCNVector3, shadow: Bool = false, cone: CGFloat = 70) {
    let l = SCNLight(); l.type = t; l.color = col(k); l.intensity = i; l.spotInnerAngle = cone * 0.2; l.spotOuterAngle = cone
    if shadow { l.castsShadow = true; l.shadowMode = .deferred; l.shadowRadius = 14; l.shadowSampleCount = 64; l.shadowMapSize = CGSize(width: 4096, height: 4096); l.shadowColor = NSColor.black.withAlphaComponent(0.55); l.zNear = 1; l.zFar = 40 }
    let n = SCNNode(); n.light = l; n.position = at; scene.rootNode.addChildNode(n); n.look(at: to) }
light(.spot, 0xFFF0E0, 1150, SCNVector3(-3, 9, 11), SCNVector3(1.6, 1.0, -0.6), shadow: true, cone: 110)
light(.spot, 0xFF7A6B, 420, SCNVector3(9, 9, -7), SCNVector3(2, 1.5, -1), cone: 100)
// a glowing wall far behind, so the scene fades into the banner's colours
let wall = SCNPlane(width: 60, height: 30); let wm = SCNMaterial(); wm.lightingModel = .constant; wm.diffuse.contents = image(2048, 1024) { c in
    c.setFillColor(col(0x0D0912).cgColor); c.fill(CGRect(x: 0, y: 0, width: 2048, height: 1024))
    c.drawRadialGradient(CGGradient(colorsSpace: nil, colors: [col(0xA83350).cgColor, col(0x6A2145).cgColor, col(0x2C1230).cgColor, col(0x0D0912).cgColor] as CFArray, locations: [0, 0.3, 0.62, 1])!, startCenter: CGPoint(x: 1130, y: 560), startRadius: 0, endCenter: CGPoint(x: 1130, y: 560), endRadius: 620, options: [.drawsAfterEndLocation]) }
wall.materials = [wm]; let wn = SCNNode(geometry: wall); wn.position = SCNVector3(2, 3.2, -13); scene.rootNode.addChildNode(wn)
scene.fogColor = col(0x2A1028); scene.fogStartDistance = 15; scene.fogEndDistance = 34
let cam = SCNCamera(); cam.fieldOfView = 24; cam.projectionDirection = .vertical; cam.wantsHDR = true; cam.wantsExposureAdaptation = false; cam.exposureOffset = -0.15; cam.bloomIntensity = 0.12; cam.bloomThreshold = 0.9; cam.bloomBlurRadius = 18; cam.screenSpaceAmbientOcclusionIntensity = 0.9; cam.screenSpaceAmbientOcclusionRadius = 0.4; cam.zFar = 60
let cn = SCNNode(); cn.camera = cam; cn.position = SCNVector3(camX, 2.15, camZ); scene.rootNode.addChildNode(cn); cn.look(at: SCNVector3(camX, lookY, 0))
let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil); r.scene = scene; r.pointOfView = cn
let im = r.snapshot(atTime: 0, with: CGSize(width: W, height: H), antialiasingMode: .multisampling4X)
try! NSBitmapImageRep(data: im.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out)); print("rendered", im.size)
