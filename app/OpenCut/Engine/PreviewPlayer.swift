import AVFoundation
import Observation

/// Plays the project in the editor. Rebuilds the composition (debounced) when the project
/// changes; when only looks change it swaps the video composition and keeps the player item.
@MainActor
@Observable
final class PreviewPlayer {
    let player = AVPlayer()
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var isPlaying = false
    private(set) var lastError: String?

    /// Short side of the preview render, in pixels.
    var previewShortSide = 720

    private let builder: CompositionBuilder
    @ObservationIgnored private var rebuildTask: Task<Void, Never>?
    @ObservationIgnored private var structure: TimelineStructure?
    @ObservationIgnored private var pendingSeek: Double?
    @ObservationIgnored private var isSeeking = false
    @ObservationIgnored private var timeObserver: Any?

    init(mediaURL: @escaping (String) -> URL) {
        builder = CompositionBuilder(mediaURL: mediaURL)
        player.actionAtItemEnd = .pause
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                self?.tick(time)
            }
        }
    }

    private func tick(_ time: CMTime) {
        let playing = player.timeControlStatus != .paused
        if playing != isPlaying { isPlaying = playing }
        guard !isSeeking, pendingSeek == nil, time.isNumeric else { return }
        currentTime = min(max(0, time.seconds), duration)
    }

    // MARK: Building

    /// Rebuilds after a short pause in changes.
    func schedule(_ project: Project, delay: Duration = .milliseconds(60)) {
        rebuildTask?.cancel()
        rebuildTask = Task { [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            guard !Task.isCancelled else { return }
            await self?.rebuild(project)
        }
    }

    private func rebuild(_ project: Project) async {
        guard !project.isEmpty else {
            player.replaceCurrentItem(with: nil)
            structure = nil
            duration = 0
            currentTime = 0
            return
        }
        do {
            let built = try await builder.build(project, renderSize: project.renderSize(shortSide: previewShortSide), frameRate: 30)
            guard !Task.isCancelled else { return }
            lastError = nil
            duration = built.duration
            if let item = player.currentItem, built.structure == structure {
                item.videoComposition = built.videoComposition
                item.audioMix = built.audioMix
                if !isPlaying { refreshFrame() }
            } else {
                let item = AVPlayerItem(asset: built.composition)
                item.videoComposition = built.videoComposition
                item.audioMix = built.audioMix
                item.audioTimePitchAlgorithm = .spectral
                structure = built.structure
                let resume = min(currentTime, max(0, built.duration - 0.01))
                player.replaceCurrentItem(with: item)
                currentTime = resume
                seek(to: resume)
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: Transport

    func play() {
        guard player.currentItem != nil else { return }
        if currentTime >= duration - 0.05 { seek(to: 0) }
        player.play()
        isPlaying = true
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    func toggle() {
        isPlaying ? pause() : play()
    }

    /// Seeks frame-accurately; while a seek runs, only the latest target is kept.
    func seek(to seconds: Double) {
        let target = min(max(0, seconds), duration)
        currentTime = target
        pendingSeek = target
        if !isSeeking { performSeek() }
    }

    private func refreshFrame() {
        pendingSeek = currentTime
        if !isSeeking { performSeek() }
    }

    private func performSeek() {
        guard let target = pendingSeek, player.currentItem != nil else {
            pendingSeek = nil
            return
        }
        pendingSeek = nil
        isSeeking = true
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isSeeking = false
                if self.pendingSeek != nil { self.performSeek() }
            }
        }
    }
}
