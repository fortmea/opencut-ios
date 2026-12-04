import AVFoundation
import CoreImage
import Vision

/// Follows the most salient subject of a video with Vision, on the device.
enum SubjectTracker {
    enum TrackError: LocalizedError {
        case noVideo
        var errorDescription: String? { "Não foi possível ler o vídeo para seguir o objeto." }
    }

    /// Positions of the subject, sampled `rate` times a second over the clip's source range.
    /// `orientation` is the `CGImagePropertyOrientation` raw value that turns the stored frames upright;
    /// times in the result are seconds after the clip's start on the timeline (source time / `speed`).
    static func track(url: URL, orientation: UInt32, sourceStart: Double, sourceDuration: Double, speed: Double,
                      rate: Double = 10) async throws -> [TrackedBox] {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw TrackError.noVideo }
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: sourceStart, preferredTimescale: 600),
                                       duration: CMTime(seconds: sourceDuration, preferredTimescale: 600))
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? TrackError.noVideo }
        let up = CGImagePropertyOrientation(rawValue: orientation) ?? .up
        let handler = VNSequenceRequestHandler()
        var request: VNTrackObjectRequest?
        var boxes: [TrackedBox] = []
        var nextSample = sourceStart
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard time >= nextSample - 0.001, let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            nextSample = time + 1 / rate
            let local = (time - sourceStart) / speed
            guard let active = request else {
                let start = salientBox(in: buffer, orientation: up) ?? CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4)
                let new = VNTrackObjectRequest(detectedObjectObservation: VNDetectedObjectObservation(boundingBox: start))
                new.trackingLevel = .accurate
                request = new
                boxes.append(TrackedBox(time: local, rect: topLeft(start)))
                continue
            }
            try handler.perform([active], on: buffer, orientation: up)
            if let result = active.results?.first as? VNDetectedObjectObservation, result.confidence > 0.2 {
                active.inputObservation = result
                boxes.append(TrackedBox(time: local, rect: topLeft(result.boundingBox)))
            } else if let last = boxes.last {
                boxes.append(TrackedBox(time: local, rect: last.rect))
            }
        }
        return boxes
    }

    /// Vision uses a bottom-left origin; the model uses top-left.
    private static func topLeft(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: 1 - rect.maxY, width: rect.width, height: rect.height)
    }

    private static func salientBox(in buffer: CVPixelBuffer, orientation: CGImagePropertyOrientation) -> CGRect? {
        let request = VNGenerateAttentionBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: buffer, orientation: orientation)
        guard (try? handler.perform([request])) != nil,
              let object = (request.results?.first)?.salientObjects?.first
        else { return nil }
        return object.boundingBox
    }
}
