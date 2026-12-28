import AppKit
import IOSurface

/// Pictures in memory that the window server reads directly. An ordinary picture on a layer is copied first: it takes twice the
/// memory and some milliseconds of the main thread (40 covers in a test: 330 instead of 163 MB, 117 instead of 1 ms).
enum SharedPixels {
    private nonisolated(unsafe) static let key = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)

    /// Tests: as if macOS had no shared memory to give.
    nonisolated(unsafe) static var refused = false

    /// Draws into shared memory. The picture can be used like any other; `contents` finds the memory behind it.
    static func picture(_ width: Int, _ height: Int, space: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!, _ draw: (CGContext) -> Void) -> CGImage? {
        guard !refused, width > 0, height > 0,
              let s = IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4, .pixelFormat: 0x42475241 /* BGRA */]) else { return nil }
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue, size = s.bytesPerRow * height
        s.lock(options: [], seed: nil)
        let c = CGContext(data: s.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: s.bytesPerRow, space: space, bitmapInfo: info)
        if let c { memset(s.baseAddress, 0, size); draw(c); c.flush() }
        s.unlock(options: [], seed: nil)
        if let profile = space.copyPropertyList() { IOSurfaceSetValue(unsafeBitCast(s, to: IOSurfaceRef.self), "IOSurfaceColorSpace" as CFString, profile) }
        guard c != nil,
              let p = CGDataProvider(dataInfo: Unmanaged.passRetained(s).toOpaque(), data: s.baseAddress, size: size, releaseData: { i, _, _ in Unmanaged<IOSurface>.fromOpaque(i!).release() }),
              let cg = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: s.bytesPerRow, space: space,
                               bitmapInfo: CGBitmapInfo(rawValue: info), provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        objc_setAssociatedObject(cg, key, s, .OBJC_ASSOCIATION_RETAIN)
        return cg
    }

    /// The same picture in shared memory, or itself when that does not work.
    static func moved(_ cg: CGImage) -> CGImage {
        let space = cg.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        return picture(cg.width, cg.height, space: space) { $0.setBlendMode(.copy); $0.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height)) } ?? cg
    }

    /// What a layer should show for a picture.
    static func contents(_ cg: CGImage?) -> Any? { cg.map { objc_getAssociatedObject($0, key) ?? $0 } }
    static func contents(_ image: NSImage?) -> Any? { image.flatMap { objc_getAssociatedObject($0, key) ?? contents($0.cgImage(forProposedRect: nil, context: nil, hints: nil)) } }
    /// An `NSImage` hands out copies of its picture, which know nothing of the memory.
    static func image(_ cg: CGImage) -> NSImage {
        let i = NSImage(cgImage: cg, size: .zero)
        if let s = objc_getAssociatedObject(cg, key) { objc_setAssociatedObject(i, key, s, .OBJC_ASSOCIATION_RETAIN) }
        return i
    }
}
