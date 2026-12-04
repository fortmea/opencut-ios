import AVFoundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers

/// A `CGImage` handed between threads (Core Graphics images are immutable).
struct SendableImage: @unchecked Sendable {
    let image: CGImage
}

enum MediaError: LocalizedError {
    case unsupported(String)
    case unreadable
    case noVideo

    var errorDescription: String? {
        switch self {
        case .unsupported(let name): String(localized: "Formato não suportado: \(name)")
        case .unreadable: "Não foi possível ler o arquivo."
        case .noVideo: "O arquivo não tem vídeo."
        }
    }
}

/// Copies files into a project's media folder and reads what the editor needs from them.
enum MediaImporter {
    /// Copies (or moves) `source` into `folder` under a new unique name and probes it.
    /// What a file is, from its extension; nil when the app cannot use it.
    static func kind(of url: URL) -> MediaKind? {
        let type = UTType(filenameExtension: url.pathExtension.lowercased())
        if type?.conforms(to: .movie) == true || type?.conforms(to: .video) == true {
            return .video
        } else if type?.conforms(to: .image) == true {
            return .photo
        } else if type?.conforms(to: .audio) == true {
            return .audio
        }
        return nil
    }

    static func importFile(_ source: URL, into folder: URL, move: Bool = false) async throws -> MediaRef {
        guard let kind = kind(of: source) else {
            throw MediaError.unsupported(source.lastPathComponent)
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let ext = source.pathExtension.isEmpty ? (kind == .photo ? "jpg" : "mov") : source.pathExtension.lowercased()
        let target = folder.appendingPathComponent("\(UUID().uuidString).\(ext)")
        if move {
            try FileManager.default.moveItem(at: source, to: target)
        } else {
            try FileManager.default.copyItem(at: source, to: target)
        }
        var ref = try await probe(target, kind: kind)
        ref.displayName = source.deletingPathExtension().lastPathComponent
        return ref
    }

    static func probe(_ url: URL, kind: MediaKind) async throws -> MediaRef {
        switch kind {
        case .photo:
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Double,
                  let height = properties[kCGImagePropertyPixelHeight] as? Double
            else { throw MediaError.unreadable }
            let orientation = (properties[kCGImagePropertyOrientation] as? UInt32) ?? 1
            let turned = orientation >= 5
            return MediaRef(fileName: url.lastPathComponent, kind: .photo,
                            width: turned ? height : width, height: turned ? width : height,
                            duration: 0, hasAudio: false)
        case .video:
            let asset = AVURLAsset(url: url)
            let duration = try await asset.load(.duration).seconds
            guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw MediaError.noVideo }
            let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
            let hasAudio = !(try await asset.loadTracks(withMediaType: .audio)).isEmpty
            let oriented = natural.applying(transform)
            return MediaRef(fileName: url.lastPathComponent, kind: .video,
                            width: abs(oriented.width), height: abs(oriented.height),
                            duration: duration, hasAudio: hasAudio,
                            orientation: orientation(of: transform).rawValue)
        case .audio:
            let asset = AVURLAsset(url: url)
            let duration = try await asset.load(.duration).seconds
            guard duration > 0 else { throw MediaError.unreadable }
            return MediaRef(fileName: url.lastPathComponent, kind: .audio, width: 0, height: 0,
                            duration: duration, hasAudio: true)
        }
    }

    /// The orientation that turns a track's stored pixels upright.
    static func orientation(of transform: CGAffineTransform) -> CGImagePropertyOrientation {
        let angle = Int((atan2(transform.b, transform.a) * 180 / .pi).rounded())
        let mirrored = transform.a * transform.d - transform.b * transform.c < 0
        switch ((angle % 360) + 360) % 360 {
        case 90: return mirrored ? .leftMirrored : .right
        case 180: return mirrored ? .downMirrored : .down
        case 270: return mirrored ? .rightMirrored : .left
        default: return mirrored ? .upMirrored : .up
        }
    }
}

/// Frames, waveforms, freeze frames and reversed clips, made on the device.
enum MediaTools {
    /// Evenly spaced frames of a video for the timeline.
    static func frames(of url: URL, from start: Double, duration: Double, count: Int, height: CGFloat) async -> [SendableImage] {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: height * 2, height: height)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
        var images: [SendableImage] = []
        for index in 0 ..< max(1, count) {
            let seconds = start + duration * (Double(index) + 0.5) / Double(max(1, count))
            if let result = try? await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)) {
                images.append(SendableImage(image: result.image))
            }
        }
        return images
    }

    /// A small upright version of a photo.
    static func thumbnail(ofPhoto url: URL, maxPixels: Int) -> SendableImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { SendableImage(image: $0) }
    }

    /// Peak levels (0...1) of an audio file, `perSecond` values per second.
    static func waveform(of url: URL, perSecond: Int = 20) async -> [Float] {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset)
        else { return [] }
        let sampleRate = 8000
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ])
        reader.add(output)
        guard reader.startReading() else { return [] }
        let window = max(1, sampleRate / perSecond)
        var peaks: [Float] = []
        var current: Int16 = 0
        var counted = 0
        while let sample = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            var data = [Int16](repeating: 0, count: length / 2)
            data.withUnsafeMutableBytes { pointer in
                if let base = pointer.baseAddress {
                    CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: base)
                }
            }
            for value in data {
                let magnitude = value == Int16.min ? Int16.max : abs(value)
                if magnitude > current { current = magnitude }
                counted += 1
                if counted >= window {
                    peaks.append(Float(current) / Float(Int16.max))
                    current = 0
                    counted = 0
                }
            }
        }
        return peaks
    }

    /// Saves the frame of a video at `seconds` as a JPEG in `folder`.
    static func freezeFrame(of url: URL, at seconds: Double, into folder: URL) async throws -> MediaRef {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let image = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent("\(UUID().uuidString).jpg")
        guard let destination = CGImageDestinationCreateWithURL(target as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw MediaError.unreadable
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw MediaError.unreadable }
        var ref = try await MediaImporter.probe(target, kind: .photo)
        ref.displayName = "Congelado"
        return ref
    }

    /// Writes the part of a video between `start` and `start + duration` backwards (no sound),
    /// at most 1920 pixels on its long side. Reads short chunks from the end so memory stays low.
    static func reversed(_ url: URL, start: Double, duration: Double, into folder: URL,
                         progress: @Sendable (Double) -> Void) async throws -> MediaRef {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw MediaError.noVideo }
        let (natural, transform, frameRate) = try await track.load(.naturalSize, .preferredTransform, .nominalFrameRate)
        let scale = min(1, 1920 / max(natural.width, natural.height))
        let width = Int((natural.width * scale / 2).rounded()) * 2
        let height = Int((natural.height * scale / 2).rounded()) * 2

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent("\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: target, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
        ])
        input.transform = transform
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? MediaError.unreadable }
        writer.startSession(atSourceTime: .zero)

        let chunk = 0.5
        let frameDuration = 1 / Double(frameRate > 0 ? frameRate : 30)
        var chunkEnd = start + duration
        var written = 0
        while chunkEnd > start + 1e-6 {
            try Task.checkCancellation()
            let chunkStart = max(start, chunkEnd - chunk)
            let reader = try AVAssetReader(asset: asset)
            reader.timeRange = CMTimeRange(start: CMTime(seconds: chunkStart, preferredTimescale: 600),
                                           end: CMTime(seconds: chunkEnd, preferredTimescale: 600))
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
            ])
            reader.add(output)
            guard reader.startReading() else { throw reader.error ?? MediaError.unreadable }
            var buffers: [CVPixelBuffer] = []
            while let sample = output.copyNextSampleBuffer() {
                let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                if time >= chunkStart - 1e-6, time < chunkEnd - 1e-6, let buffer = CMSampleBufferGetImageBuffer(sample) {
                    buffers.append(buffer)
                }
            }
            for buffer in buffers.reversed() {
                while !input.isReadyForMoreMediaData {
                    try await Task.sleep(for: .milliseconds(2))
                }
                let time = CMTime(seconds: Double(written) * frameDuration, preferredTimescale: 600)
                if !adaptor.append(buffer, withPresentationTime: time) {
                    throw writer.error ?? MediaError.unreadable
                }
                written += 1
            }
            progress(min(1, (start + duration - chunkStart) / max(duration, 0.001)))
            chunkEnd = chunkStart
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: Double(written) * frameDuration, preferredTimescale: 600))
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writer.finishWriting { continuation.resume() }
        }
        guard writer.status == .completed else { throw writer.error ?? MediaError.unreadable }
        var ref = try await MediaImporter.probe(target, kind: .video)
        ref.displayName = "Invertido"
        return ref
    }
}
