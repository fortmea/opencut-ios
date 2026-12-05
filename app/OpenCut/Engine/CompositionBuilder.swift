import AVFoundation
import CoreImage
import Foundation

/// The playable form of a project: the same for the preview and the export.
struct BuiltTimeline {
    let composition: AVComposition
    let videoComposition: AVVideoComposition
    let audioMix: AVAudioMix
    let duration: Double
    /// Identifies the tracks and edits; equal structures can share one player item.
    let structure: TimelineStructure
}

/// The parts of a project that decide the composition's tracks and edits. When only this stays
/// the same, the preview swaps the video composition and audio mix instead of the whole item.
struct TimelineStructure: Equatable {
    struct Span: Equatable {
        let file: String
        let start: Double
        let sourceStart: Double
        let sourceDuration: Double
        let speed: Double
        let curve: SpeedCurve?
        let lane: Int
    }

    var spans: [Span] = []
    var duration: Double = 0

    init(project: Project) {
        var groups = 0
        func addMain(_ clips: [Clip], at base: Double, lane: Int) {
            let starts = Timeline.starts(of: clips)
            for (index, clip) in clips.enumerated() {
                if let content = clip.compound {
                    // Each compound has its own pair of lanes (as in the builder's own tracks).
                    groups += 1
                    addMain(content.clips, at: base + starts[index], lane: 1000 + groups * 2)
                } else if clip.media.kind == .video {
                    spans.append(Span(file: clip.media.fileName, start: base + starts[index], sourceStart: clip.sourceStart,
                                      sourceDuration: clip.sourceDuration, speed: clip.speed, curve: clip.speedCurve, lane: lane + index % 2))
                }
            }
        }
        addMain(project.clips, at: 0, lane: 0)
        let lanes = Timeline.overlayLanes(project.overlays).media
        for item in project.overlays {
            guard let clip = item.clip, clip.media.kind == .video else { continue }
            spans.append(Span(file: clip.media.fileName, start: item.start, sourceStart: clip.sourceStart,
                              sourceDuration: clip.sourceDuration, speed: clip.speed, curve: clip.speedCurve, lane: 10 + (lanes[item.id] ?? 0)))
        }
        let audioLanes = Timeline.audioLanes(project.audio)
        for item in project.audio {
            spans.append(Span(file: item.media.fileName, start: item.start, sourceStart: item.sourceStart,
                              sourceDuration: item.sourceDuration, speed: item.speed, curve: nil, lane: 100 + (audioLanes[item.id] ?? 0)))
        }
        duration = Timeline.duration(of: project)
    }
}

enum BuildError: LocalizedError {
    case emptyProject
    case cannotAddTrack
    case insert(String, any Error)

    var errorDescription: String? {
        switch self {
        case .emptyProject: "O projeto está vazio."
        case .cannotAddTrack: "Não foi possível montar a composição."
        case .insert(let what, let error): "Não foi possível inserir \(what): \(error.localizedDescription) (\((error as NSError).code))"
        }
    }
}

/// Builds an `AVComposition`, a video composition drawn by `Compositor` and an audio mix from a
/// project value.
@MainActor
final class CompositionBuilder {
    private struct Loaded {
        /// Kept alive here: a track does not retain its asset, and inserting from a track whose
        /// asset is gone fails with an "unknown error" (-11800 / -12780).
        let asset: AVURLAsset
        let video: AVAssetTrack?
        let audio: AVAssetTrack?
        let duration: CMTime
    }

    private let mediaURL: (String) -> URL
    private var cache = LRUCache<URL, Loaded>(maxCost: CompositionBuilder.cacheLimit)
    /// How many loaded assets the builder keeps (a project rarely uses more media files than this at once).
    static let cacheLimit = 48

    init(mediaURL: @escaping (String) -> URL) {
        self.mediaURL = mediaURL
    }

    private static func time(_ seconds: Double) -> CMTime {
        CMTime(seconds: max(0, seconds), preferredTimescale: 600)
    }

    private func load(_ url: URL) async throws -> Loaded {
        // A cached asset whose file was purged (Caches) would fail to insert; load it again.
        if let cached = cache.value(for: url), FileManager.default.fileExists(atPath: url.path) { return cached }
        let asset = AVURLAsset(url: url)
        let video = try await asset.loadTracks(withMediaType: .video).first
        let audio = try await asset.loadTracks(withMediaType: .audio).first
        let duration = try await asset.load(.duration)
        let loaded = Loaded(asset: asset, video: video, audio: audio, duration: duration)
        cache.insert(loaded, cost: 1, for: url)
        return loaded
    }

    /// Builds the timeline at a render size and frame rate.
    func build(_ project: Project, renderSize: CGSize, frameRate: Int) async throws -> BuiltTimeline {
        let total = Timeline.duration(of: project)
        guard total > 0 else { throw BuildError.emptyProject }

        let composition = AVMutableComposition()
        var videoTrackIDs: [CMPersistentTrackID] = []
        // Where each track's content ends; a new track's `timeRange` is not reliable for this.
        var ends: [CMPersistentTrackID: CMTime] = [:]
        var mixParameters: [AVMutableAudioMixInputParameters] = []

        func addTrack(_ type: AVMediaType) throws -> AVMutableCompositionTrack {
            guard let track = composition.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid) else {
                throw BuildError.cannotAddTrack
            }
            if type == .video {
                videoTrackIDs.append(track.trackID)
            } else {
                mixParameters.append(AVMutableAudioMixInputParameters(track: track))
            }
            return track
        }

        func parameters(for track: AVMutableCompositionTrack) -> AVMutableAudioMixInputParameters? {
            let id = track.trackID
            return mixParameters.first { $0.trackID == id }
        }

        // A blank video under everything, so the compositor draws every moment of the timeline
        // (photos, texts after the last clip) and the composition lasts exactly `total`.
        let blank = try await load(BlankVideo.url())
        if let blankVideo = blank.video {
            let track = try addTrack(.video)
            let source = try await blankVideo.load(.timeRange)
            let range = CMTimeRange(start: .zero, duration: source.duration)
            do {
                try track.insertTimeRange(range, of: blankVideo, at: .zero)
            } catch {
                throw BuildError.insert("o fundo", error)
            }
            track.scaleTimeRange(range, toDuration: Self.time(total))
        }

        var plan = RenderPlan(background: project.canvas.background)
        for lut in project.luts ?? [] { plan.luts[lut.id] = mediaURL(lut.id) }
        // Where other sound plays: what music items duck under.
        var sound: [(start: Double, end: Double)] = []
        // Voice-overs and text to speech: what music ducks under by default.
        var voice: [(start: Double, end: Double)] = []
        // Speech detected in clips and other sound (feature 050): what music ducks under with "Fala".
        var speech: [(start: Double, end: Double)] = []
        let speechByFile = project.speechByFile

        // Main track: clips alternate between two tracks so transitions can overlap. A compound clip
        // places its own clips the same way, on a pair of tracks of its own, and draws them as a
        // nested plan.
        func placeMain(_ clips: [Clip], at base: Double, gain: Double, muted groupMuted: Bool,
                       edgeFadeIn: Double, edgeFadeOut: Double, label: String) async throws -> [PlanVisual] {
            var visuals: [PlanVisual] = []
            var mainVideo: [AVMutableCompositionTrack] = []
            var mainAudio: [AVMutableCompositionTrack] = []
            let starts = Timeline.starts(of: clips)
            for (index, clip) in clips.enumerated() {
                let start = base + starts[index]
                let transitionIn = index > 0 ? Timeline.transitionDuration(after: index - 1, in: clips) : 0
                let transitionOut = Timeline.transitionDuration(after: index, in: clips)
                let url = mediaURL(clip.media.fileName)
                // A gap has no pixels: it draws as the canvas background.
                var source = clip.isGapClip ? PlanSource.text : PlanSource.image(url)
                if let content = clip.compound {
                    let inner = try await placeMain(content.clips, at: start, gain: gain * clip.volume, muted: groupMuted || clip.muted,
                                                    edgeFadeIn: max(clip.fadeIn, transitionIn, index == 0 ? edgeFadeIn : 0),
                                                    edgeFadeOut: max(clip.fadeOut, transitionOut, index == clips.count - 1 ? edgeFadeOut : 0),
                                                    label: "\(label)\(index + 1).")
                    var nested = RenderPlan(background: plan.background)
                    nested.luts = plan.luts
                    nested.main = inner
                    source = .nested(nested)
                }
                if clip.media.kind == .video, !clip.isCompound {
                    let loaded = try await load(url)
                    if let video = loaded.video {
                        while mainVideo.count <= index % 2 { mainVideo.append(try addTrack(.video)) }
                        let track = mainVideo[index % 2]
                        ends[track.trackID] = try place(video, clip: clip, sourceLength: loaded.duration, at: start, into: track,
                                                        end: ends[track.trackID] ?? .zero, what: "o clipe \(label)\(index + 1)")
                        source = .track(track.trackID, orientation: clip.media.orientation)
                    }
                    if let audio = loaded.audio {
                        while mainAudio.count <= index % 2 { mainAudio.append(try addTrack(.audio)) }
                        let track = mainAudio[index % 2]
                        ends[track.trackID] = try place(audio, clip: clip, sourceLength: loaded.duration, at: start, into: track,
                                                        end: ends[track.trackID] ?? .zero, what: "o som do clipe \(label)\(index + 1)")
                        let audible = !clip.muted && !groupMuted
                        let volume = audible ? clip.volume * gain : 0
                        if audible, volume > 0.01 {
                            sound.append((start, start + clip.duration))
                            speech += SoundDetection.timelineSpans(speechByFile[clip.media.fileName] ?? [], start: start, sourceStart: clip.sourceStart,
                                                                   sourceDuration: clip.sourceDuration, slices: clip.speedSlices)
                        }
                        if let parameters = parameters(for: track) {
                            Self.setVolume(parameters, start: start, duration: clip.duration, volume: volume,
                                           fadeIn: max(clip.fadeIn, transitionIn, index == 0 ? edgeFadeIn : 0),
                                           fadeOut: max(clip.fadeOut, transitionOut, index == clips.count - 1 ? edgeFadeOut : 0))
                        }
                    }
                }
                var transition: ClipTransition?
                if index > 0, transitionIn > 0, let kind = clips[index - 1].transitionOut?.kind {
                    transition = ClipTransition(kind: kind, duration: transitionIn)
                }
                visuals.append(PlanVisual(id: clip.id, start: start, end: start + clip.duration, source: source,
                                          content: .clip(clip), transitionIn: transition))
            }
            return visuals
        }
        plan.main = try await placeMain(project.clips, at: 0, gain: 1, muted: false, edgeFadeIn: 0, edgeFadeOut: 0, label: "")

        // Media overlays: one track per lane.
        let lanes = Timeline.overlayLanes(project.overlays)
        var overlayVideo: [Int: AVMutableCompositionTrack] = [:]
        var overlayAudio: [Int: AVMutableCompositionTrack] = [:]
        let mediaOverlays = project.overlays.filter { $0.clip != nil }
            .sorted { (lanes.media[$0.id] ?? 0, $0.start) < (lanes.media[$1.id] ?? 0, $1.start) }
        for item in mediaOverlays {
            guard let clip = item.clip else { continue }
            let lane = lanes.media[item.id] ?? 0
            let url = mediaURL(clip.media.fileName)
            var source = PlanSource.image(url)
            if clip.media.kind == .video {
                let loaded = try await load(url)
                if let video = loaded.video {
                    if overlayVideo[lane] == nil { overlayVideo[lane] = try addTrack(.video) }
                    if let track = overlayVideo[lane] {
                        ends[track.trackID] = try place(video, clip: clip, sourceLength: loaded.duration, at: item.start, into: track,
                                                        end: ends[track.trackID] ?? .zero, what: "uma sobreposição")
                        source = .track(track.trackID, orientation: clip.media.orientation)
                    }
                }
                if let audio = loaded.audio {
                    if overlayAudio[lane] == nil { overlayAudio[lane] = try addTrack(.audio) }
                    if let track = overlayAudio[lane] {
                        ends[track.trackID] = try place(audio, clip: clip, sourceLength: loaded.duration, at: item.start, into: track,
                                                        end: ends[track.trackID] ?? .zero, what: "o som de uma sobreposição")
                        if !clip.muted, clip.volume > 0.01 {
                            sound.append((item.start, item.start + clip.duration))
                            speech += SoundDetection.timelineSpans(speechByFile[clip.media.fileName] ?? [], start: item.start, sourceStart: clip.sourceStart,
                                                                   sourceDuration: clip.sourceDuration, slices: clip.speedSlices)
                        }
                        if let parameters = parameters(for: track) {
                            Self.setVolume(parameters, start: item.start, duration: clip.duration, volume: clip.muted ? 0 : clip.volume,
                                           fadeIn: clip.fadeIn, fadeOut: clip.fadeOut)
                        }
                    }
                }
            }
            plan.overlays.append(PlanVisual(id: item.id, start: item.start, end: item.end, source: source,
                                            content: item.content, transitionIn: nil))
        }
        for item in project.overlays where item.text != nil {
            plan.overlays.append(PlanVisual(id: item.id, start: item.start, end: item.end, source: .text,
                                            content: item.content, transitionIn: nil))
        }
        // Back to front by layer.
        let order = Dictionary(uniqueKeysWithValues: project.overlaysBackToFront().enumerated().map { ($1.id, $0) })
        plan.overlays.sort { (order[$0.id] ?? 0) < (order[$1.id] ?? 0) }

        // Audio items: one track per lane.
        let audioLanes = Timeline.audioLanes(project.audio)
        var audioTracks: [Int: AVMutableCompositionTrack] = [:]
        for item in project.audio where item.role != .music && item.volume > 0.01 {
            sound.append((item.start, item.end))
            if item.role == .voiceover { voice.append((item.start, item.end)) }
            speech += SoundDetection.timelineSpans(speechByFile[item.media.fileName] ?? [], start: item.start, sourceStart: item.sourceStart,
                                                   sourceDuration: item.sourceDuration, slices: [(item.sourceDuration, item.speed)])
        }
        for item in project.audio.sorted(by: { (audioLanes[$0.id] ?? 0, $0.start) < (audioLanes[$1.id] ?? 0, $1.start) }) {
            let loaded = try await load(mediaURL(item.media.fileName))
            guard let audio = loaded.audio else { continue }
            let lane = audioLanes[item.id] ?? 0
            if audioTracks[lane] == nil { audioTracks[lane] = try addTrack(.audio) }
            guard let track = audioTracks[lane] else { continue }
            ends[track.trackID] = try place(audio, sourceStart: item.sourceStart, slices: [(item.sourceDuration, item.speed)],
                                            sourceLength: loaded.duration, at: item.start, into: track,
                                            end: ends[track.trackID] ?? .zero, what: "um áudio")
            if let parameters = parameters(for: track) {
                if item.role == .music, let ducking = item.ducking {
                    let duck = Ducking.gainPoints(triggers: ducking.triggerSpans(voice: voice, allSound: sound, speech: speech), itemStart: item.start, itemEnd: item.end, amount: ducking.amount)
                    Self.setEnvelope(parameters, Ducking.envelope(start: item.start, duration: item.duration, volume: item.volume,
                                                                  fadeIn: item.fadeIn, fadeOut: item.fadeOut, duck: duck))
                } else {
                    Self.setVolume(parameters, start: item.start, duration: item.duration, volume: item.volume,
                                   fadeIn: item.fadeIn, fadeOut: item.fadeOut)
                }
            }
        }

        var configuration = AVVideoComposition.Configuration()
        configuration.customVideoCompositorClass = Compositor.self
        configuration.renderSize = renderSize
        configuration.frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(1, frameRate)))
        configuration.instructions = [
            RenderInstruction(timeRange: CMTimeRange(start: .zero, duration: composition.duration), trackIDs: videoTrackIDs, plan: plan),
        ]
        let videoComposition = AVVideoComposition(configuration: configuration)
        let audioMix = AVMutableAudioMix()
        audioMix.inputParameters = mixParameters

        return BuiltTimeline(
            composition: composition.copy() as? AVComposition ?? composition,
            videoComposition: videoComposition,
            audioMix: audioMix,
            duration: composition.duration.seconds,
            structure: TimelineStructure(project: project)
        )
    }

    private func place(_ source: AVAssetTrack, clip: Clip, sourceLength: CMTime, at start: Double,
                       into track: AVMutableCompositionTrack, end: CMTime, what: String) throws -> CMTime {
        try place(source, sourceStart: clip.sourceStart, slices: clip.speedSlices,
                  sourceLength: sourceLength, at: start, into: track, end: end, what: what)
    }

    /// Inserts the source range made of `slices` (each a length in source seconds and the speed it
    /// plays at) at `start`, after `end` (where the track's content ends). Gaps are filled with
    /// empty time. Returns the new end.
    private func place(_ source: AVAssetTrack, sourceStart: Double, slices: [(length: Double, speed: Double)],
                       sourceLength: CMTime, at start: Double, into track: AVMutableCompositionTrack,
                       end: CMTime, what: String) throws -> CMTime {
        let available = max(0, sourceLength.seconds - sourceStart)
        let wanted = slices.reduce(0) { $0 + $1.length }
        let length = min(wanted, available)
        guard length > 0.01 else { return end }
        let range = CMTimeRange(start: Self.time(sourceStart), duration: Self.time(length))
        var at = Self.time(start)
        if at < end {
            // Rounding can make neighbours overlap by a few ticks; never insert into the middle.
            at = end
        } else if at > end {
            track.insertEmptyTimeRange(CMTimeRange(start: end, end: at))
        }
        do {
            try track.insertTimeRange(range, of: source, at: at)
        } catch {
            throw BuildError.insert(what, error)
        }
        if slices.count == 1, abs(slices[0].speed - 1) < 0.0001 { return at + range.duration }
        // Stretch from the last part to the first, so the parts before it have not moved yet.
        let shrink = length / wanted
        var starts: [Double] = []
        var offset = 0.0
        for slice in slices {
            starts.append(offset)
            offset += slice.length * shrink
        }
        var total = 0.0
        for (index, slice) in slices.enumerated().reversed() {
            let part = slice.length * shrink
            let from = at + Self.time(starts[index])
            track.scaleTimeRange(CMTimeRange(start: from, duration: Self.time(part)), toDuration: Self.time(part / slice.speed))
            total += part / slice.speed
        }
        return at + Self.time(total)
    }

    /// Plays an envelope as straight ramps between its points.
    private static func setEnvelope(_ parameters: AVMutableAudioMixInputParameters, _ points: [EnvelopePoint]) {
        guard let first = points.first else { return }
        parameters.setVolume(Float(first.volume), at: time(first.time))
        for (a, b) in zip(points, points.dropFirst()) where b.time - a.time > 0.001 && abs(b.volume - a.volume) > 0.0001 {
            parameters.setVolumeRamp(fromStartVolume: Float(a.volume), toEndVolume: Float(b.volume),
                                     timeRange: CMTimeRange(start: time(a.time), end: time(b.time)))
        }
    }

    /// Volume of one segment of an audio track, with fades.
    private static func setVolume(_ parameters: AVMutableAudioMixInputParameters, start: Double, duration: Double,
                                  volume: Double, fadeIn: Double, fadeOut: Double) {
        let volume = Float(max(0, volume))
        let fadeIn = min(max(0, fadeIn), duration / 2)
        let fadeOut = min(max(0, fadeOut), duration / 2)
        if fadeIn > 0.01 {
            parameters.setVolumeRamp(fromStartVolume: 0, toEndVolume: volume,
                                     timeRange: CMTimeRange(start: time(start), duration: time(fadeIn)))
        } else {
            parameters.setVolume(volume, at: time(start))
        }
        if fadeOut > 0.01 {
            parameters.setVolumeRamp(fromStartVolume: volume, toEndVolume: 0,
                                     timeRange: CMTimeRange(start: time(start + duration - fadeOut), duration: time(fadeOut)))
        }
    }
}

/// A small black video generated once and kept in Caches, stretched under the whole timeline.
/// (64×64 is below what the H.264 encoder accepts on some systems; 128×128 is safe.)
@MainActor
enum BlankVideo {
    static let side = 128
    private static var ready: URL?

    /// The video's file. iOS can purge Caches while the app runs, so the file is checked on every call
    /// and written again when it is gone.
    static func url(in caches: URL? = nil) async throws -> URL {
        if let ready, caches == nil, FileManager.default.fileExists(atPath: ready.path) { return ready }
        let folder = try caches ?? FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let url = folder.appendingPathComponent("blank-v2.mov")
        if !FileManager.default.fileExists(atPath: url.path) {
            try await write(to: url)
        }
        if caches == nil { ready = url }
        return url
    }

    private static func write(to url: URL) async throws {
        let temporary = url.deletingLastPathComponent().appendingPathComponent("blank-\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: temporary, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: BlankVideo.side,
            AVVideoHeightKey: BlankVideo.side,
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: BlankVideo.side,
            kCVPixelBufferHeightKey as String: BlankVideo.side,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? BuildError.cannotAddTrack }
        writer.startSession(atSourceTime: .zero)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, side, side, kCVPixelFormatType_32BGRA, nil, &buffer)
        guard let buffer else { throw BuildError.cannotAddTrack }
        CVPixelBufferLockBaseAddress(buffer, [])
        if let base = CVPixelBufferGetBaseAddress(buffer) {
            memset(base, 0, CVPixelBufferGetDataSize(buffer))
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        for frame in 0 ..< 30 {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(5))
            }
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: 1, timescale: 1))
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writer.finishWriting { continuation.resume() }
        }
        guard writer.status == .completed else { throw writer.error ?? BuildError.cannotAddTrack }
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: temporary, to: url)
    }
}
