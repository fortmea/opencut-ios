import AVFoundation
import CoreImage
import Vision

/// One analysed frame: `time` in seconds of the source file.
struct VisionSample<Value: Sendable>: Sendable {
    let time: Double
    let value: Value
}

/// What auto reframe looks at in a frame (upright picture, 0...1, top-left origin).
struct ReframeObservation: Sendable, Equatable {
    var faces: [CGRect]
    var salient: CGRect?
}

/// Reads upright frames of a video at given times and runs an analysis on each, on the device.
enum VisionSampler {
    /// Frames at `times` (seconds in the file), at most `maximumSize` pixels on their long side, each
    /// handed to `analyse`. A frame that cannot be read or analysed is skipped. `progress` gets 0...1;
    /// cancelling the task throws `CancellationError`.
    static func sample<Value: Sendable>(url: URL, times: [Double], maximumSize: Double = 640,
                                        progress: @escaping @Sendable (Double) -> Void,
                                        analyse: @Sendable (CGImage) throws -> Value) async throws -> [VisionSample<Value>] {
        guard !times.isEmpty else { return [] }
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maximumSize, height: maximumSize)
        let tolerance = CMTime(seconds: 0.05, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        var results: [VisionSample<Value>] = []
        var done = 0
        for await result in generator.images(for: times.map { CMTime(seconds: $0, preferredTimescale: 600) }) {
            try Task.checkCancellation()
            done += 1
            progress(Double(done) / Double(times.count))
            // Same element shape `Exporter` switches on: the requested time names the sample.
            guard case .success(let requested, let image, _) = result else { continue }
            do {
                results.append(VisionSample(time: requested.seconds, value: try analyse(image)))
            } catch {
                continue
            }
        }
        try Task.checkCancellation()
        guard done > 0 else { throw MediaError.unreadable }
        return results.sorted { $0.time < $1.time }
    }
}

/// The Vision requests the analyses use. Rectangles come back normalised to the upright picture with the
/// origin at the top left (Vision's own origin is at the bottom left).
enum VisionDetectors {
    static func faces(in image: CGImage) throws -> [CGRect] {
        let request = VNDetectFaceRectanglesRequest()
        try VNImageRequestHandler(cgImage: image).perform([request])
        return VisionResults.of(request.results, as: VNFaceObservation.self).map { topLeft($0.boundingBox) }
    }

    static func reframe(in image: CGImage) throws -> ReframeObservation {
        let faces = VNDetectFaceRectanglesRequest()
        let saliency = VNGenerateAttentionBasedSaliencyImageRequest()
        try VNImageRequestHandler(cgImage: image).perform([faces, saliency])
        let found = VisionResults.of(faces.results, as: VNFaceObservation.self).map { topLeft($0.boundingBox) }
        let salient = VisionResults.of(saliency.results, as: VNSaliencyImageObservation.self).first?
            .salientObjects?.max { $0.confidence < $1.confidence }
        return ReframeObservation(faces: found, salient: salient.map { topLeft($0.boundingBox) })
    }

    static func topLeft(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: 1 - rect.maxY, width: rect.width, height: rect.height)
    }
}

/// Typed results of a Vision request, whatever element type the SDK declares for `results`.
enum VisionResults {
    static func of<Observation: VNObservation>(_ results: [VNObservation]?, as type: Observation.Type) -> [Observation] {
        (results ?? []).compactMap { $0 as? Observation }
    }
}
