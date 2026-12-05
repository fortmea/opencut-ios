import Foundation

/// Per-item setting: the music item lowers while other sound plays. nil on the item means off.
struct AudioDucking: Codable, Sendable, Hashable {
    /// How much the volume drops under other sound, 0...1 (0.6 leaves 40 % of the volume).
    var amount: Double = 0.6
    /// What the item lowers under. New items follow the voice; files saved before this choice existed
    /// decode as `.allSound` (see `LenientDecoding.swift`), which is what they always did.
    var trigger: DuckTrigger = .voice
    /// Also lowers under speech detected in clips and other sound (`Project.detectedSpeech`). Nil (off) in
    /// files written before this choice existed; stored apart from `trigger` so older versions still read
    /// the file.
    var detectedSpeech: Bool?
    static let range: ClosedRange<Double> = 0.1 ... 0.95
}

/// What makes a ducked item go down.
enum DuckTrigger: String, Codable, Sendable, CaseIterable {
    /// Voice-overs and text to speech only.
    case voice
    /// Every sound: clips with audio, overlays, voice-overs and other audio items.
    case allSound

    /// The spans this choice reacts to.
    func spans(voice: [(start: Double, end: Double)], allSound: [(start: Double, end: Double)]) -> [(start: Double, end: Double)] {
        self == .voice ? voice : allSound
    }
}

/// A moment of the volume envelope of one audio item (a time on the timeline and the volume then).
struct EnvelopePoint: Equatable, Sendable {
    var time: Double
    var volume: Double
}

/// Audio ducking and the final volume envelope of an item. Pure: no AVFoundation.
enum Ducking {
    /// Seconds the music takes to go down before the voice, and to come back after it.
    static let attack = 0.2
    static let release = 0.5

    /// The trigger spans clipped to the item, sorted and merged (also when the gap between two is
    /// too short to come back up).
    static func intervals(triggers: [(start: Double, end: Double)], itemStart: Double, itemEnd: Double) -> [(start: Double, end: Double)] {
        let clipped = triggers.compactMap { span -> (start: Double, end: Double)? in
            let s = max(itemStart, span.start)
            let e = min(itemEnd, span.end)
            return e - s > 0.01 ? (s, e) : nil
        }.sorted { $0.start < $1.start }
        var merged: [(start: Double, end: Double)] = []
        for span in clipped {
            if let last = merged.last, span.start - last.end < attack + release {
                merged[merged.count - 1].end = max(last.end, span.end)
            } else {
                merged.append(span)
            }
        }
        return merged
    }

    /// Breakpoints of the duck gain (1 = untouched) over the item; linear in between.
    static func gainPoints(triggers: [(start: Double, end: Double)], itemStart: Double, itemEnd: Double, amount: Double) -> [EnvelopePoint] {
        let low = 1 - min(1, max(0, amount))
        var points: [EnvelopePoint] = []
        for span in intervals(triggers: triggers, itemStart: itemStart, itemEnd: itemEnd) {
            if span.start - attack >= itemStart {
                points.append(EnvelopePoint(time: span.start - attack, volume: 1))
                points.append(EnvelopePoint(time: span.start, volume: low))
            } else {
                // Already speaking at the item's start: begin low, no room for the ramp.
                points.append(EnvelopePoint(time: itemStart, volume: low))
                if span.start > itemStart { points.append(EnvelopePoint(time: span.start, volume: low)) }
            }
            points.append(EnvelopePoint(time: span.end, volume: low))
            if span.end + release <= itemEnd {
                points.append(EnvelopePoint(time: span.end + release, volume: 1))
            } else if itemEnd > span.end {
                let f = (itemEnd - span.end) / release
                points.append(EnvelopePoint(time: itemEnd, volume: low + (1 - low) * f))
            }
        }
        return points
    }

    /// Value of a piecewise linear function; flat before the first and after the last point,
    /// `fallback` when there are no points.
    static func value(of points: [EnvelopePoint], at time: Double, fallback: Double = 1) -> Double {
        guard let first = points.first, let last = points.last else { return fallback }
        if time <= first.time { return first.volume }
        if time >= last.time { return last.volume }
        for index in 1 ..< points.count where time <= points[index].time {
            let a = points[index - 1], b = points[index]
            let span = b.time - a.time
            return span <= 0 ? b.volume : a.volume + (b.volume - a.volume) * (time - a.time) / span
        }
        return last.volume
    }

    /// The final volume of an item: its volume times fades times the duck gain, as breakpoints
    /// to be played as straight ramps. Ends at the item's end.
    static func envelope(start: Double, duration: Double, volume: Double, fadeIn: Double, fadeOut: Double,
                         duck: [EnvelopePoint]) -> [EnvelopePoint] {
        let end = start + duration
        let volume = max(0, volume)
        let fadeIn = min(max(0, fadeIn), duration / 2)
        let fadeOut = min(max(0, fadeOut), duration / 2)
        var fade: [EnvelopePoint] = []
        if fadeIn > 0.01 {
            fade += [EnvelopePoint(time: start, volume: 0), EnvelopePoint(time: start + fadeIn, volume: 1)]
        } else {
            fade.append(EnvelopePoint(time: start, volume: 1))
        }
        if fadeOut > 0.01 {
            fade += [EnvelopePoint(time: end - fadeOut, volume: 1), EnvelopePoint(time: end, volume: 0)]
        } else {
            fade.append(EnvelopePoint(time: end, volume: 1))
        }
        var times = Set(fade.map(\.time))
        times.formUnion(duck.map(\.time).filter { $0 >= start && $0 <= end })
        return times.sorted().map { time in
            EnvelopePoint(time: time, volume: volume * value(of: fade, at: time) * value(of: duck, at: time))
        }
    }
}
