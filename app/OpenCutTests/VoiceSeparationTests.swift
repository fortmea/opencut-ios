import AVFoundation
import CoreML
import Foundation
import Testing
@testable import OpenCut

private func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-9) -> Bool { abs(a - b) < tolerance }

private func video(_ name: String = "a.mov", duration: Double = 10, hasAudio: Bool = true) -> MediaRef {
    MediaRef(fileName: name, kind: .video, width: 1920, height: 1080, duration: duration, hasAudio: hasAudio)
}

private func sound(_ name: String, duration: Double) -> MediaRef {
    MediaRef(fileName: name, kind: .audio, width: 0, height: 0, duration: duration, hasAudio: true)
}

private func maxDifference(_ a: [Float], _ b: [Float]) -> Float {
    zip(a, b).reduce(0) { max($0, abs($1.0 - $1.1)) }
}

// MARK: - What is separated

@Suite("Voice separation: source and edit")
struct VoiceSeparationPlanTests {
    @Test func modes() {
        #expect(VoiceSeparationMode.allCases == [.both, .voiceOnly, .musicOnly])
        #expect(VoiceSeparationMode.both.writesVoice && VoiceSeparationMode.both.writesMusic)
        #expect(VoiceSeparationMode.voiceOnly.writesVoice && !VoiceSeparationMode.voiceOnly.writesMusic)
        #expect(!VoiceSeparationMode.musicOnly.writesVoice && VoiceSeparationMode.musicOnly.writesMusic)
    }

    @Test func mainClipSource() throws {
        var project = Project(name: "Sep")
        var clip = Clip(media: video(), sourceStart: 2, sourceDuration: 4)
        clip.speed = 2
        clip.volume = 0.5
        clip.fadeIn = 0.3
        project.clips = [Clip(media: video("first.mov"), sourceDuration: 3), clip]
        let source = try #require(project.separationSource(for: .clip(clip.id)))
        #expect(source.selection == .clip(clip.id))
        #expect(source.media.fileName == "a.mov")
        #expect(source.sourceStart == 2)
        #expect(source.sourceDuration == 4)
        #expect(source.start == 3)
        #expect(source.speed == 2)
        #expect(source.volume == 0.5)
        #expect(source.fadeIn == 0.3)
        #expect(source.ducking == nil)
        #expect(source.frameCount(sampleRate: 44_100) == 176_400)
    }

    @Test func refusedSelections() {
        var project = Project(name: "Sep")
        let silent = Clip(media: video("silent.mov", hasAudio: false), sourceDuration: 2)
        let photo = Clip(media: MediaRef(fileName: "p.jpg", kind: .photo, width: 10, height: 10, duration: 0, hasAudio: false),
                         sourceDuration: 3)
        let gap = Clip.gap(duration: 2)
        project.clips = [silent, photo, gap]
        #expect(project.separationSource(for: nil) == nil)
        #expect(project.separationSource(for: .clip(silent.id)) == nil)
        #expect(project.separationSource(for: .clip(photo.id)) == nil)
        #expect(project.separationSource(for: .clip(gap.id)) == nil)
        #expect(project.separationSource(for: .transition(silent.id)) == nil)
        #expect(project.separationSource(for: .audio(UUID())) == nil)
        #expect(VoiceSeparationProblem.check(source: nil, hasModel: true) == .noSound)
        #expect(VoiceSeparationProblem.noModel.message.contains("Demucs"))
    }

    @Test func problems() {
        var project = Project(name: "Sep")
        let clip = Clip(media: video(), sourceDuration: 4)
        project.clips = [clip]
        let source = project.separationSource(for: .clip(clip.id))
        #expect(VoiceSeparationProblem.check(source: source, hasModel: false) == .noModel)
        #expect(VoiceSeparationProblem.check(source: source, hasModel: true) == nil)
    }

    @Test func mainClipGetsVoiceAndMusicAndIsMuted() throws {
        var project = Project(name: "Sep")
        var clip = Clip(media: video(), sourceStart: 1, sourceDuration: 4)
        clip.speed = 0.5
        project.clips = [Clip(media: video("first.mov"), sourceDuration: 2), clip]
        let source = try #require(project.separationSource(for: .clip(clip.id)))

        let ids = project.addSeparatedAudio(from: source, voice: sound("v.m4a", duration: 4.01), music: sound("m.m4a", duration: 3.99))

        #expect(ids.count == 2)
        #expect(project.audio.count == 2)
        let voice = try #require(project.audio.first { $0.id == ids[0] })
        let music = try #require(project.audio.first { $0.id == ids[1] })
        #expect(voice.media.fileName == "v.m4a")
        #expect(voice.role == .voiceover)
        #expect(music.role == .music)
        #expect(voice.start == 2 && music.start == 2)
        #expect(voice.sourceStart == 0)
        #expect(voice.sourceDuration == 4)
        #expect(music.sourceDuration == 3.99)
        #expect(voice.speed == 0.5)
        #expect(near(voice.duration, 8))
        #expect(project.clips[1].muted)
        #expect(!project.clips[0].muted)
        // Two lanes: the parts play together.
        let lanes = Timeline.audioLanes(project.audio)
        #expect(lanes[voice.id] != lanes[music.id])
    }

    @Test func oneOutputOnly() throws {
        var project = Project(name: "Sep")
        let clip = Clip(media: video(), sourceDuration: 4)
        project.clips = [clip]
        let source = try #require(project.separationSource(for: .clip(clip.id)))
        let ids = project.addSeparatedAudio(from: source, voice: nil, music: sound("m.m4a", duration: 4))
        #expect(ids.count == 1)
        #expect(project.audio.first?.role == .music)
        #expect(project.clips[0].muted)
        // Nothing to add: nothing changes.
        var untouched = Project(name: "Sep")
        untouched.clips = [clip]
        let none = untouched.addSeparatedAudio(from: source, voice: nil, music: nil)
        #expect(none.isEmpty)
        #expect(!untouched.clips[0].muted)
    }

    @Test func overlayClip() throws {
        var project = Project(name: "Sep")
        project.clips = [Clip(media: video("base.mov"), sourceDuration: 10)]
        let id = project.addOverlay(.clip(Clip(media: video(), sourceStart: 3, sourceDuration: 2)), at: 1.5)
        let source = try #require(project.separationSource(for: .overlay(id)))
        #expect(source.start == 1.5)
        #expect(source.sourceStart == 3)
        project.addSeparatedAudio(from: source, voice: sound("v.m4a", duration: 2), music: nil)
        #expect(project.clip(id)?.muted == true)
        #expect(project.audio.first?.start == 1.5)
    }

    @Test func musicItemKeepsItsDuckingAndIsSilenced() throws {
        var project = Project(name: "Sep")
        let song = sound("song.m4a", duration: 30)
        let id = project.addAudio(song, role: .music, at: 2)
        project.updateAudio(id) { item in
            item.sourceStart = 5
            item.sourceDuration = 10
            item.volume = 0.8
            item.ducking = AudioDucking()
        }
        let source = try #require(project.separationSource(for: .audio(id)))
        #expect(source.sourceStart == 5)
        #expect(source.volume == 0.8)
        #expect(source.ducking != nil)
        let ids = project.addSeparatedAudio(from: source, voice: sound("v.m4a", duration: 10), music: sound("m.m4a", duration: 10))
        let original = try #require(project.audio.first { $0.id == id })
        #expect(original.volume == 0)
        let voice = try #require(project.audio.first { $0.id == ids[0] })
        let music = try #require(project.audio.first { $0.id == ids[1] })
        #expect(voice.ducking == nil)
        #expect(music.ducking != nil)
        #expect(voice.volume == 0.8)
        // Three items at the same time: three lanes.
        let lanes = Timeline.audioLanes(project.audio)
        #expect(Set([lanes[id], lanes[voice.id], lanes[music.id]]).count == 3)
        // A silenced item separated again gives parts at full volume.
        let again = try #require(project.separationSource(for: .audio(id)))
        #expect(again.volume == 1)
    }
}

// MARK: - Streaming bookkeeping

@Suite("Voice separation: overlap-add")
struct VoiceSeparationStreamingTests {
    @Test func runningStatsMatchTheArrayVersion() {
        let values: [Float] = (0 ..< 1000).map { sin(Float($0) * 0.37) * 0.5 + 0.1 }
        var stats = RunningStats()
        for value in values { stats.add(value) }
        let reference = SeparationMath.meanStd(values)
        #expect(stats.count == 1000)
        #expect(abs(stats.mean - reference.mean) < 1e-5)
        #expect(abs(stats.std - reference.std) < 1e-5)
        let empty = RunningStats()
        #expect(empty.mean == 0 && empty.std == 0)
    }

    @Test func normalisationRoundTrip() {
        let values: [Float] = [0.5, -0.25, 1, 0]
        let normalised = SeparationMixing.normalise(values, mean: 0.2, std: 0.5)
        #expect(maxDifference(SeparationMixing.denormalise(normalised, mean: 0.2, std: 0.5), values) < 1e-6)
        // A std of 0 (silence) does not divide by zero.
        #expect(SeparationMixing.normalise([1], mean: 1, std: 0) == [0])
        #expect(SeparationMixing.music(mix: [1, 0.5], voice: [0.25, 0.5]) == [0.75, 0])
    }

    @Test func windowChunksPadsAndDrops() {
        var window = SeparationWindow()
        window.append(left: [1, 2, 3, 4, 5], right: [10, 20, 30, 40, 50])
        #expect(window.end == 5)
        let chunk = window.chunk(at: 3, segment: 4)
        #expect(chunk.left == [4, 5, 0, 0])
        #expect(chunk.right == [40, 50, 0, 0])
        window.drop(before: 2)
        #expect(window.base == 2)
        #expect(window.samples(from: 0, to: 4).left == [3, 4])
        #expect(window.chunk(at: 1, segment: 3).left == [0, 3, 4])
        window.append(left: [6], right: [60])
        #expect(window.end == 6)
    }

    /// The engine's loop with an identity "model": streaming overlap-add with demucs' window placement gives the signal
    /// back, sample for sample, whatever the block sizes the decoder delivers.
    @Test(arguments: [(1000, 256, 100), (4096, 256, 4096), (300, 256, 7), (5000, 1024, 333), (1000, 256, 1)])
    func identityModelGivesTheSignalBack(length: Int, segment: Int, block: Int) {
        let left: [Float] = (0 ..< length).map { sin(Float($0) * 0.05) }
        let right: [Float] = (0 ..< length).map { cos(Float($0) * 0.031) * 0.5 }
        let starts = SeparationMath.chunkStarts(length: length, segment: segment, overlap: 0.25)
        let weights = SeparationMath.weights(segment: segment)
        var window = SeparationWindow()
        var accumulator = SeparationAccumulator()
        var fed = 0
        var outLeft: [Float] = []
        var outRight: [Float] = []
        var held: [Int] = []
        var historyMissing = false
        for (index, start) in starts.enumerated() {
            let chunk = SeparationChunk(start: start, segment: segment, trackLength: length)
            while window.end < min(chunk.windowStart + segment, length), fed < length {
                let end = min(length, fed + block)
                window.append(left: Array(left[fed ..< end]), right: Array(right[fed ..< end]))
                fed = end
            }
            if window.base > max(0, chunk.windowStart) { historyMissing = true }
            let samples = window.chunk(at: chunk.windowStart, segment: segment)
            accumulator.add(left: Array(samples.left[chunk.outputRange]), right: Array(samples.right[chunk.outputRange]),
                            at: start, weights: weights, length: length)
            let finished = SeparationMixing.finishedFrame(afterChunk: index, chunkStarts: starts, length: length)
            let done = accumulator.takeFinished(upTo: finished)
            outLeft += done.left
            outRight += done.right
            window.drop(before: SeparationMixing.keepFrom(afterChunk: index, chunkStarts: starts, segment: segment, length: length))
            held.append(window.end - window.base)
        }
        #expect(!historyMissing)
        #expect(outLeft.count == length)
        #expect(outRight.count == length)
        #expect(maxDifference(outLeft, left) < 1e-5)
        #expect(maxDifference(outRight, right) < 1e-5)
        // Memory stays bounded by a chunk, half a chunk of history and a decoder block.
        #expect((held.max() ?? 0) <= segment + segment / 2 + block)
    }

    /// demucs `TensorChunk.padded`: a short final chunk is centred in its window, which holds the neighbouring track
    /// samples (zeros only past the track end); the output is centre-trimmed back to the chunk.
    @Test func shortFinalChunkTakesNeighbouringSamples() {
        let starts = SeparationMath.chunkStarts(length: 1000, segment: 256, overlap: 0.25)
        #expect(starts.last == 960)
        let last = SeparationChunk(start: 960, segment: 256, trackLength: 1000)
        #expect(last.length == 40)
        #expect(last.windowStart == 960 - 108)
        #expect(last.offset == 108)
        #expect(last.outputRange == 108 ..< 148)
        #expect(last.validWindow == 0 ..< 148)
        // A full chunk keeps its own window.
        let full = SeparationChunk(start: 192, segment: 256, trackLength: 1000)
        #expect(full.windowStart == 192 && full.offset == 0 && full.validWindow == 0 ..< 256)
        // Track shorter than a segment: the window starts before the track, zeros there.
        let short = SeparationChunk(start: 0, segment: 256, trackLength: 100)
        #expect(short.windowStart == -78)
        #expect(short.validWindow == 78 ..< 178)
        #expect(short.outputRange == 78 ..< 178)
        // The window the engine builds holds the track samples before the chunk.
        let track: [Float] = (0 ..< 1000).map { Float($0) }
        var window = SeparationWindow()
        window.append(left: track, right: track)
        let keep = SeparationMixing.keepFrom(afterChunk: starts.count - 2, chunkStarts: starts, segment: 256, length: 1000)
        window.drop(before: keep)
        #expect(window.base <= last.windowStart)
        let samples = window.chunk(at: last.windowStart, segment: 256)
        #expect(samples.left[0] == 852)
        #expect(samples.left[147] == 999)
        #expect(samples.left[148] == 0)
        #expect(Array(samples.left[last.outputRange]) == Array(track[960 ..< 1000]))
    }

    @Test func finishedFrames() {
        let starts = [0, 192, 384]
        #expect(SeparationMixing.finishedFrame(afterChunk: 0, chunkStarts: starts, length: 500) == 192)
        #expect(SeparationMixing.finishedFrame(afterChunk: 1, chunkStarts: starts, length: 500) == 384)
        #expect(SeparationMixing.finishedFrame(afterChunk: 2, chunkStarts: starts, length: 500) == 500)
    }

    @Test func gatherHonoursStrides() {
        // [1, 2, 2, 3] with rows padded to 4 elements and channels 12 apart.
        let values: [Float] = (0 ..< 24).map { Float($0) }
        let rows = values.withUnsafeBufferPointer { buffer in
            SeparationTensors.gather(buffer.baseAddress!, shape: [1, 2, 2, 3], strides: [24, 12, 4, 1], channel: 1) { $0 }
        }
        #expect(rows == [12, 13, 14, 16, 17, 18])
        // [1, 3, 4] with every other element used.
        let flat = values.withUnsafeBufferPointer { buffer in
            SeparationTensors.gather(buffer.baseAddress!, shape: [1, 3, 4], strides: [24, 8, 2], channel: 2) { $0 }
        }
        #expect(flat == [16, 18, 20, 22])
        let missing = values.withUnsafeBufferPointer { buffer in
            SeparationTensors.gather(buffer.baseAddress!, shape: [1, 2, 12], strides: [24, 12, 1], channel: 2) { $0 }
        }
        #expect(missing == nil)
        // Half precision: 1, 0.5, -2.
        let half: [UInt16] = [0x3C00, 0x3800, 0xC000]
        let decoded = half.withUnsafeBufferPointer { buffer in
            SeparationTensors.gather(buffer.baseAddress!, shape: [1, 1, 3], strides: [3, 3, 1], channel: 0) {
                HalfFloat.float(fromBits: $0)
            }
        }
        #expect(decoded == [1, 0.5, -2])
    }
}

// MARK: - Editor

@Suite("Voice separation: editor", .serialized)
@MainActor
struct VoiceSeparationEditorTests {
    private func makeModel(_ body: (inout Project) -> Void) throws -> (EditorModel, URL) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("separation-\(UUID().uuidString)")
        let store = ProjectStore(documents: base)
        var project = try store.create()
        body(&project)
        try store.save(project)
        return (EditorModel(project: project, store: store, permissions: FakePermissions()), base)
    }

    @Test func applyIsOneUndoStep() throws {
        let clip = Clip(media: video(), sourceStart: 1, sourceDuration: 4)
        let (model, base) = try makeModel { $0.clips = [clip] }
        defer { try? FileManager.default.removeItem(at: base) }
        model.selection = .clip(clip.id)
        let source = try #require(model.separationSource)

        model.applySeparation(SeparatedFiles(voice: sound("v.m4a", duration: 4), music: sound("m.m4a", duration: 4)), from: source)
        #expect(model.project.audio.count == 2)
        #expect(model.project.clips[0].muted)
        #expect(model.toast != nil)
        if case .audio(_)? = model.selection {} else { Issue.record("the voice part should be selected") }
        model.undo()
        #expect(model.project.audio.isEmpty)
        #expect(model.project.clips[0] == clip)
        #expect(!model.canUndo)
    }

    @Test func nothingToSeparateShowsAMessage() throws {
        let photo = Clip(media: MediaRef(fileName: "p.jpg", kind: .photo, width: 10, height: 10, duration: 0, hasAudio: false),
                         sourceDuration: 3)
        let (model, base) = try makeModel { $0.clips = [photo] }
        defer { try? FileManager.default.removeItem(at: base) }
        model.selection = .clip(photo.id)
        model.separateVoice(mode: .both)
        #expect(model.toast == VoiceSeparationProblem.noSound.message)
        #expect(model.separationTask == nil)
        #expect(!model.canUndo)
    }

    @Test func panelFollowsClipsAndAudio() {
        #expect(Panel.voiceSeparation.follows(.mainClip))
        #expect(Panel.voiceSeparation.follows(.overlayClip))
        #expect(Panel.voiceSeparation.follows(.audio))
        #expect(!Panel.voiceSeparation.follows(.text))
    }
}

// MARK: - End to end with the tiny test model

private final class SeparationBundleAnchor {}

/// The TinySeparator test pack (vocals = the input spectrogram, everything else zero): in the test bundle, or next to
/// this file.
private func tinySeparatorPack() -> URL? {
    var candidates: [URL] = []
    if let resources = Bundle(for: SeparationBundleAnchor.self).resourceURL {
        candidates.append(resources.appendingPathComponent("ModelPacks/TinySeparator.opencutmodel"))
        candidates.append(resources.appendingPathComponent("Fixtures/ModelPacks/TinySeparator.opencutmodel"))
        candidates.append(resources.appendingPathComponent("TinySeparator.opencutmodel"))
    }
    candidates.append(URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("Fixtures/ModelPacks/TinySeparator.opencutmodel"))
    return candidates.first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("manifest.json").path) }
}

private func tinySeparatorModel() async throws -> InstalledModel {
    let pack = try #require(tinySeparatorPack(), "TinySeparator.opencutmodel fixture not found")
    let manifest = try ModelPackManifest.decode(Data(contentsOf: pack.appendingPathComponent("manifest.json")))
    let compiled = try await MLModel.compileModel(at: pack.appendingPathComponent(manifest.model))
    return InstalledModel(manifest: manifest, compiledURL: compiled, licenceText: "MIT (test fixture)")
}

/// A stereo test signal: two tones with a slow swell, different on each side.
private func tone(_ frames: Int) -> (left: [Float], right: [Float]) {
    let left: [Float] = (0 ..< frames).map { index in
        let time = Float(index) / 44_100
        return 0.3 * sin(2 * .pi * 440 * time) * (0.6 + 0.4 * sin(2 * .pi * 3 * time))
    }
    let right: [Float] = (0 ..< frames).map { index in
        let time = Float(index) / 44_100
        return 0.2 * sin(2 * .pi * 660 * time) + 0.05 * sin(2 * .pi * 97 * time)
    }
    return (left, right)
}

private func writeTone(to url: URL, frames: Int) throws {
    let format = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44_100, channels: 2, interleaved: false))
    let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
    buffer.frameLength = AVAudioFrameCount(frames)
    let signal = tone(frames)
    let channels = try #require(buffer.floatChannelData)
    for index in 0 ..< frames {
        channels[0][index] = signal.left[index]
        channels[1][index] = signal.right[index]
    }
    try file.write(from: buffer)
}

private func readChannels(_ url: URL) throws -> (left: [Float], right: [Float]) {
    let file = try AVAudioFile(forReading: url)
    let frames = AVAudioFrameCount(file.length)
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: max(1, frames)))
    try file.read(into: buffer)
    let channels = try #require(buffer.floatChannelData)
    let count = Int(buffer.frameLength)
    let left = Array(UnsafeBufferPointer(start: channels[0], count: count))
    let right = file.processingFormat.channelCount > 1 ? Array(UnsafeBufferPointer(start: channels[1], count: count)) : left
    return (left, right)
}

private func rms(_ values: [Float]) -> Float {
    guard !values.isEmpty else { return 0 }
    return (values.reduce(0) { $0 + $1 * $1 } / Float(values.count)).squareRoot()
}

/// Best normalised correlation of `b` against `a` over small shifts (AAC adds a short delay at the start).
private func bestCorrelation(_ a: [Float], _ b: [Float], from: Int, count: Int, maxLag: Int) -> Float {
    var best: Float = -1
    for lag in -maxLag ... maxLag {
        var dot: Float = 0
        var energyA: Float = 0
        var energyB: Float = 0
        for index in from ..< from + count {
            let other = index + lag
            guard other >= 0, other < b.count, index < a.count else { continue }
            dot += a[index] * b[other]
            energyA += a[index] * a[index]
            energyB += b[other] * b[other]
        }
        if energyA > 0, energyB > 0 { best = max(best, dot / (energyA * energyB).squareRoot()) }
    }
    return best
}

@Suite("Voice separation: tiny model", .serialized)
struct VoiceSeparationModelTests {
    @Test func oneChunkGivesTheMixAsVocals() async throws {
        let installed = try await tinySeparatorModel()
        defer { try? FileManager.default.removeItem(at: installed.compiledURL) }
        let separator = try SourceSeparator(model: installed)
        let segment = separator.parameters.segment
        let signal = tone(segment)
        let vocals = try separator.vocals(left: signal.left, right: signal.right)
        #expect(vocals.left.count == segment)
        #expect(vocals.right.count == segment)
        // Spectrogram round trip and both normalisations: the vocals stem is the chunk itself (plus the wave branch's
        // mean, which the fixture's zero `wave_out` turns into a tiny constant). A faithful demucs `_spec`/`_ispec` does not
        // round-trip in the first and last 1.5 hops (2 hops skipped) of a chunk (the real model compensates; overlap weights hide the
        // interior edges), so only the middle is compared.
        let edge = 2 * separator.parameters.hop
        let middle = edge ..< segment - edge
        let left = Array(vocals.left[middle])
        let expected = Array(signal.left[middle])
        #expect(maxDifference(left, expected) < 0.01)
        #expect(maxDifference(Array(vocals.right[middle]), Array(signal.right[middle])) < 0.01)
        let error = zip(left, expected).map { $0 - $1 }
        #expect(rms(error) < 0.03 * rms(expected))
    }

    @Test func separatesAFileIntoVoiceAndSilence() async throws {
        let installed = try await tinySeparatorModel()
        defer { try? FileManager.default.removeItem(at: installed.compiledURL) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("separation-e2e-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("tone.caf")
        let frames = 44_100
        try writeTone(to: source, frames: frames)

        let files = try await SourceSeparator.separate(source, start: 0.25, duration: 0.5, mode: .both, model: installed,
                                                       into: folder, progress: { _ in })
        let voice = try #require(files.voice)
        let music = try #require(files.music)
        #expect(voice.kind == .audio)
        #expect(abs(voice.duration - 0.5) < 0.06)
        #expect(abs(music.duration - 0.5) < 0.06)
        #expect(voice.displayName == String(localized: "Voz"))

        let mix = tone(frames)
        let offset = 11_025
        let expectedLeft = Array(mix.left[offset ..< offset + 22_050])
        let expectedRight = Array(mix.right[offset ..< offset + 22_050])
        let voiceSamples = try readChannels(folder.appendingPathComponent(voice.fileName))
        let musicSamples = try readChannels(folder.appendingPathComponent(music.fileName))
        // Away from the track's first and last samples (the spectrogram edges, see above, and the AAC delay):
        let inner = 2_400 ..< 19_000
        try #require(voiceSamples.left.count >= inner.upperBound && musicSamples.left.count >= inner.upperBound)
        // Voice ≈ mix (AAC is lossy and may shift a little): same level, same waveform.
        #expect(abs(rms(Array(voiceSamples.left[inner])) - rms(Array(expectedLeft[inner]))) < 0.1 * rms(expectedLeft))
        #expect(bestCorrelation(expectedLeft, voiceSamples.left, from: 4000, count: 8000, maxLag: 2200) > 0.98)
        #expect(bestCorrelation(expectedRight, voiceSamples.right, from: 4000, count: 8000, maxLag: 2200) > 0.98)
        // Music ≈ silence.
        #expect(rms(Array(musicSamples.left[inner])) < 0.05 * rms(expectedLeft))
        #expect(rms(Array(musicSamples.right[inner])) < 0.05 * rms(expectedRight))
    }

    @Test func voiceOnlyWritesOneFile() async throws {
        let installed = try await tinySeparatorModel()
        defer { try? FileManager.default.removeItem(at: installed.compiledURL) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("separation-one-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("tone.caf")
        try writeTone(to: source, frames: 22_050)
        let files = try await SourceSeparator.separate(source, start: 0, duration: 0.5, mode: .voiceOnly, model: installed,
                                                       into: folder, progress: { _ in })
        #expect(files.voice != nil)
        #expect(files.music == nil)
        let written = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".m4a") }
        #expect(written.count == 1)
    }

    @Test func otherKindsAreRefused() async throws {
        let installed = try await tinySeparatorModel()
        defer { try? FileManager.default.removeItem(at: installed.compiledURL) }
        let json = #"{"format": 1, "id": "x", "kind": "frameInterpolation", "name": "X", "version": "1", "licence": "MIT", "licenceFile": "LICENSE.txt", "source": "s", "model": "Model.mlpackage"}"#
        let manifest = try ModelPackManifest.decode(Data(json.utf8))
        let wrong = InstalledModel(manifest: manifest, compiledURL: installed.compiledURL, licenceText: "MIT")
        #expect(throws: SourceSeparationError.unsupportedModel) { _ = try SourceSeparator(model: wrong) }
    }
}
