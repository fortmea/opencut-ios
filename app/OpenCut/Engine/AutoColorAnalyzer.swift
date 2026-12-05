import AVFoundation
import CoreImage
import ImageIO

/// Reads a few frames of a clip and asks Core Image for its automatic enhancement filters, on the
/// device. The filters are returned as plain values (`AutoFilterReading`); `AutoColor` maps them.
enum AutoColorAnalyzer {
    /// One list of filters per frame looked at.
    static func readings(url: URL, isPhoto: Bool, times: [Double]) async throws -> [[AutoFilterReading]] {
        if isPhoto {
            guard let image = photo(url) else { throw MediaError.unreadable }
            return [readings(of: image)]
        }
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 640)
        let tolerance = CMTime(seconds: 0.25, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        var result: [[AutoFilterReading]] = []
        for await frame in generator.images(for: times.map { CMTime(seconds: $0, preferredTimescale: 600) }) {
            try Task.checkCancellation()
            guard let image = try? frame.image else { continue }
            result.append(readings(of: CIImage(cgImage: image)))
        }
        guard !result.isEmpty else { throw MediaError.unreadable }
        return result
    }

    /// The photo upright and at most 1024 px, as the renderer reads it.
    private static func photo(_ url: URL) -> CIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return CIImage(cgImage: image)
    }

    /// The suggested filters of one frame, with their number and vector inputs.
    static func readings(of image: CIImage) -> [AutoFilterReading] {
        image.autoAdjustmentFilters().map { filter in
            var reading = AutoFilterReading(name: filter.name)
            for key in filter.inputKeys where key != kCIInputImageKey {
                let value = filter.value(forKey: key)
                if let vector = value as? CIVector {
                    reading.vectors[key] = (0 ..< vector.count).map { Double(vector.value(at: $0)) }
                } else if let number = value as? NSNumber {
                    reading.scalars[key] = number.doubleValue
                }
            }
            return reading
        }
    }
}
