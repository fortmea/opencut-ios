import AVFoundation
import CoreImage
import Vision

/// Steadies shaky video: the camera's path is measured frame to frame with Vision's image
/// registration (on the device), smoothed, and each frame is moved by the difference.
enum Stabilizer {
    static let analysisRate = 20.0
    /// Frames are enlarged a little so the moved picture never shows an empty edge.
    static let zoom = 1.1

    /// Measures the clip's source range. `progress` receives 0...1.
    static func analyse(_ url: URL, start: Double, duration: Double, strength: Double = 0.5,
                        progress: @escaping @Sendable (Double) -> Void) async throws -> ClipStabilization {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 480, height: 480)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5 / analysisRate, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5 / analysisRate, preferredTimescale: 600)
        let count = max(2, Int(duration * analysisRate))
        let times = (0 ..< count).map { CMTime(seconds: start + Double($0) / analysisRate, preferredTimescale: 600) }

        var previous: CGImage?
        var shifts: [(Double, Double)] = [(0, 0)]
        var done = 0
        for await result in generator.images(for: times) {
            try Task.checkCancellation()
            done += 1
            progress(Double(done) / Double(count))
            guard let image = try? result.image else {
                if previous != nil { shifts.append((0, 0)) }
                continue
            }
            if let reference = previous {
                shifts.append(try shift(from: reference, to: image))
            }
            previous = image
        }
        guard shifts.count > 2 else { throw MediaError.unreadable }
        return ClipStabilization(start: start, rate: analysisRate, zoom: zoom,
                                 corrections: corrections(forShifts: shifts, window: max(2, Int(analysisRate * (0.4 + strength * 1.6)))))
    }

    /// How far the picture moved from `reference` to `image`, as fractions of its size
    /// (x to the right, y upward).
    static func shift(from reference: CGImage, to image: CGImage) throws -> (Double, Double) {
        let request = VNTranslationalImageRegistrationRequest(targetedCGImage: image)
        let handler = VNImageRequestHandler(cgImage: reference)
        try handler.perform([request])
        guard let result = request.results?.first as? VNImageTranslationAlignmentObservation else { return (0, 0) }
        // The transform moves `image` onto `reference`, so the picture itself moved the other way.
        return (-Double(result.alignmentTransform.tx) / Double(reference.width),
                -Double(result.alignmentTransform.ty) / Double(reference.height))
    }

    /// From the movement between consecutive frames: how much to move each frame so the path
    /// becomes its moving average over `window` frames.
    static func corrections(forShifts shifts: [(Double, Double)], window: Int) -> [Correction] {
        var path: [(Double, Double)] = []
        var x = 0.0
        var y = 0.0
        for shift in shifts {
            x += shift.0
            y += shift.1
            path.append((x, y))
        }
        return path.indices.map { index in
            let from = max(0, index - window)
            let to = min(path.count - 1, index + window)
            let count = Double(to - from + 1)
            let meanX = path[from ... to].reduce(0) { $0 + $1.0 } / count
            let meanY = path[from ... to].reduce(0) { $0 + $1.1 } / count
            return Correction(x: Float(meanX - path[index].0), y: Float(meanY - path[index].1))
        }
    }

    /// Moves and enlarges one frame; `sourceTime` is the time in the source file.
    static func apply(_ stabilization: ClipStabilization, to image: CIImage, sourceTime: Double) -> CIImage {
        let move = stabilization.correction(at: sourceTime)
        let extent = image.extent
        guard extent.width > 0, extent.height > 0 else { return image }
        let transform = CGAffineTransform(translationX: -extent.midX, y: -extent.midY)
            .concatenating(CGAffineTransform(scaleX: stabilization.zoom, y: stabilization.zoom))
            .concatenating(CGAffineTransform(translationX: extent.midX + move.x * extent.width, y: extent.midY + move.y * extent.height))
        return image.transformed(by: transform).cropped(to: extent)
    }
}
