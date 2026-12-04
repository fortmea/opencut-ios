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
        try await session.export(to: temporary, as: .mp4)
        try FileManager.default.moveItem(at: temporary, to: target)
    }
}
