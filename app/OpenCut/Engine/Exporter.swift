import AVFoundation
import Observation
import Photos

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
    private(set) var savedToPhotos = false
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
        savedToPhotos = false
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

    /// Saves a finished export to the photo library (add-only permission).
    func saveToPhotos(_ url: URL) async -> String? {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            return "Sem permissão para salvar na galeria. Ative em Ajustes > OpenCut > Fotos."
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                _ = PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }
            savedToPhotos = true
            return nil
        } catch {
            return error.localizedDescription
        }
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
