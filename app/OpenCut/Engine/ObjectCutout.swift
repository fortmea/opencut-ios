import CoreImage
import CoreVideo
import Foundation
import Vision

/// Removes the background behind any foreground object (animals, things, people) with Vision's
/// foreground instance masks, on the device. With picks, only the objects under them stay.
final class ObjectSegmenter: @unchecked Sendable {
    /// What a mask depends on, so a paused frame redrawn after an unrelated change (a slider, a text)
    /// reuses it instead of running Vision again.
    struct Key: Hashable {
        let clip: UUID
        /// Source time in milliseconds.
        let time: Int
        let width: Int
        let height: Int
        let crop: Crop
        let rotationSteps: Int
        let flipH: Bool
        let flipV: Bool
        let chromaKey: ChromaKey?
        let stabilized: Bool
        let picks: [CutoutPoint]
    }

    static let cacheLimit = 4

    private let lock = NSLock()
    private let request = VNGenerateForegroundInstanceMaskRequest()
    private var masks: [Key: CIImage] = [:]
    private var order: [Key] = []

    /// `image` with everything but the chosen objects transparent. `picks` are in the shown picture
    /// (0...1, top-left origin); empty keeps every object.
    func cutOut(_ image: CIImage, picks: [CGPoint], key: Key) -> CIImage {
        guard image.extent.width >= 2, image.extent.height >= 2 else { return image }
        lock.lock()
        defer { lock.unlock() }
        let mask: CIImage
        if let cached = masks[key] {
            mask = cached
        } else {
            guard let made = makeMask(for: image, picks: picks) else { return image }
            mask = made
            masks[key] = made
            order.append(key)
            if order.count > Self.cacheLimit { masks[order.removeFirst()] = nil }
        }
        return image.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: CIImage.empty(),
            kCIInputMaskImageKey: mask,
        ])
    }

    /// The mask of the chosen objects, fitted to the image's extent; nil when Vision fails (the picture
    /// then stays whole). A frame without objects gives a black mask (all transparent).
    private func makeMask(for image: CIImage, picks: [CGPoint]) -> CIImage? {
        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        let extent = image.extent
        let empty = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 1)).cropped(to: extent)
        guard let observation = VisionResults.of(request.results, as: VNInstanceMaskObservation.self).first else { return empty }
        var keep = observation.allInstances
        if !picks.isEmpty, let labels = Self.labels(of: observation.instanceMask) {
            let chosen = Cutout.instances(in: labels, picks: picks).intersection(keep)
            if !chosen.isEmpty { keep = chosen }
        }
        guard !keep.isEmpty,
              let buffer = try? observation.generateScaledMaskForImage(forInstances: keep, from: handler)
        else { return empty }
        var mask = CIImage(cvPixelBuffer: buffer)
        guard mask.extent.width > 0, mask.extent.height > 0 else { return empty }
        mask = mask.transformed(by: CGAffineTransform(scaleX: extent.width / mask.extent.width,
                                                      y: extent.height / mask.extent.height))
        mask = mask.transformed(by: CGAffineTransform(translationX: extent.minX - mask.extent.minX,
                                                      y: extent.minY - mask.extent.minY))
        return mask
    }

    /// The instance labels of a mask buffer (one byte per pixel); nil for any other pixel format.
    static func labels(of buffer: CVPixelBuffer) -> LabelMap? {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent8 else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        var labels = [UInt8](repeating: 0, count: width * height)
        for row in 0 ..< height {
            for column in 0 ..< width {
                labels[row * width + column] = bytes[row * rowBytes + column]
            }
        }
        return LabelMap(width: width, height: height, labels: labels)
    }
}

extension ObjectSegmenter.Key {
    /// The key for `clip`'s frame at `sourceTime` (seconds in the file) of a picture `size` pixels big.
    init(clip: Clip, sourceTime: Double, size: CGSize) {
        self.init(clip: clip.id, time: Int((sourceTime * 1000).rounded()), width: Int(size.width), height: Int(size.height),
                  crop: clip.crop, rotationSteps: clip.rotationSteps, flipH: clip.flipH, flipV: clip.flipV,
                  chromaKey: clip.chromaKey, stabilized: clip.stabilization != nil, picks: clip.cutoutPicks ?? [])
    }
}
