import CoreGraphics
import Foundation

/// Images and waveforms for timeline blocks, kept while an editor is open. The images are capped by
/// their total pixel count (least recently used go first) so long edits cannot grow memory without
/// limit; everything is dropped when the editor closes.
@MainActor
final class TimelineMediaCache {
    static let shared = TimelineMediaCache()

    /// About 64 MB of 4-byte pixels.
    static let pixelBudget = 16_000_000
    static let waveformLimit = 64

    private var frameStore: LRUCache<String, [SendableImage]>
    private var waveformStore: LRUCache<String, [Float]>

    init(pixelBudget: Int = TimelineMediaCache.pixelBudget, waveformLimit: Int = TimelineMediaCache.waveformLimit) {
        frameStore = LRUCache(maxCost: pixelBudget)
        waveformStore = LRUCache(maxCost: waveformLimit)
    }

    /// Frame sets and waveforms by key; reading marks an entry as recently used.
    var frames: FrameAccess { FrameAccess(cache: self) }
    var waveforms: WaveformAccess { WaveformAccess(cache: self) }

    @MainActor struct FrameAccess {
        fileprivate let cache: TimelineMediaCache
        subscript(key: String) -> [SendableImage]? { cache.frameStore.value(for: key) }
    }

    @MainActor struct WaveformAccess {
        fileprivate let cache: TimelineMediaCache
        subscript(key: String) -> [Float]? { cache.waveformStore.value(for: key) }
    }

    var frameCount: Int { frameStore.count }
    var storedPixels: Int { frameStore.totalCost }

    static func pixels(of images: [SendableImage]) -> Int {
        images.reduce(0) { $0 + $1.image.width * $1.image.height }
    }

    /// Keeps a finished result; a cancelled task's partial or empty result is dropped so the
    /// block is generated again the next time it is shown. Returns whether it was stored.
    @discardableResult
    func storeFrames(_ result: [SendableImage], for key: String, cancelled: Bool) -> Bool {
        guard !cancelled, !result.isEmpty else { return false }
        frameStore.insert(result, cost: Self.pixels(of: result), for: key)
        return true
    }

    /// An empty waveform means the read failed: it is not kept, so the next try reads the file again.
    @discardableResult
    func storeWaveform(_ result: [Float], for key: String, cancelled: Bool) -> Bool {
        guard !cancelled, !result.isEmpty else { return false }
        waveformStore.insert(result, cost: 1, for: key)
        return true
    }

    func removeAll() {
        frameStore.removeAll()
        waveformStore.removeAll()
    }
}
