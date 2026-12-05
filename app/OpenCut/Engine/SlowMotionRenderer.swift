import AVFoundation
import Foundation

enum SlowMotionError: LocalizedError {
    case tooManyFrames

    var errorDescription: String? {
        switch self {
        case .tooManyFrames: String(localized: "Este clipe já tem quadros demais para ficar mais lento assim.")
        }
    }
}

/// Smooth slow motion (053): writes the part of a video between `start` and `start + duration` as a new
/// high frame rate file, like the slow-motion videos the camera records. Between each pair of original
/// frames it adds `factor - 1` frames made by the interpolation model, so the file lasts as long as the
/// source part but has `factor` times more frames; the clip then plays it `factor` times slower and every
/// picture on screen is a real or a made frame. The original sound is copied as is (the clip's speed
/// slows it with the pitch kept, as for any slowed clip). At most 1920 pixels on the long side.
enum SlowMotionRenderer {
    static func render(_ url: URL, start: Double, duration: Double, factor: Int, model installed: InstalledModel,
                       into folder: URL, progress: @Sendable (Double) -> Void) async throws -> MediaRef {
        try Task.checkCancellation()
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw MediaError.noVideo }
        let (natural, transform, frameRate) = try await track.load(.naturalSize, .preferredTransform, .nominalFrameRate)
        if frameRate > 0, InterpolationPlan.outputFrameRate(sourceFrameRate: Double(frameRate), factor: factor)
            > InterpolationPlan.maxOutputFrameRate {
            throw SlowMotionError.tooManyFrames
        }
        let scale = min(1, 1920 / max(natural.width, natural.height))
        let width = Int((natural.width * scale / 2).rounded()) * 2
        let height = Int((natural.height * scale / 2).rounded()) * 2
        let interpolator = try FrameInterpolator(model: installed, frame: PixelSize(width: width, height: height))

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = UUID().uuidString
        let video = folder.appendingPathComponent("\(name)-video.mov")
        let target = folder.appendingPathComponent("\(name).mov")
        do {
            try await writeFrames(asset: asset, track: track, transform: transform, width: width, height: height,
                                  start: start, duration: duration, factor: factor, interpolator: interpolator,
                                  to: video, progress: progress)
            try Task.checkCancellation()
            if let audio = try await asset.loadTracks(withMediaType: .audio).first {
                try await addSound(from: audio, start: start, duration: duration, video: video, to: target)
                try? FileManager.default.removeItem(at: video)
            } else {
                try FileManager.default.moveItem(at: video, to: target)
            }
            try Task.checkCancellation()
            var ref = try await MediaImporter.probe(target, kind: .video)
            ref.displayName = "Câmera lenta \(factor)×"
            return ref
        } catch {
            // A cancelled or failed render leaves no file behind.
            try? FileManager.default.removeItem(at: video)
            try? FileManager.default.removeItem(at: target)
            if Task.isCancelled { throw CancellationError() }
            throw error
        }
    }

    /// Output time of a frame: seconds from the start of the part, on a time scale that divides the usual
    /// frame durations (1/24, 1/25, 1/30, 1001/30000, 1/60 s...) by 2, 4 and 8 exactly.
    static func outputTime(_ seconds: Double) -> CMTime {
        CMTime(seconds: max(0, seconds), preferredTimescale: 240_000)
    }

    private static func writeFrames(asset: AVURLAsset, track: AVAssetTrack, transform: CGAffineTransform,
                                    width: Int, height: Int, start: Double, duration: Double, factor: Int,
                                    interpolator: FrameInterpolator, to url: URL,
                                    progress: @Sendable (Double) -> Void) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        // HEVC copes better with high frame rates; H.264 where the encoder is missing.
        let hevc: [String: Any] = [AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: width, AVVideoHeightKey: height]
        let h264: [String: Any] = [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height]
        let input = AVAssetWriterInput(mediaType: .video,
                                       outputSettings: writer.canApply(outputSettings: hevc, forMediaType: .video) ? hevc : h264)
        input.transform = transform
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)

        let reader = try AVAssetReader(asset: asset)
        let end = start + duration
        reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                       end: CMTime(seconds: end, preferredTimescale: 600))
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        reader.add(output)

        guard writer.startWriting() else { throw writer.error ?? MediaError.unreadable }
        writer.startSession(atSourceTime: .zero)
        guard reader.startReading() else {
            writer.cancelWriting()
            throw reader.error ?? MediaError.unreadable
        }

        func append(_ buffer: CVPixelBuffer, at seconds: Double) async throws {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(2))
            }
            if !adaptor.append(buffer, withPresentationTime: outputTime(seconds)) {
                throw writer.error ?? MediaError.unreadable
            }
        }

        do {
            var previous: (buffer: CVPixelBuffer, time: Double)?
            while let sample = output.copyNextSampleBuffer() {
                try Task.checkCancellation()
                let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds - start
                guard time >= -1e-6, time < duration - 1e-6, let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
                if let previous, time > previous.time {
                    try await append(previous.buffer, at: previous.time)
                    let between = InterpolationPlan.between(previous.time, time, factor: factor)
                    guard let pool = adaptor.pixelBufferPool else { throw MediaError.unreadable }
                    let frames = try interpolator.interpolate(previous.buffer, buffer, timesteps: between.map(\.timestep), pool: pool)
                    for (frame, planned) in zip(frames, between) {
                        try await append(frame, at: planned.time)
                    }
                } else if previous != nil {
                    continue
                }
                previous = (buffer: buffer, time: max(0, time))
                progress(min(1, max(0, time / max(duration, 0.001))))
            }
            if reader.status == .failed { throw reader.error ?? MediaError.unreadable }
            guard let last = previous else { throw MediaError.noVideo }
            try await append(last.buffer, at: last.time)
            input.markAsFinished()
            writer.endSession(atSourceTime: outputTime(max(duration, last.time + 0.001)))
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                writer.finishWriting { continuation.resume() }
            }
            guard writer.status == .completed else { throw writer.error ?? MediaError.unreadable }
            progress(1)
        } catch {
            if reader.status == .reading { reader.cancelReading() }
            if writer.status == .writing { writer.cancelWriting() }
            throw error
        }
    }

    /// Copies the frames of `video` and the source sound between `start` and `start + duration` into `target`
    /// (no re-encoding).
    private static func addSound(from audio: AVAssetTrack, start: Double, duration: Double,
                                 video: URL, to target: URL) async throws {
        let frames = AVURLAsset(url: video)
        guard let picture = try await frames.loadTracks(withMediaType: .video).first else { throw MediaError.noVideo }
        let (pictureRange, pictureTransform) = try await picture.load(.timeRange, .preferredTransform)
        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let audioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw MediaError.unreadable }
        try videoTrack.insertTimeRange(pictureRange, of: picture, at: .zero)
        videoTrack.preferredTransform = pictureTransform
        let audioRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                     duration: CMTime(seconds: duration, preferredTimescale: 600))
        try audioTrack.insertTimeRange(audioRange, of: audio, at: .zero)
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw MediaError.unreadable
        }
        try await session.export(to: target, as: .mov)
    }
}
