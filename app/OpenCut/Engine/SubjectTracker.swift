import AVFoundation
import CoreImage
import Vision

/// Follows the most salient subject of a video with Vision, on the device.
enum SubjectTracker {
    enum TrackError: LocalizedError {
        case noVideo
        var errorDescription: String? { "Não foi possível ler o vídeo para seguir o objeto." }
    }

    /// Positions of the subject, sampled `rate` times a second from `sourceFrom` to `sourceTo` (seconds in
    /// the file). `orientation` is the `CGImagePropertyOrientation` raw value that turns the stored frames
    /// upright. `box` is the subject's starting rectangle at `sourceFrom`, normalised to the upright picture
    /// with the origin at the top left. `localTime` turns a source time into seconds after the clip's start
    /// on the timeline (it knows about speed and speed curves). `progress` gets 0...1; cancelling the task
    /// stops the reader and throws `CancellationError`.
    static func track(url: URL, orientation: UInt32, sourceFrom: Double, sourceTo: Double, box: CGRect,
                      localTime: @Sendable (Double) -> Double, rate: Double = 10,
                      progress: @Sendable (Double) -> Void = { _ in }) async throws -> [TrackedBox] {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw TrackError.noVideo }
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: sourceFrom, preferredTimescale: 600),
                                       duration: CMTime(seconds: max(0.1, sourceTo - sourceFrom), preferredTimescale: 600))
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? TrackError.noVideo }
        defer { if reader.status == .reading { reader.cancelReading() } }
        let up = CGImagePropertyOrientation(rawValue: orientation) ?? .up
        let handler = VNSequenceRequestHandler()
        var request: VNTrackObjectRequest?
        var boxes: [TrackedBox] = []
        var nextSample = sourceFrom
        let span = max(0.1, sourceTo - sourceFrom)
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard time >= nextSample - 0.001, let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            nextSample = time + 1 / rate
            progress(min(1, max(0, (time - sourceFrom) / span)))
            let local = localTime(time - sourceFrom)
            guard let active = request else {
                let new = VNTrackObjectRequest(detectedObjectObservation: VNDetectedObjectObservation(boundingBox: visionRect(box)))
                new.trackingLevel = .accurate
                request = new
                boxes.append(TrackedBox(time: local, rect: box))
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
        try Task.checkCancellation()
        progress(1)
        return boxes
    }

    /// The model's top-left rectangle in Vision's bottom-left space.
    private static func visionRect(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: 1 - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Vision uses a bottom-left origin; the model uses top-left.
    private static func topLeft(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: 1 - rect.maxY, width: rect.width, height: rect.height)
    }
}
