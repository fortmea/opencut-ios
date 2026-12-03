import Foundation

/// Where things are in time. Pure functions over the project value.
enum Timeline {
    /// Shortest piece a cut or a trim may leave, in seconds.
    static let minimumDuration = 0.1

    /// Effective length of the transition after clip `index`: never longer than half of either
    /// neighbouring clip, and 0 when there is no next clip.
    static func transitionDuration(after index: Int, in clips: [Clip]) -> Double {
        guard index >= 0, index + 1 < clips.count, let transition = clips[index].transitionOut else { return 0 }
        let limit = min(clips[index].duration, clips[index + 1].duration) / 2
        return max(0, min(transition.duration, limit))
    }

    /// Start time of every clip on the main track. Clips joined by a transition overlap by the
    /// transition's length.
    static func starts(of clips: [Clip]) -> [Double] {
        var result: [Double] = []
        result.reserveCapacity(clips.count)
        var time = 0.0
        for index in clips.indices {
            result.append(time)
            time += clips[index].duration - transitionDuration(after: index, in: clips)
        }
        return result
    }

    static func mainDuration(of clips: [Clip]) -> Double {
        guard let last = clips.indices.last else { return 0 }
        return starts(of: clips)[last] + clips[last].duration
    }

    static func duration(of project: Project) -> Double {
        var end = mainDuration(of: project.clips)
        for item in project.overlays { end = max(end, item.end) }
        for item in project.audio { end = max(end, item.end) }
        return end
    }

    /// Index of the main clip shown at `time` (the later one inside a transition).
    static func clipIndex(at time: Double, in clips: [Clip]) -> Int? {
        let starts = starts(of: clips)
        var found: Int?
        for index in clips.indices where starts[index] <= time + 1e-9 && time < starts[index] + clips[index].duration - 1e-9 {
            found = index
        }
        if found == nil, let last = clips.indices.last, abs(time - (starts[last] + clips[last].duration)) < 1e-6 {
            found = last
        }
        return found
    }

    /// Assigns each item a lane so that items in the same lane never overlap.
    /// Items are taken in start order; each goes to the first lane that is free.
    static func lanes(for items: [(id: UUID, start: Double, end: Double)]) -> [UUID: Int] {
        var laneEnds: [Double] = []
        var result: [UUID: Int] = [:]
        for item in items.sorted(by: { ($0.start, $0.end) < ($1.start, $1.end) }) {
            if let lane = laneEnds.firstIndex(where: { $0 <= item.start + 1e-9 }) {
                laneEnds[lane] = item.end
                result[item.id] = lane
            } else {
                laneEnds.append(item.end)
                result[item.id] = laneEnds.count - 1
            }
        }
        return result
    }

    /// Lane of every overlay. Texts and stickers are laid out apart from media overlays.
    static func overlayLanes(_ overlays: [OverlayItem]) -> (media: [UUID: Int], text: [UUID: Int]) {
        let media = overlays.filter { $0.clip != nil }.map { (id: $0.id, start: $0.start, end: $0.end) }
        let text = overlays.filter { $0.text != nil }.map { (id: $0.id, start: $0.start, end: $0.end) }
        return (lanes(for: media), lanes(for: text))
    }

    static func audioLanes(_ audio: [AudioItem]) -> [UUID: Int] {
        lanes(for: audio.map { (id: $0.id, start: $0.start, end: $0.end) })
    }
}
