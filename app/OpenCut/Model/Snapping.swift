import Foundation

/// Which side of the playhead a trim keeps.
enum TrimKeep: Sendable {
    /// Keep what comes after the playhead ("cut start").
    case after
    /// Keep what comes before the playhead ("cut end").
    case before
}

// MARK: - Snapping

extension Timeline {
    /// How far (in points on screen) an edge is pulled to a candidate.
    static let snapDistance = 8.0

    /// The snap threshold in seconds at this zoom: the same number of points at every zoom level.
    static func snapThreshold(pixelsPerSecond: Double) -> Double {
        snapDistance / max(1, pixelsPerSecond)
    }

    /// The candidate closest to `time` and within `threshold`, or nil. On a tie the earlier one wins.
    static func snap(_ time: Double, candidates: [Double], threshold: Double) -> Double? {
        var best: Double?
        var bestDistance = Double.infinity
        for candidate in candidates {
            let distance = abs(candidate - time)
            guard distance <= threshold else { continue }
            if distance < bestDistance - 1e-12 || (abs(distance - bestDistance) <= 1e-12 && candidate < (best ?? .infinity)) {
                best = candidate
                bestDistance = distance
            }
        }
        return best
    }

    /// Snaps an item that moves as a whole: either its start or its end may land on a candidate.
    /// Returns the new start and the candidate it landed on, or nil when neither edge is close.
    static func snapSpan(start: Double, duration: Double, candidates: [Double], threshold: Double) -> (start: Double, guide: Double)? {
        let head = snap(start, candidates: candidates, threshold: threshold)
        let tail = snap(start + duration, candidates: candidates, threshold: threshold)
        switch (head, tail) {
        case (nil, nil): return nil
        case (let head?, nil): return (head, head)
        case (nil, let tail?): return (tail - duration, tail)
        case (let head?, let tail?):
            return abs(head - start) <= abs(tail - (start + duration)) ? (head, head) : (tail - duration, tail)
        }
    }
}

extension Project {
    /// Times an edge can snap to: the playhead, 0, markers, every main/overlay/audio start and end
    /// (except the item `excluding`, which is being dragged) and the beats of audio items.
    func snapCandidates(excluding id: UUID? = nil, playhead: Double) -> [Double] {
        var result: [Double] = [0, playhead]
        result.append(contentsOf: sortedMarkers)
        let starts = Timeline.starts(of: clips)
        for (index, clip) in clips.enumerated() where clip.id != id {
            result.append(starts[index])
            result.append(starts[index] + clip.duration)
        }
        for item in overlays where item.id != id {
            result.append(item.start)
            result.append(item.end)
        }
        for item in audio where item.id != id {
            result.append(item.start)
            result.append(item.end)
            result.append(contentsOf: item.timelineBeats)
        }
        return result
    }

    // MARK: Trim to playhead

    /// Cuts the selected item at `time` and keeps one side. Returns false (and changes nothing) when
    /// `time` is outside the item or within 1/30 s of an edge. On the main track later clips close the
    /// gap by themselves (the track has no gaps); overlays and audio keep their place on the timeline.
    @discardableResult
    mutating func trim(_ selection: Selection, keep: TrimKeep, at time: Double) -> Bool {
        let edge = 1.0 / 30
        switch selection {
        case .clip(let id):
            guard let index = clipIndex(id) else { return false }
            let local = time - Timeline.starts(of: clips)[index]
            guard Self.canTrim(duration: clips[index].duration, atLocal: local, edge: edge) else { return false }
            clips[index] = Self.trimmed(clips[index], keep: keep, atLocal: local)
            return true
        case .overlay(let id):
            guard let index = overlayIndex(id) else { return false }
            let item = overlays[index]
            let local = time - item.start
            guard Self.canTrim(duration: item.duration, atLocal: local, edge: edge) else { return false }
            switch item.content {
            case .clip(let clip):
                overlays[index].content = .clip(Self.trimmed(clip, keep: keep, atLocal: local))
            case .text(var text):
                let state = Motion.keyframed(text, at: local)
                switch keep {
                case .after:
                    text.duration -= local
                    text.keyframes = Self.keyframes(text.keyframes, keepingAfter: local, state: state)
                case .before:
                    text.duration = local
                    text.keyframes = text.keyframes.filter { $0.time <= local + 1e-9 }
                }
                overlays[index].content = .text(text)
            }
            if keep == .after { overlays[index].start = time }
            return true
        case .audio(let id):
            guard let index = audioIndex(id) else { return false }
            let item = audio[index]
            let local = time - item.start
            guard Self.canTrim(duration: item.duration, atLocal: local, edge: edge) else { return false }
            switch keep {
            case .after:
                audio[index].start = time
                audio[index].sourceStart = item.sourceStart + local * item.speed
                audio[index].sourceDuration = item.sourceDuration - local * item.speed
            case .before:
                audio[index].sourceDuration = local * item.speed
            }
            return true
        case .transition:
            return false
        }
    }

    private static func canTrim(duration: Double, atLocal local: Double, edge: Double) -> Bool {
        local >= edge && duration - local >= edge
    }

    /// The clip with one side of the cut at `local` seconds (timeline time) removed. A speed curve is
    /// replaced by the average speed of what is kept, as `split` does.
    static func trimmed(_ clip: Clip, keep: TrimKeep, atLocal local: Double) -> Clip {
        let cut = clip.sourceOffset(atLocal: local)
        let state = Motion.keyframed(clip, at: local)
        var result = clip
        switch keep {
        case .after:
            if clip.speedCurve != nil {
                result.speedCurve = nil
                result.speed = (clip.sourceDuration - cut) / (clip.duration - local)
            }
            result.sourceStart = clip.sourceStart + (clip.isPhoto ? 0 : cut)
            result.sourceDuration = clip.sourceDuration - cut
            result.keyframes = keyframes(clip.keyframes, keepingAfter: local, state: state)
        case .before:
            if clip.speedCurve != nil {
                result.speedCurve = nil
                result.speed = cut / local
            }
            result.sourceDuration = cut
            result.keyframes = clip.keyframes.filter { $0.time <= local + 1e-9 }
        }
        return result
    }

    /// Keyframes after a head cut at `local`: later ones shifted to the new start; when the cut
    /// removed earlier ones, a keyframe at 0 holds the look the item had at the cut.
    static func keyframes(_ frames: [Keyframe], keepingAfter local: Double, state: MotionState) -> [Keyframe] {
        var result = frames.filter { $0.time > local + 1e-9 }.map { frame -> Keyframe in
            var frame = frame
            frame.time -= local
            return frame
        }
        if frames.contains(where: { $0.time <= local + 1e-9 }) {
            result.insert(Keyframe(time: 0, transform: state.transform, opacity: state.opacity), at: 0)
        }
        return result
    }
}
