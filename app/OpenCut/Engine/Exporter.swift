import AVFoundation
import ImageIO
import Observation
import UniformTypeIdentifiers

/// Exports the project to a movie file with the same composition the preview plays.
@MainActor
@Observable
final class Exporter {
    enum Phase: Equatable {
        case idle
        case preparing
        case exporting(Double)
        case finished(URL)
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    @ObservationIgnored private var session: AVAssetExportSession?
    @ObservationIgnored private var task: Task<Void, Never>?

    private let builder: CompositionBuilder
    private let exportsFolder: URL

    init(mediaURL: @escaping (String) -> URL, exportsFolder: URL) {
        builder = CompositionBuilder(mediaURL: mediaURL)
        self.exportsFolder = exportsFolder
    }

    var isRunning: Bool {
        switch phase {
        case .preparing, .exporting: true
        default: false
        }
    }

    func start(_ project: Project, audioOnly: Bool = false) {
        guard !isRunning else { return }
        phase = .preparing
        task = Task { await run(project, audioOnly: audioOnly) }
    }

    /// Exports a short animated GIF (480 px short side, 12 fps, at most 15 s from the start).
    func startGIF(_ project: Project) {
        guard !isRunning else { return }
        phase = .preparing
        task = Task { await runGIF(project) }
    }

    /// The picture of the timeline at `time`, as a PNG at the export resolution. The file is
    /// meant to be shared or saved to Photos by the share sheet.
    func frame(of project: Project, at time: Double) async throws -> URL {
        let size = project.renderSize(shortSide: project.export.resolution.rawValue)
        let built = try await builder.build(project, renderSize: size, frameRate: project.export.frameRate)
        nonisolated(unsafe) let generator = AVAssetImageGenerator(asset: built.composition)
        generator.videoComposition = built.videoComposition
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.maximumSize = size
        let at = CMTime(seconds: min(max(0, time), max(0, built.duration - 0.05)), preferredTimescale: 600)
        let image = try await generator.image(at: at).image
        try FileManager.default.createDirectory(at: exportsFolder, withIntermediateDirectories: true)
        let url = exportsFolder.appendingPathComponent(Self.fileName(for: project, extension: "png"))
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return url
    }

    private func runGIF(_ project: Project) async {
        do {
            let size = project.renderSize(shortSide: GIFPlan.shortSide)
            let built = try await builder.build(project, renderSize: size, frameRate: GIFPlan.framesPerSecond)
            let times = GIFPlan.frameTimes(duration: built.duration)
            guard !times.isEmpty else {
                phase = .failed("O projeto está vazio.")
                return
            }
            nonisolated(unsafe) let generator = AVAssetImageGenerator(asset: built.composition)
            generator.videoComposition = built.videoComposition
            generator.appliesPreferredTrackTransform = true
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            generator.maximumSize = size
            try FileManager.default.createDirectory(at: exportsFolder, withIntermediateDirectories: true)
            let url = exportsFolder.appendingPathComponent(Self.fileName(for: project, extension: "gif"))
            try? FileManager.default.removeItem(at: url)
            guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, times.count, nil) else {
                phase = .failed("Este dispositivo não exporta nesse formato.")
                return
            }
            CGImageDestinationSetProperties(destination, [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0],
            ] as CFDictionary)
            let frameProperties = [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: GIFPlan.frameDelay()],
            ] as CFDictionary
            phase = .exporting(0)
            var done = 0
            let requested = times.map { CMTime(seconds: min($0, max(0, built.duration - 0.05)), preferredTimescale: 600) }
            for await result in generator.images(for: requested) {
                try Task.checkCancellation()
                switch result {
                case .success(_, let image, _):
                    CGImageDestinationAddImage(destination, image, frameProperties)
                case .failure(_, let error):
                    throw error
                }
                done += 1
                phase = .exporting(Double(done) / Double(times.count))
            }
            try Task.checkCancellation()
            guard CGImageDestinationFinalize(destination) else {
                phase = .failed("Não foi possível criar o GIF.")
                return
            }
            phase = .finished(url)
        } catch is CancellationError {
            phase = .idle
        } catch {
            phase = Task.isCancelled ? .idle : .failed(error.localizedDescription)
        }
    }

    func cancel() {
        session?.cancelExport()
        task?.cancel()
        phase = .idle
    }

    func reset() {
        if !isRunning { phase = .idle }
    }

    private func run(_ project: Project, audioOnly: Bool) async {
        let settings = project.export
        do {
            let size = project.renderSize(shortSide: settings.resolution.rawValue)
            let built = try await builder.build(project, renderSize: size, frameRate: settings.frameRate)
            let preset = audioOnly ? AVAssetExportPresetAppleM4A
                : settings.codec == .hevc ? AVAssetExportPresetHEVCHighestQuality : AVAssetExportPresetHighestQuality
            guard let session = AVAssetExportSession(asset: built.composition, presetName: preset) else {
                phase = .failed("Este dispositivo não exporta nesse formato.")
                return
            }
            if !audioOnly { session.videoComposition = built.videoComposition }
            session.audioMix = built.audioMix
            session.audioTimePitchAlgorithm = .spectral
            self.session = session

            try FileManager.default.createDirectory(at: exportsFolder, withIntermediateDirectories: true)
            let url = exportsFolder.appendingPathComponent(Self.fileName(for: project, audioOnly: audioOnly))
            try? FileManager.default.removeItem(at: url)

            phase = .exporting(0)
            let progressTask = Task { [weak self] in
                for await state in session.states(updateInterval: 0.1) {
                    if case .exporting(let progress) = state {
                        self?.phase = .exporting(progress.fractionCompleted)
                    }
                }
            }
            defer { progressTask.cancel() }
            try await session.export(to: url, as: audioOnly ? .m4a : .mp4)
            phase = .finished(url)
        } catch is CancellationError {
            phase = .idle
        } catch {
            if Task.isCancelled {
                phase = .idle
            } else {
                phase = .failed(error.localizedDescription)
            }
        }
        session = nil
    }

    static func fileName(for project: Project, audioOnly: Bool = false) -> String {
        fileName(for: project, extension: audioOnly ? "m4a" : "mp4")
    }

    static func fileName(for project: Project, extension fileExtension: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_"))
        let cleaned = String(project.name.unicodeScalars.filter { allowed.contains($0) }).trimmingCharacters(in: .whitespaces)
        let base = cleaned.isEmpty ? "OpenCut" : cleaned
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HHmmss"
        let stamp = formatter.string(from: Date())
        return "\(base) \(stamp).\(fileExtension)"
    }
}
