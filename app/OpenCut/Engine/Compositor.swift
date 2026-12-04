import AVFoundation
import CoreImage
import ImageIO

/// The custom video compositor. AVFoundation calls it on its own threads for every frame of the
/// preview and of the export; it draws the frame with `FrameRenderer`.
final class Compositor: NSObject, AVVideoCompositing, @unchecked Sendable {
    private let context: CIContext
    private let caches = RenderCaches()
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    override init() {
        context = CIContext(options: [.cacheIntermediates: false, .name: "OpenCut.Compositor"])
        super.init()
    }

    var sourcePixelBufferAttributes: [String: any Sendable]? {
        [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]
    }

    var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] {
        [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]
    }

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        guard let instruction = request.videoCompositionInstruction as? RenderInstruction,
              let output = request.renderContext.newPixelBuffer()
        else {
            request.finish(with: CompositorError.noOutputBuffer)
            return
        }
        let size = request.renderContext.size
        let renderer = FrameRenderer(size: size, caches: caches)
        let image = renderer.render(plan: instruction.plan, time: request.compositionTime.seconds) { trackID in
            request.sourceFrame(byTrackID: trackID)
        }
        context.render(image, to: output, bounds: CGRect(origin: .zero, size: size), colorSpace: colorSpace)
        request.finish(withComposedVideoFrame: output)
    }

    func cancelAllPendingVideoCompositionRequests() {}
}

enum CompositorError: Error {
    case noOutputBuffer
}

/// Images that are expensive to make and the same for many frames. Shared by one compositor's
/// rendering threads.
final class RenderCaches: @unchecked Sendable {
    private struct TextKey: Hashable {
        let text: String
        let style: TextStyle
        let height: Int
        let revealed: Int
        let highlighted: Int
        let highlightColor: RGBA?
    }

    private let lock = NSLock()
    private var photos: [URL: CIImage] = [:]
    private var texts: [TextKey: CIImage] = [:]
    private var cubes: [ChromaKey: Data] = [:]
    let segmenter = Segmenter()

    /// A photo, upright and at most 4096 pixels on its long side.
    func photo(_ url: URL) -> CIImage? {
        lock.lock()
        if let cached = photos[url] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 4096,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = CIImage(cgImage: cgImage)
        lock.lock()
        if photos.count > 32 { photos.removeAll() }
        photos[url] = image
        lock.unlock()
        return image
    }

    /// Rendered text at a canvas height, with `reveal` of its characters visible.
    func text(_ item: TextItem, canvasHeight: CGFloat, reveal: Double, highlighted: Int = 0) -> CIImage? {
        let total = item.text.count
        let revealed = reveal >= 1 ? total : Int((Double(total) * max(0, reveal)).rounded(.down))
        let key = TextKey(text: item.text, style: item.style, height: Int(canvasHeight.rounded()), revealed: revealed,
                          highlighted: highlighted, highlightColor: highlighted > 0 ? item.karaoke : nil)
        lock.lock()
        if let cached = texts[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        guard let cgImage = TextRasterizer.image(for: item, canvasHeight: canvasHeight, revealedCharacters: revealed, highlightedCharacters: highlighted) else { return nil }
        let image = CIImage(cgImage: cgImage)
        lock.lock()
        if texts.count > 256 { texts.removeAll() }
        texts[key] = image
        lock.unlock()
        return image
    }

    func chromaCube(_ key: ChromaKey) -> Data {
        lock.lock()
        defer { lock.unlock() }
        if let cached = cubes[key] { return cached }
        let data = ChromaKeyer.cubeData(for: key)
        if cubes.count > 16 { cubes.removeAll() }
        cubes[key] = data
        return data
    }
}
