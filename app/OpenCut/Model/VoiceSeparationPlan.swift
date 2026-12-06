import Foundation

/// "Separar voz" (056): the pure parts of separating a clip's voice from its music with the installed Demucs
/// model pack. What to separate (`SeparationSource`), what to write (`VoiceSeparationMode`), the streaming
/// bookkeeping of the chunked overlap-add (`SeparationWindow`, `SeparationAccumulator`, `RunningStats`), reading
/// strided model outputs (`SeparationTensors`) and the project edit (`Project.addSeparatedAudio`).
/// The Core ML and AVFoundation side is `Engine/SourceSeparator.swift`.

/// Which stems the user keeps.
enum VoiceSeparationMode: String, CaseIterable, Identifiable, Sendable {
    case both, voiceOnly, musicOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .both: String(localized: "Voz e música")
        case .voiceOnly: String(localized: "Só a voz")
        case .musicOnly: String(localized: "Só a música")
        }
    }

    var writesVoice: Bool { self != .musicOnly }
    var writesMusic: Bool { self != .voiceOnly }
}

/// Why "Separar voz" cannot start.
enum VoiceSeparationProblem: Equatable, Sendable {
    case noSound
    case noModel

    var message: String {
        switch self {
        case .noSound: String(localized: "Selecione um clipe com som ou um áudio.")
        case .noModel: String(localized: "Instale o pacote Demucs em Ajustes → Modelos de IA, na tela de projetos.")
        }
    }

    static func check(source: SeparationSource?, hasModel: Bool) -> VoiceSeparationProblem? {
        guard source != nil else { return .noSound }
        guard hasModel else { return .noModel }
        return nil
    }
}

/// The sound to separate: a media file, the part of it the item uses, and how the item plays it.
struct SeparationSource: Equatable, Sendable {
    let selection: Selection
    let media: MediaRef
    /// Seconds into the file.
    let sourceStart: Double
    /// Seconds of the file used (at speed 1).
    let sourceDuration: Double
    /// Where the item starts on the timeline.
    let start: Double
    let speed: Double
    /// Volume the separated items get (the item's own volume; 1 when the item was muted).
    let volume: Double
    let fadeIn: Double
    let fadeOut: Double
    /// The original's ducking, kept on the music part when the original was music.
    let ducking: AudioDucking?

    /// Sample frames of the used range at `sampleRate`.
    func frameCount(sampleRate: Int) -> Int {
        SeparationSource.frameCount(seconds: sourceDuration, sampleRate: sampleRate)
    }

    static func frameCount(seconds: Double, sampleRate: Int) -> Int {
        guard seconds > 0, sampleRate > 0 else { return 0 }
        return Int((seconds * Double(sampleRate)).rounded())
    }

    /// Longest source part separated at once (keeps the job's time reasonable; memory is bounded anyway).
    static let maximumDuration: Double = 20 * 60
}

extension Project {
    /// What "Separar voz" would separate for `selection`: a main or overlay video clip with sound, or an audio item.
    /// Nil for photos, gaps, groups, texts, transitions and clips without sound.
    func separationSource(for selection: Selection?) -> SeparationSource? {
        guard let selection else { return nil }
        switch selection {
        case .clip(let id), .overlay(let id):
            guard let clip = clip(id), clip.media.kind == .video, clip.media.hasAudio, !clip.isCompound, !clip.isGapClip,
                  clip.sourceDuration > 0, let begin = start(of: selection) else { return nil }
            return SeparationSource(selection: selection, media: clip.media, sourceStart: clip.sourceStart,
                                    sourceDuration: clip.sourceDuration, start: begin, speed: clip.speed,
                                    volume: clip.muted ? 1 : clip.volume, fadeIn: clip.fadeIn, fadeOut: clip.fadeOut,
                                    ducking: nil)
        case .audio(let id):
            guard let index = audioIndex(id) else { return nil }
            let item = audio[index]
            guard item.sourceDuration > 0 else { return nil }
            return SeparationSource(selection: selection, media: item.media, sourceStart: item.sourceStart,
                                    sourceDuration: item.sourceDuration, start: item.start, speed: item.speed,
                                    volume: item.volume > 0.01 ? item.volume : 1, fadeIn: item.fadeIn, fadeOut: item.fadeOut,
                                    ducking: item.role == .music ? item.ducking : nil)
        case .transition:
            return nil
        }
    }

    /// Adds the separated files as audio items at the source's timeline start with its speed (lanes are found by the
    /// timeline layout: an item never overlaps another on its lane) and silences the original, like `extractAudio`:
    /// a clip is muted, an audio item gets volume 0. The files hold the source's used range from their time 0.
    /// Returns the new items' ids (voice first).
    @discardableResult
    mutating func addSeparatedAudio(from source: SeparationSource, voice: MediaRef?, music: MediaRef?) -> [UUID] {
        guard exists(source.selection), voice != nil || music != nil else { return [] }
        var items: [AudioItem] = []
        if let voice { items.append(Self.separatedItem(voice, role: .voiceover, ducking: nil, from: source)) }
        if let music { items.append(Self.separatedItem(music, role: .music, ducking: source.ducking, from: source)) }
        audio.append(contentsOf: items)
        switch source.selection {
        case .clip(let id), .overlay(let id):
            updateClip(id) { $0.muted = true }
        case .audio(let id):
            updateAudio(id) { $0.volume = 0 }
        case .transition:
            break
        }
        return items.map(\.id)
    }

    /// One separated file as an audio item placed like the source.
    private static func separatedItem(_ media: MediaRef, role: AudioRole, ducking: AudioDucking?,
                                      from source: SeparationSource) -> AudioItem {
        let length = media.duration > 0 ? min(source.sourceDuration, media.duration) : source.sourceDuration
        var item = AudioItem(media: media, role: role, start: source.start, sourceStart: 0, sourceDuration: length)
        item.speed = source.speed
        item.volume = source.volume
        item.fadeIn = source.fadeIn
        item.fadeOut = source.fadeOut
        item.ducking = ducking
        return item
    }
}

// MARK: - Streaming bookkeeping

/// Mean and unbiased standard deviation of a stream of values (the track normalisation of demucs `separate`,
/// computed without holding the track). Same results as `SeparationMath.meanStd` up to rounding.
struct RunningStats: Equatable, Sendable {
    private(set) var count = 0
    private var sum: Double = 0
    private var sumOfSquares: Double = 0

    mutating func add(_ value: Float) {
        let double = Double(value)
        count += 1
        sum += double
        sumOfSquares += double * double
    }

    var mean: Float { count > 0 ? Float(sum / Double(count)) : 0 }

    /// torch.std (n − 1); 0 for fewer than two values.
    var std: Float {
        guard count > 1 else { return 0 }
        let average = sum / Double(count)
        let variance = max(0, (sumOfSquares - Double(count) * average * average) / Double(count - 1))
        return Float(variance.squareRoot())
    }
}

/// The decoded source samples the next chunks still need (two channels), from absolute frame `base` on.
struct SeparationWindow: Equatable, Sendable {
    private(set) var base = 0
    private(set) var left: [Float] = []
    private(set) var right: [Float] = []

    /// Absolute frame after the last held sample.
    var end: Int { base + left.count }

    mutating func append(left newLeft: [Float], right newRight: [Float]) {
        let count = min(newLeft.count, newRight.count)
        left.append(contentsOf: newLeft.prefix(count))
        right.append(contentsOf: newRight.prefix(count))
    }

    /// `segment` frames from absolute frame `start`, zero where nothing is held (past the end of the track).
    func chunk(at start: Int, segment: Int) -> (left: [Float], right: [Float]) {
        var chunkLeft = [Float](repeating: 0, count: max(0, segment))
        var chunkRight = chunkLeft
        let from = max(start, base)
        let to = min(start + segment, end)
        if from < to {
            for frame in from ..< to {
                chunkLeft[frame - start] = left[frame - base]
                chunkRight[frame - start] = right[frame - base]
            }
        }
        return (chunkLeft, chunkRight)
    }

    /// The held samples in `[from, to)` (clamped to what is held).
    func samples(from: Int, to: Int) -> (left: [Float], right: [Float]) {
        let lower = max(from, base) - base
        let upper = min(to, end) - base
        guard lower < upper else { return ([], []) }
        return (Array(left[lower ..< upper]), Array(right[lower ..< upper]))
    }

    /// Forgets the samples before absolute frame `frame`.
    mutating func drop(before frame: Int) {
        let count = min(max(0, frame - base), left.count)
        guard count > 0 else { return }
        left.removeFirst(count)
        right.removeFirst(count)
        base += count
    }
}

/// Weighted overlap-add of one stem (two channels) for the frames not yet written: `Σ weight × chunk` and `Σ weight`
/// from absolute frame `base` on. `takeFinished` divides and hands out the frames no later chunk touches.
struct SeparationAccumulator: Equatable, Sendable {
    private(set) var base = 0
    private var left: [Float] = []
    private var right: [Float] = []
    private var weights: [Float] = []

    /// Adds `weight × chunk` for the chunk starting at absolute frame `start`, cropped to the track's `length`.
    mutating func add(left chunkLeft: [Float], right chunkRight: [Float], at start: Int, weights chunkWeights: [Float],
                      length: Int) {
        let count = min(chunkLeft.count, chunkRight.count, chunkWeights.count, max(0, length - start))
        guard count > 0, start >= base else { return }
        let needed = start + count - base
        if weights.count < needed {
            let grow = needed - weights.count
            left.append(contentsOf: repeatElement(0, count: grow))
            right.append(contentsOf: repeatElement(0, count: grow))
            weights.append(contentsOf: repeatElement(0, count: grow))
        }
        let offset = start - base
        for index in 0 ..< count {
            let weight = chunkWeights[index]
            left[offset + index] += weight * chunkLeft[index]
            right[offset + index] += weight * chunkRight[index]
            weights[offset + index] += weight
        }
    }

    /// The averaged frames in `[base, frame)` (zero where no chunk had weight), then forgets them.
    mutating func takeFinished(upTo frame: Int) -> (left: [Float], right: [Float]) {
        let count = max(0, frame - base)
        guard count > 0 else { return ([], []) }
        var outLeft = [Float](repeating: 0, count: count)
        var outRight = [Float](repeating: 0, count: count)
        let held = min(count, weights.count)
        for index in 0 ..< held where weights[index] > 0 {
            outLeft[index] = left[index] / weights[index]
            outRight[index] = right[index] / weights[index]
        }
        left.removeFirst(held)
        right.removeFirst(held)
        weights.removeFirst(held)
        base = frame
        return (outLeft, outRight)
    }
}

/// Track normalisation and the two-stem result.
enum SeparationMixing {
    /// `(x − mean) / std`, with a std of 0 read as 1 (silence stays silence).
    static func normalise(_ values: [Float], mean: Float, std: Float) -> [Float] {
        let scale = std > 0 ? 1 / std : 1
        return values.map { ($0 - mean) * scale }
    }

    /// `x × std + mean`, the inverse of `normalise`.
    static func denormalise(_ values: [Float], mean: Float, std: Float) -> [Float] {
        let scale = std > 0 ? std : 1
        return values.map { $0 * scale + mean }
    }

    /// The music part: the mix without the voice.
    static func music(mix: [Float], voice: [Float]) -> [Float] {
        zip(mix, voice).map { $0 - $1 }
    }

    /// The frame up to which every sample is final once the chunk at `chunkStarts[index]` was added: the next chunk's
    /// start, or the track end after the last chunk.
    static func finishedFrame(afterChunk index: Int, chunkStarts: [Int], length: Int) -> Int {
        index + 1 < chunkStarts.count ? min(chunkStarts[index + 1], length) : length
    }

    /// The first frame the window of the chunk after `index` needs (the track end after the last chunk): samples before
    /// it, and before the finished frame, can be forgotten.
    static func keepFrom(afterChunk index: Int, chunkStarts: [Int], segment: Int, length: Int) -> Int {
        let finished = finishedFrame(afterChunk: index, chunkStarts: chunkStarts, length: length)
        guard index + 1 < chunkStarts.count else { return finished }
        let next = SeparationChunk(start: chunkStarts[index + 1], segment: segment, trackLength: length)
        return min(finished, max(0, next.windowStart))
    }
}

/// Where one chunk's model window sits, as demucs `apply_model` / `TensorChunk.padded` does it: a chunk shorter than
/// `segment` (the last one or two) gets a window centred on it and filled with the neighbouring track samples, zeros only
/// outside the track; the output is centre-trimmed back to the chunk.
struct SeparationChunk: Equatable, Sendable {
    /// First track frame of the chunk.
    let start: Int
    /// Frames of the chunk (`segment`, or fewer at the end of the track).
    let length: Int
    /// First track frame of the model window (`segment` frames; may be negative or run past the track).
    let windowStart: Int
    /// Frames of the window that hold track samples (the rest are zeros), in window coordinates.
    let validWindow: Range<Int>

    init(start: Int, segment: Int, trackLength: Int) {
        self.start = start
        length = max(0, min(segment, trackLength - start))
        windowStart = start - (segment - length) / 2
        let lower = min(segment, max(0, -windowStart))
        validWindow = lower ..< max(lower, min(segment, trackLength - windowStart))
    }

    /// Where the chunk's output starts in the window's output.
    var offset: Int { start - windowStart }

    /// The window frames that belong to the chunk, in window coordinates.
    var outputRange: Range<Int> { offset ..< offset + length }
}

// MARK: - Model outputs

/// Reads one channel of a `[1, C, …]` model output laid out with arbitrary strides (Core ML may pad rows).
enum SeparationTensors {
    /// The values of `channel` in row-major order of the dimensions after it (`[1, C, N]` or `[1, C, H, W]`), or nil
    /// when the shape is not one of those or the channel is missing.
    static func gather<Element>(_ source: UnsafePointer<Element>, shape: [Int], strides: [Int], channel: Int,
                                convert: (Element) -> Float) -> [Float]? {
        guard shape.count == strides.count, shape.count == 3 || shape.count == 4, channel >= 0, channel < shape[1] else {
            return nil
        }
        let base = source + channel * strides[1]
        if shape.count == 3 {
            let count = shape[2]
            var values = [Float](repeating: 0, count: max(0, count))
            for index in 0 ..< count { values[index] = convert(base[index * strides[2]]) }
            return values
        }
        let rows = shape[2]
        let columns = shape[3]
        var values = [Float](repeating: 0, count: max(0, rows * columns))
        for row in 0 ..< rows {
            let line = base + row * strides[2]
            for column in 0 ..< columns { values[row * columns + column] = convert(line[column * strides[3]]) }
        }
        return values
    }
}
