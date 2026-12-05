import Foundation

/// A stretch of time on the timeline, in seconds.
struct TimeSpan: Sendable, Equatable {
    var start: Double
    var end: Double

    var duration: Double { end - start }
}

/// Why a stretch is proposed for removal.
enum CutReason: String, Sendable, Equatable {
    case silence, filler
}

/// A stretch the user can review (keep or cut) before the cuts are applied.
struct ProposedCut: Sendable, Equatable, Identifiable {
    var start: Double
    var end: Double
    var reason: CutReason
    /// The filler words heard there (filler cuts only).
    var text: String?
    /// Whether it will be cut. Fillers that are also ordinary words ("like", "tipo") start off.
    var enabled = true

    var id: String { "\(reason.rawValue)-\(start)" }
    var duration: Double { end - start }
    var span: TimeSpan { TimeSpan(start: start, end: end) }
}

/// Options for finding silences.
struct SilenceSettings: Sendable, Equatable {
    /// Level under which the sound counts as silence, in dBFS.
    var threshold: Double = -40
    /// Shortest silence worth cutting, in seconds.
    var minimumSilence: Double = 0.6
    /// Silence kept at each side of a cut so speech does not sound clipped, in seconds.
    var padding: Double = 0.15
}

/// Sums the sound into RMS levels, one per window, without keeping the samples (long timelines
/// are read in chunks).
struct LevelMeter: Sendable {
    let windowSize: Int
    private(set) var levels: [Float] = []
    private var sum: Double = 0
    private var count = 0

    init(sampleRate: Double, window: Double) {
        windowSize = max(1, Int((sampleRate * window).rounded()))
    }

    mutating func add<Samples: Sequence>(_ samples: Samples) where Samples.Element == Float {
        for sample in samples {
            sum += Double(sample) * Double(sample)
            count += 1
            if count == windowSize { closeWindow() }
        }
    }

    /// Closes the last, partial window.
    mutating func finish() {
        if count > 0 { closeWindow() }
    }

    private mutating func closeWindow() {
        levels.append(Float((sum / Double(count)).squareRoot()))
        sum = 0
        count = 0
    }
}

/// Removing silences and filler words: finding what to cut (from sound levels and transcript
/// words) and cutting it from the main track. Pure; the sound and the words come from the engine.
enum SilenceCut {
    /// Length of one level window, in seconds.
    static let window = 0.02
    /// Cuts shorter than this are not worth it.
    static let minimumCut = 0.1

    static func decibels(_ rms: Float) -> Double {
        20 * log10(max(Double(rms), 1e-9))
    }

    /// RMS level of every window of `samples` (convenience for whole buffers and tests).
    static func levels(samples: [Float], sampleRate: Double, window: Double = SilenceCut.window) -> [Float] {
        var meter = LevelMeter(sampleRate: sampleRate, window: window)
        meter.add(samples)
        meter.finish()
        return meter.levels
    }

    /// Silent stretches: runs of windows under the threshold that last at least the minimum,
    /// shrunk by the padding at each side (not at the very start or end of the sound).
    static func silences(levels: [Float], window: Double = SilenceCut.window, settings: SilenceSettings) -> [TimeSpan] {
        var result: [TimeSpan] = []
        let total = Double(levels.count) * window
        var runStart: Int?
        func close(at index: Int) {
            guard let first = runStart else { return }
            runStart = nil
            let start = Double(first) * window
            let end = Double(index) * window
            guard end - start >= settings.minimumSilence - 1e-9 else { return }
            let paddedStart = first == 0 ? start : start + settings.padding
            let paddedEnd = index >= levels.count ? min(end, total) : end - settings.padding
            if paddedEnd - paddedStart >= minimumCut - 1e-9 {
                result.append(TimeSpan(start: paddedStart, end: paddedEnd))
            }
        }
        for (index, level) in levels.enumerated() {
            if decibels(level) < settings.threshold {
                if runStart == nil { runStart = index }
            } else {
                close(at: index)
            }
        }
        close(at: levels.count)
        return result
    }

    // MARK: Filler words

    /// Default filler words per language (the first part of the language code).
    static func defaultFillers(language: String) -> [String] {
        switch language.lowercased().prefix(2) {
        case "pt": ["é", "ãh", "hum", "tipo", "né"]
        case "en": ["um", "uh", "like", "you know"]
        default: []
        }
    }

    /// Fillers that are also ordinary words: their cuts start unticked, to be checked one by one.
    static let ambiguousFillers: Set<String> = ["é", "tipo", "né", "like", "you know"]

    /// Reads a comma-separated list typed by the user ("um, uh, you know").
    static func fillers(fromList text: String) -> [String] {
        text.split(separator: ",").map { normalized(String($0)) }.filter { !$0.isEmpty }
    }

    /// Lower case, without punctuation around it and with single spaces.
    static func normalized(_ text: String) -> String {
        let trimmed = text.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.symbols).union(.whitespacesAndNewlines))
        return trimmed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Cuts for the filler words (and phrases) in `words`, longest phrase first.
    static func fillerCuts(words: [HeardWord], fillers: [String]) -> [ProposedCut] {
        let phrases = Set(fillers.map(normalized).filter { !$0.isEmpty })
            .map { $0.split(separator: " ").map(String.init) }
            .sorted { $0.count > $1.count }
        guard !phrases.isEmpty else { return [] }
        let tokens = words.map { normalized($0.text) }
        var cuts: [ProposedCut] = []
        var index = 0
        while index < words.count {
            if let phrase = phrases.first(where: { candidate in
                index + candidate.count <= words.count && Array(tokens[index ..< index + candidate.count]) == candidate
            }) {
                let first = words[index]
                let last = words[index + phrase.count - 1]
                let joined = phrase.joined(separator: " ")
                let end = max(first.start, last.start + last.duration)
                if end > first.start {
                    cuts.append(ProposedCut(start: first.start, end: end, reason: .filler, text: joined,
                                            enabled: !ambiguousFillers.contains(joined)))
                }
                index += phrase.count
            } else {
                index += 1
            }
        }
        return cuts
    }

    // MARK: Proposals

    /// Stretches of the main track whose sound can be judged: video clips with sound that is heard
    /// (not muted, not extracted), without the time shared with a transition. Photos, gaps and
    /// groups are never cut.
    static func eligibleSpans(_ clips: [Clip]) -> [TimeSpan] {
        let starts = Timeline.starts(of: clips)
        var spans: [TimeSpan] = []
        for index in clips.indices {
            let clip = clips[index]
            guard clip.media.kind == .video, clip.hasAudibleSound, !clip.isGapClip, !clip.isCompound else { continue }
            let start = starts[index] + Timeline.transitionDuration(after: index - 1, in: clips)
            let end = starts[index] + clip.duration - Timeline.transitionDuration(after: index, in: clips)
            if end - start >= minimumCut { spans.append(TimeSpan(start: start, end: end)) }
        }
        return spans
    }

    /// The parts of `spans` that fall inside `allowed`, each at least `minimumCut` long.
    static func clip(_ spans: [TimeSpan], to allowed: [TimeSpan]) -> [TimeSpan] {
        var result: [TimeSpan] = []
        for span in spans {
            for area in allowed {
                let start = max(span.start, area.start)
                let end = min(span.end, area.end)
                if end - start >= minimumCut - 1e-9 { result.append(TimeSpan(start: start, end: end)) }
            }
        }
        return result.sorted { $0.start < $1.start }
    }

    /// Sorted, with overlapping (or nearly touching) spans joined.
    static func union(_ spans: [TimeSpan], gap: Double = 0.01) -> [TimeSpan] {
        var result: [TimeSpan] = []
        for span in spans.sorted(by: { $0.start < $1.start }) where span.end > span.start {
            if let last = result.last, span.start <= last.end + gap {
                result[result.count - 1].end = max(last.end, span.end)
            } else {
                result.append(span)
            }
        }
        return result
    }

    /// Everything proposed for removal, in time order, limited to the eligible spans.
    static func proposals(levels: [Float]?, window: Double = SilenceCut.window, settings: SilenceSettings,
                          words: [HeardWord], fillers: [String], eligible: [TimeSpan]) -> [ProposedCut] {
        var cuts: [ProposedCut] = []
        if let levels {
            let silent = clip(silences(levels: levels, window: window, settings: settings), to: eligible)
            cuts += union(silent).map { ProposedCut(start: $0.start, end: $0.end, reason: .silence) }
        }
        for filler in fillerCuts(words: words, fillers: fillers) {
            // A filler that crosses the edge of an eligible stretch is kept only for the part inside.
            for part in clip([filler.span], to: eligible) {
                var cut = filler
                cut.start = part.start
                cut.end = part.end
                cuts.append(cut)
            }
        }
        return cuts.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }
}

extension Project {
    /// Cuts `spans` out of the main track and closes the gaps (ripple), like "delete and close the
    /// gap": main clips are split at the edges and the middle removed; overlays, texts, audio and
    /// markers after each cut move earlier by its length; captions entirely inside a cut are
    /// removed (they belonged to the removed speech); other items that start inside a cut stay.
    /// Only the eligible parts of the main track (`SilenceCut.eligibleSpans`) are cut. Returns the
    /// seconds removed.
    @discardableResult
    mutating func cutMainSpans(_ spans: [TimeSpan]) -> Double {
        let pieces = SilenceCut.clip(SilenceCut.union(spans), to: SilenceCut.eligibleSpans(clips))
        var removed = 0.0
        for piece in pieces.reversed() {
            removed += cutMainPiece(piece)
        }
        return removed
    }

    /// Cuts one stretch that lies inside a single main clip; returns the seconds removed.
    private mutating func cutMainPiece(_ piece: TimeSpan) -> Double {
        let starts = Timeline.starts(of: clips)
        guard let index = clips.indices.first(where: { index in
            starts[index] <= piece.start + 1e-6 && piece.end <= starts[index] + clips[index].duration + 1e-6
        }) else { return 0 }
        let clipStart = starts[index]
        let clipEnd = clipStart + clips[index].duration
        let minimum = Timeline.minimumDuration
        // Never leave a sliver of the clip at either side.
        let start = piece.start - clipStart < minimum ? clipStart : piece.start
        let end = clipEnd - piece.end < minimum ? clipEnd : piece.end
        guard end - start >= minimum - 1e-9 else { return 0 }
        if end < clipEnd {
            guard let (left, right) = Self.split(clips[index], atLocal: end - clipStart) else { return 0 }
            clips[index] = left
            clips.insert(right, at: index + 1)
        }
        var target = clips[index].id
        if start > clipStart {
            guard let (left, right) = Self.split(clips[index], atLocal: start - clipStart) else { return 0 }
            clips[index] = left
            clips.insert(right, at: index + 1)
            target = right.id
        }
        overlays.removeAll { item in
            item.text?.isCaption == true && item.start >= start - 1e-6 && item.end <= end + 1e-6
        }
        let before = Timeline.mainDuration(of: clips)
        rippleDeleteClip(target)
        return max(0, before - Timeline.mainDuration(of: clips))
    }
}
