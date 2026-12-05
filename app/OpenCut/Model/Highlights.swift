import Foundation

/// What the analyser measured on one sampled frame of a clip.
struct FrameMeasure: Sendable, Equatable {
    /// Source time of the frame, seconds.
    var time: Double
    /// Vision's overall aesthetics score (-1...1), nil when the request is not available.
    var aesthetics: Double?
    /// Vision marks screenshots, documents and receipts as "utility" pictures.
    var isUtility = false
    var faces = 0
    /// Mean edge strength (0...1); higher is sharper.
    var sharpness = 0.0
    /// Mean luminance (0...1).
    var brightness = 0.5
    /// Feature-print distance to the previous sample (0 for the first): large at a scene cut, small
    /// for a still shot, in between for motion.
    var change = 0.0
}

/// A sampled frame with its score.
struct HighlightSample: Sendable, Equatable {
    var time: Double
    var score: Double
    var change: Double
}

/// The analysed source range of one main-track clip.
struct HighlightSource: Sendable, Equatable {
    var clipID: UUID
    /// Source range, seconds.
    var start: Double
    var end: Double
    var samples: [HighlightSample]
}

/// A stretch of a source between two cuts.
struct HighlightScene: Sendable, Equatable {
    var start: Double
    var end: Double
    var samples: [HighlightSample]

    var duration: Double { end - start }
}

/// A piece of a clip chosen for the reel.
struct HighlightPick: Sendable, Equatable {
    var clipID: UUID
    /// Position of the source clip on the main track, for keeping the story in order.
    var order: Int
    /// Source time where the piece starts, and its length (at speed 1).
    var start: Double
    var duration: Double
    var score: Double
    /// The scene the piece comes from: beat snapping may lengthen or shorten the piece inside it.
    var sceneStart: Double
    var sceneEnd: Double
}

/// Highlight reel: scene cuts, scores and the choice of pieces that fill a target length. Pure.
enum Highlights {
    static let targets: [Double] = [15, 30, 60]
    /// Shortest piece worth showing.
    static let minimumPiece = 1.0
    /// Frames sampled per second of source, at most `maximumSamples` per clip.
    static let sampleRate = 2.0
    static let maximumSamples = 240
    /// How far a cut may move to land on a beat.
    static let beatTolerance = 0.6

    /// Source times to sample in a clip's range.
    static func sampleTimes(start: Double, end: Double) -> [Double] {
        let duration = max(0, end - start)
        guard duration > 0 else { return [] }
        let count = max(2, min(maximumSamples, Int((duration * sampleRate).rounded(.up))))
        let step = duration / Double(count)
        return (0 ..< count).map { start + step * (Double($0) + 0.5) }
    }

    /// Longest piece taken from one scene for a reel of `target` seconds (about eight pieces).
    static func pieceLength(for target: Double) -> Double {
        min(5, max(2, target / 8))
    }

    // MARK: Scores

    /// One score per frame, about 0...1: beauty (Vision's aesthetics, or sharpness when it is not
    /// available), faces, some motion, good exposure; utility pictures and blur are pushed down.
    static func scores(_ measures: [FrameMeasure]) -> [Double] {
        guard !measures.isEmpty else { return [] }
        let sharpest = max(0.0001, measures.map(\.sharpness).max() ?? 0)
        let changes = measures.map(\.change).filter { $0 > 0 }
        let typicalChange = max(0.0001, median(changes))
        return measures.map { measure in
            let sharp = min(1, measure.sharpness / sharpest)
            let beauty = measure.aesthetics.map { (min(1, max(-1, $0)) + 1) / 2 } ?? sharp
            let faces = Double(min(measure.faces, 2)) / 2
            // Some motion is lively; a jump many times the usual is a cut, not motion.
            let relative = measure.change / typicalChange
            let motion = relative <= 2 ? relative / 2 : max(0, 1 - (relative - 2) / 4)
            let exposure = 1 - min(1, abs(measure.brightness - 0.5) * 2.5)
            var score = 0.45 * beauty + 0.2 * faces + 0.15 * motion + 0.1 * sharp + 0.1 * exposure
            if measure.isUtility { score -= 0.3 }
            return score
        }
    }

    static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
    }

    // MARK: Scenes

    /// Splits a source range at scene cuts: a sample whose change is at least `factor` times the typical
    /// change (and above `floor`) starts a new scene. The cut sits halfway between the two samples.
    static func scenes(samples: [HighlightSample], start: Double, end: Double, factor: Double = 3, floor: Double = 0.05) -> [HighlightScene] {
        guard !samples.isEmpty, end > start else { return [] }
        let typical = median(samples.map(\.change).filter { $0 > 0 })
        let threshold = max(floor, typical * factor)
        var scenes: [HighlightScene] = []
        var current: [HighlightSample] = []
        var sceneStart = start
        for (index, sample) in samples.enumerated() {
            if index > 0, sample.change >= threshold, !current.isEmpty {
                let cut = (samples[index - 1].time + sample.time) / 2
                scenes.append(HighlightScene(start: sceneStart, end: cut, samples: current))
                sceneStart = cut
                current = []
            }
            current.append(sample)
        }
        scenes.append(HighlightScene(start: sceneStart, end: end, samples: current))
        return scenes
    }

    /// Mean score of the samples inside `[from, from + length]` (the nearest sample when none falls inside).
    static func meanScore(of samples: [HighlightSample], from: Double, length: Double) -> Double {
        let inside = samples.filter { $0.time >= from - 1e-9 && $0.time <= from + length + 1e-9 }
        if !inside.isEmpty { return inside.reduce(0) { $0 + $1.score } / Double(inside.count) }
        let middle = from + length / 2
        return samples.min { abs($0.time - middle) < abs($1.time - middle) }?.score ?? 0
    }

    /// Where the best `length` seconds of a scene start (windows start at the scene start or at a sample).
    static func bestWindow(in scene: HighlightScene, length: Double) -> Double {
        let latest = scene.end - length
        guard latest > scene.start + 1e-9 else { return scene.start }
        var starts = [scene.start] + scene.samples.map { $0.time - 0.25 }.map { min(latest, max(scene.start, $0)) }
        starts.append(latest)
        var best = scene.start
        var bestScore = -Double.infinity
        for candidate in starts {
            let score = meanScore(of: scene.samples, from: candidate, length: length)
            if score > bestScore + 1e-9 {
                best = candidate
                bestScore = score
            }
        }
        return best
    }

    /// One candidate piece per scene that is long enough: its best window of up to `pieceLength`.
    static func candidates(_ sources: [HighlightSource], pieceLength: Double) -> [HighlightPick] {
        var result: [HighlightPick] = []
        for (order, source) in sources.enumerated() {
            for scene in scenes(samples: source.samples, start: source.start, end: source.end) {
                let length = min(pieceLength, scene.duration)
                guard length >= minimumPiece - 1e-9 else { continue }
                let from = bestWindow(in: scene, length: length)
                result.append(HighlightPick(clipID: source.clipID, order: order, start: from, duration: length,
                                            score: meanScore(of: scene.samples, from: from, length: length),
                                            sceneStart: scene.start, sceneEnd: scene.end))
            }
        }
        return result
    }

    /// The best pieces until the reel reaches `target` seconds, back in story order. The last piece is
    /// shortened to fit when what is left is at least `minimumPiece`. With too little material, every
    /// candidate is used.
    static func select(_ candidates: [HighlightPick], target: Double) -> [HighlightPick] {
        let ranked = candidates.enumerated().sorted { a, b in
            a.element.score != b.element.score ? a.element.score > b.element.score : a.offset < b.offset
        }.map(\.element)
        var chosen: [HighlightPick] = []
        var total = 0.0
        for candidate in ranked {
            let left = target - total
            if left < minimumPiece - 1e-9 { break }
            var piece = candidate
            if piece.duration > left {
                // Keep the middle of the window, where the score was measured.
                piece.start += (piece.duration - left) / 2
                piece.duration = left
            }
            chosen.append(piece)
            total += piece.duration
        }
        return chosen.sorted { ($0.order, $0.start) < ($1.order, $1.start) }
    }

    /// Moves each cut of the reel (the end of each piece, in order) to the nearest beat within
    /// `tolerance`, by lengthening or shortening the piece inside its scene. `beats` are reel times
    /// (the reel starts at 0). Pieces never get shorter than `minimumPiece`.
    static func snap(_ picks: [HighlightPick], toBeats beats: [Double], tolerance: Double = beatTolerance) -> [HighlightPick] {
        guard !beats.isEmpty else { return picks }
        let sortedBeats = beats.sorted()
        var result: [HighlightPick] = []
        var time = 0.0
        for pick in picks {
            var piece = pick
            let longest = max(piece.duration, piece.sceneEnd - piece.start)
            let wanted = time + piece.duration
            let usable = sortedBeats.filter { beat in
                let length = beat - time
                return length >= minimumPiece - 1e-9 && length <= longest + 1e-9 && abs(beat - wanted) <= tolerance + 1e-9
            }
            if let beat = usable.min(by: { abs($0 - wanted) < abs($1 - wanted) }) {
                piece.duration = beat - time
            }
            result.append(piece)
            time += piece.duration
        }
        return result
    }

    /// The whole choice: scenes, candidates, selection and (optionally) beat snapping.
    static func plan(_ sources: [HighlightSource], target: Double, beats: [Double] = []) -> [HighlightPick] {
        let picks = select(candidates(sources, pieceLength: pieceLength(for: target)), target: target)
        return snap(picks, toBeats: beats)
    }
}

extension Project {
    /// Main-track clips the highlight reel can use: video clips (not gaps, groups or photos).
    var highlightSourceClips: [Clip] {
        clips.filter { $0.media.kind == .video && !$0.isGapClip && !$0.isCompound && $0.sourceDuration > 0 }
    }

    /// Replaces the main track with the chosen pieces, in order. Each piece is a copy of its clip
    /// (look, volume, crop, filter and stabilization kept) at speed 1, without its speed curve,
    /// keyframes, animations, fades or transition, which belonged to the old timing. Overlays, texts,
    /// audio and markers stay where they are. Returns false (nothing changed) when no pick matches a clip.
    @discardableResult
    mutating func applyHighlights(_ picks: [HighlightPick]) -> Bool {
        var reel: [Clip] = []
        for pick in picks where pick.duration > 0 {
            guard let original = clips.first(where: { $0.id == pick.clipID }) else { continue }
            var clip = original
            clip.id = UUID()
            clip.sourceStart = max(0, pick.start)
            clip.sourceDuration = max(Timeline.minimumDuration, pick.duration)
            clip.speed = 1
            clip.speedCurve = nil
            clip.keyframes = []
            clip.animationIn = ItemAnimation()
            clip.animationOut = ItemAnimation()
            clip.fadeIn = 0
            clip.fadeOut = 0
            clip.transitionOut = nil
            reel.append(clip)
        }
        guard !reel.isEmpty else { return false }
        clips = reel
        return true
    }
}
