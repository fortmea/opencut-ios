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
    private let availableSpace: () -> Int64?

    /// `availableSpace` says how many bytes can still be written (nil when unknown); tests pass their own.
    init(mediaURL: @escaping (String) -> URL, exportsFolder: URL, availableSpace: (() -> Int64?)? = nil) {
        builder = CompositionBuilder(mediaURL: mediaURL)
        self.exportsFolder = exportsFolder
        self.availableSpace = availableSpace ?? { ExportSpace.available(at: exportsFolder) }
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
        var partial: URL?
        do {
            let needed = ExportSpace.estimatedBytes(duration: Timeline.duration(of: project), settings: settings, audioOnly: audioOnly)
            if let free = availableSpace(), free < needed {
                phase = .failed(ExportSpace.message(needed: needed, available: free))
                return
            }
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
            partial = url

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
            partial = nil
        } catch is CancellationError {
            phase = .idle
        } catch {
            if Task.isCancelled {
                phase = .idle
            } else {
                phase = .failed(error.localizedDescription)
            }
        }
        // A cancelled or failed export must not leave a half-written file in Exports.
        if let partial { try? FileManager.default.removeItem(at: partial) }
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

/// How much room an export needs and how much there is.
enum ExportSpace {
    /// Rough video bit rate of the presets, bits per second, for H.264 (HEVC is about 60 % of it).
    static func videoBitrate(shortSide: Int) -> Double {
        switch shortSide {
        case ..<600: 2_500_000
        case ..<900: 5_000_000
        case ..<1200: 10_000_000
        case ..<1800: 20_000_000
        default: 40_000_000
        }
    }

    /// An upper estimate of the file size in bytes, with a 25 % margin and a floor of 5 MB.
    static func estimatedBytes(duration: Double, settings: ExportSettings, audioOnly: Bool) -> Int64 {
        let audio = 192_000.0
        var bits = audio
        if !audioOnly {
            let codec = settings.codec == .hevc ? 0.6 : 1
            bits += videoBitrate(shortSide: settings.resolution.rawValue) * codec * (Double(settings.frameRate) / 30).clamped(0.8, 2)
        } else {
            bits = 128_000
        }
        return max(5_000_000, Int64(duration * bits / 8 * 1.25))
    }

    static func message(needed: Int64, available: Int64) -> String {
        let format = ByteCountFormatStyle(style: .file)
        return String(localized: "Sem espaço para exportar: são necessários cerca de \(needed.formatted(format)) livres e há \(max(0, available).formatted(format)). Libere espaço e tente de novo.")
    }

    /// Free bytes on the volume of `folder` (the closest existing parent), for important uses.
    static func available(at folder: URL) -> Int64? {
        var url = folder
        while !FileManager.default.fileExists(atPath: url.path), url.pathComponents.count > 1 {
            url = url.deletingLastPathComponent()
        }
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }
}

private extension Double {
    func clamped(_ low: Double, _ high: Double) -> Double { Swift.min(Swift.max(self, low), high) }
}
