import AppKit
import CoreVideo
import IOSurface
import VideoToolbox

/// Pictures in memory that the window server reads directly. An ordinary picture on a layer is copied first: it takes twice the
/// memory and some milliseconds of the main thread (40 covers in a test: 330 instead of 163 MB, 117 instead of 1 ms).
enum SharedPixels {
    private nonisolated(unsafe) static let key = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)

    /// Tests: as if macOS had no shared memory to give.
    nonisolated(unsafe) static var refused = false

    /// Draws into shared memory. The picture can be used like any other, `contents` finds the memory behind it, and SwiftUI's `Image`
    /// shows it without a copy too: that knows the memory only when VideoToolbox made the picture (200 posters in a test: 362 MB, now 185).
    static func picture(_ width: Int, _ height: Int, space: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!, _ draw: (CGContext) -> Void) -> CGImage? {
        guard !refused, width > 0, height > 0 else { return nil }
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
        guard let b = made, let s = CVPixelBufferGetIOSurface(b)?.takeUnretainedValue(), CVPixelBufferLockBaseAddress(b, []) == kCVReturnSuccess else { return nil }
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue, row = CVPixelBufferGetBytesPerRow(b)
        let c = CGContext(data: CVPixelBufferGetBaseAddress(b), width: width, height: height, bitsPerComponent: 8, bytesPerRow: row, space: space, bitmapInfo: info)
        if let c, let start = CVPixelBufferGetBaseAddress(b) { memset(start, 0, row * height); draw(c); c.flush() }
        CVPixelBufferUnlockBaseAddress(b, [])
        // The colours: for the layer that shows the memory, and for the picture made from it.
        CVBufferSetAttachment(b, kCVImageBufferCGColorSpaceKey, space, .shouldPropagate)
        if let profile = space.copyPropertyList() { IOSurfaceSetValue(s, "IOSurfaceColorSpace" as CFString, profile) }
        var cg: CGImage?
        guard c != nil, VTCreateCGImageFromCVPixelBuffer(b, options: nil, imageOut: &cg) == noErr, let cg else { return nil }
        objc_setAssociatedObject(cg, key, unsafeBitCast(s, to: IOSurface.self), .OBJC_ASSOCIATION_RETAIN)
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
