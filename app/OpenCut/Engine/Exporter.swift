import AVFoundation
import Observation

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
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_"))
        let cleaned = String(project.name.unicodeScalars.filter { allowed.contains($0) }).trimmingCharacters(in: .whitespaces)
        let base = cleaned.isEmpty ? "OpenCut" : cleaned
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HHmmss"
        let stamp = formatter.string(from: Date())
        return "\(base) \(stamp).\(audioOnly ? "m4a" : "mp4")"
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
