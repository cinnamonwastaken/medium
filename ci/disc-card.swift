// Takes docs/open/disc.png, the picture chats show for a disc's link: swift ci/disc-card.swift http://localhost:<port>/open/#card docs/open/disc.png
import AppKit
import WebKit
let v = WKWebView(frame: CGRect(x: 0, y: 0, width: 1200, height: 630))
v.load(URLRequest(url: URL(string: CommandLine.arguments[1])!))
Task { @MainActor in
    try await Task.sleep(for: .seconds(2))
    let c = WKSnapshotConfiguration(); c.snapshotWidth = 1200
    let i = try await v.takeSnapshot(configuration: c)
    let b = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1200, pixelsHigh: 630, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: b); i.draw(in: CGRect(x: 0, y: 0, width: 1200, height: 630))
    try b.representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[2])); exit(0)
}
NSApplication.shared.run()
