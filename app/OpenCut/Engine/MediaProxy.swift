import AVFoundation

/// Lighter copies of large videos for the preview. The preview renders at 720p, so a 4K file only
/// costs decoding time; exports always read the originals.
enum MediaProxy {
    /// Videos whose longest side is above this get a proxy.
    static let threshold = 1920.0

    static func needsProxy(_ media: MediaRef) -> Bool {
        media.kind == .video && max(media.width, media.height) > threshold
    }

    static func folder(in media: URL) -> URL {
        media.deletingLastPathComponent().appendingPathComponent("Proxies", isDirectory: true)
    }

    static func proxyURL(for original: URL) -> URL {
        folder(in: original).appendingPathComponent(original.deletingPathExtension().lastPathComponent + ".mp4")
    }

    /// The file the preview should read: the proxy when it exists, the original otherwise.
    static func previewURL(for original: URL) -> URL {
        let proxy = proxyURL(for: original)
        return FileManager.default.fileExists(atPath: proxy.path) ? proxy : original
    }

    /// Writes the proxy next to the original (no-op when it already exists).
    static func generate(for original: URL) async throws {
        let target = proxyURL(for: original)
        guard !FileManager.default.fileExists(atPath: target.path) else { return }
        try FileManager.default.createDirectory(at: folder(in: original), withIntermediateDirectories: true)
        let asset = AVURLAsset(url: original)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1280x720) else {
            throw MediaError.unreadable
        }
        // Written aside first so a half-written file is never taken for a proxy.
        let temporary = target.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".mp4")
        do {
            try await session.export(to: temporary, as: .mp4)
            try Task.checkCancellation()
            try FileManager.default.moveItem(at: temporary, to: target)
        } catch {
            // Never leave a half-written temporary file behind. Another run may have finished the
            // proxy first; the proxy then exists and that is a success.
            try? FileManager.default.removeItem(at: temporary)
            if FileManager.default.fileExists(atPath: target.path) { return }
            throw error
        }
    }

}

/// Makes proxies one after another in a single task. A name already waiting or running is not queued
/// again (importing more clips while one is exported adds only the new ones), `cancel` stops the work
/// (closing the editor), and the number of failures is reported once the queue is empty.
@MainActor
final class ProxyQueue {
    typealias Generator = @Sendable (URL) async throws -> Void

    private let folder: URL
    private let generator: Generator
    private let onIdle: (_ failures: Int) -> Void
    private var pending: [String] = []
    private var inFlight: Set<String> = []
    private var task: Task<Void, Never>?
    private var failures = 0

    init(folder: URL, generator: @escaping Generator = { try await MediaProxy.generate(for: $0) },
         onIdle: @escaping (_ failures: Int) -> Void) {
        self.folder = folder
        self.generator = generator
        self.onIdle = onIdle
    }

    var isRunning: Bool { task != nil }
    var inFlightNames: Set<String> { inFlight }

    /// Queues the files that are not queued yet; starts the task when it is not running.
    func enqueue(_ names: [String]) {
        for name in names where !inFlight.contains(name) {
            inFlight.insert(name)
            pending.append(name)
        }
        guard task == nil, !pending.isEmpty else { return }
        task = Task { [weak self] in await self?.drain() }
    }

    /// Stops the running export and forgets the queue. Called when the editor closes.
    func cancel() {
        task?.cancel()
        task = nil
        pending.removeAll()
        inFlight.removeAll()
        failures = 0
    }

    /// Waits until the queue is empty (tests).
    func waitUntilIdle() async {
        await task?.value
    }

    private func drain() async {
        while !pending.isEmpty, !Task.isCancelled {
            let name = pending.removeFirst()
            do {
                try await generator(folder.appendingPathComponent(name))
            } catch is CancellationError {
                break
            } catch {
                if !Task.isCancelled { failures += 1 }
            }
            inFlight.remove(name)
        }
        guard !Task.isCancelled else { return }
        let failed = failures
        failures = 0
        task = nil
        onIdle(failed)
    }
}
