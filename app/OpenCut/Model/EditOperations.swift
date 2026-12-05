import Foundation

/// What is selected in the editor.
enum Selection: Hashable, Sendable {
    case clip(UUID)
    case overlay(UUID)
    case audio(UUID)
    /// The transition after the main clip with this id.
    case transition(UUID)
}

/// Editing operations. Each is a pure mutation of the project value; the editor wraps them in
/// undo steps.
extension Project {
    /// Every media file the project uses.
    var allMedia: [MediaRef] {
        clips.flatMap(\.mediaRefs) + overlays.compactMap { $0.clip?.media } + audio.map(\.media)
    }

    // MARK: Lookup

    func clipIndex(_ id: UUID) -> Int? { clips.firstIndex { $0.id == id } }
    func overlayIndex(_ id: UUID) -> Int? { overlays.firstIndex { $0.id == id } }
    func audioIndex(_ id: UUID) -> Int? { audio.firstIndex { $0.id == id } }

    /// Timeline start of the main clip with this id.
    func start(ofClip id: UUID) -> Double? {
        guard let index = clipIndex(id) else { return nil }
        return Timeline.starts(of: clips)[index]
    }

    /// Seconds since the selected main clip or overlay started, at `time`; nil when `time` is outside
    /// the item (1/60 s tolerance at both edges) or the selection is not a visual item.
    func localTime(of selection: Selection, at time: Double) -> Double? {
        let start: Double
        let duration: Double
        switch selection {
        case .clip(let id):
            guard let index = clipIndex(id), let begin = self.start(ofClip: id) else { return nil }
            start = begin
            duration = clips[index].duration
        case .overlay(let id):
            guard let index = overlayIndex(id) else { return nil }
            start = overlays[index].start
            duration = overlays[index].duration
        default: return nil
        }
        let local = time - start
        guard local >= -1.0 / 60, local <= duration + 1.0 / 60 else { return nil }
        return local
    }

    /// Start time on the timeline of whatever is selected (0 for transitions).
    func start(of selection: Selection) -> Double? {
        switch selection {
        case .clip(let id): start(ofClip: id)
        case .overlay(let id): overlayIndex(id).map { overlays[$0].start }
        case .audio(let id): audioIndex(id).map { audio[$0].start }
        case .transition: nil
        }
    }

    func exists(_ selection: Selection) -> Bool {
        switch selection {
        case .clip(let id), .transition(let id): clipIndex(id) != nil
        case .overlay(let id): overlayIndex(id) != nil
        case .audio(let id): audioIndex(id) != nil
        }
    }

    // MARK: Generic updates

    mutating func updateClip(_ id: UUID, _ body: (inout Clip) -> Void) {
        if let index = clipIndex(id) {
            body(&clips[index])
            return
        }
        if let index = overlayIndex(id), var clip = overlays[index].clip {
            body(&clip)
            overlays[index].clip = clip
        }
    }

    mutating func updateOverlay(_ id: UUID, _ body: (inout OverlayItem) -> Void) {
        if let index = overlayIndex(id) { body(&overlays[index]) }
    }

    mutating func updateText(_ id: UUID, _ body: (inout TextItem) -> Void) {
        if let index = overlayIndex(id), var text = overlays[index].text {
            body(&text)
            overlays[index].text = text
        }
    }

    mutating func updateAudio(_ id: UUID, _ body: (inout AudioItem) -> Void) {
        if let index = audioIndex(id) { body(&audio[index]) }
    }

    /// The clip with this id, on the main track or as an overlay.
    func clip(_ id: UUID) -> Clip? {
        if let index = clipIndex(id) { return clips[index] }
        if let index = overlayIndex(id) { return overlays[index].clip }
        return nil
    }

    // MARK: Main track

    mutating func appendClips(_ new: [Clip]) {
        clips.append(contentsOf: new)
    }

    /// Inserts clips after the clip shown at `time`, or at the end.
    mutating func insertClips(_ new: [Clip], at time: Double) {
        guard let index = Timeline.clipIndex(at: time, in: clips) else {
            clips.append(contentsOf: new)
            return
        }
        let start = Timeline.starts(of: clips)[index]
        let position = time - start < clips[index].duration / 2 ? index : index + 1
        clips.insert(contentsOf: new, at: position)
    }

    mutating func deleteClip(_ id: UUID) {
        guard let index = clipIndex(id) else { return }
        clips.remove(at: index)
        if index == clips.count, index > 0 { clips[index - 1].transitionOut = nil }
    }

    /// Deletes a main clip and closes the space: everything that starts after it (main clips follow
    /// by themselves; overlays, texts, audio and markers are shifted) moves earlier by the time the
    /// main track shrank. Items that start inside the deleted clip stay where they are.
    mutating func rippleDeleteClip(_ id: UUID) {
        guard let index = clipIndex(id) else { return }
        let before = Timeline.starts(of: clips)
        let cutStart = before[index]
        let cutEnd = index + 1 < clips.count ? before[index + 1] : cutStart + clips[index].duration
        deleteClip(id)
        let delta: Double
        if index < clips.count {
            delta = cutEnd - Timeline.starts(of: clips)[index]
        } else {
            delta = cutEnd - cutStart
        }
        guard delta > 1e-9 else { return }
        func moved(_ time: Double) -> Double { time >= cutEnd - 1e-9 ? max(0, time - delta) : time }
        for index in overlays.indices { overlays[index].start = moved(overlays[index].start) }
        for index in audio.indices { audio[index].start = moved(audio[index].start) }
        if let list = markers {
            let kept = list.filter { $0 < cutStart + 1e-9 || $0 >= cutEnd - 1e-9 }.map(moved)
            markers = kept.isEmpty ? nil : kept.sorted()
        }
        if let labels = markerLabels {
            let kept = labels.filter { $0.time < cutStart + 1e-9 || $0.time >= cutEnd - 1e-9 }
                .map { MarkerLabel(time: moved($0.time), text: $0.text) }
            markerLabels = kept.isEmpty ? nil : kept
        }
    }

    /// Adds a gap of `duration` seconds on the main track at `time` (before or after the clip
    /// there, whichever is closer, or at the end). Returns its id.
    @discardableResult
    mutating func insertGap(duration: Double, at time: Double) -> UUID {
        let gap = Clip.gap(duration: duration)
        insertClips([gap], at: time)
        return gap.id
    }

    @discardableResult
    mutating func duplicateClip(_ id: UUID) -> UUID? {
        guard let index = clipIndex(id) else { return nil }
        var copy = clips[index]
        copy.id = UUID()
        copy.keyframes = copy.keyframes.map { var k = $0; k.id = UUID(); return k }
        clips.insert(copy, at: index + 1)
        return copy.id
    }

    /// Moves a main clip one place earlier (-1) or later (+1).
    mutating func moveClip(_ id: UUID, by offset: Int) {
        guard let index = clipIndex(id) else { return }
        let target = index + offset
        guard clips.indices.contains(target) else { return }
        clips.swapAt(index, target)
        if let last = clips.indices.last { clips[last].transitionOut = nil }
    }

    /// Splits the main clip under `time`. Returns the id of the second part.
    @discardableResult
    mutating func splitClip(at time: Double) -> UUID? {
        guard let index = Timeline.clipIndex(at: time, in: clips) else { return nil }
        let local = time - Timeline.starts(of: clips)[index]
        guard let (left, right) = Self.split(clips[index], atLocal: local) else { return nil }
        clips[index] = left
        clips.insert(right, at: index + 1)
        return right.id
    }

    /// Two halves of a clip cut `local` seconds (timeline time) after its start.
    static func split(_ clip: Clip, atLocal local: Double) -> (Clip, Clip)? {
        guard !clip.isCompound else { return nil }
        guard local >= Timeline.minimumDuration, clip.duration - local >= Timeline.minimumDuration else { return nil }
        let sourceCut = clip.sourceOffset(atLocal: local)
        var left = clip
        var right = clip
        right.id = UUID()
        if clip.speedCurve != nil {
            // Each half keeps the average speed it had, so the cut stays where it was on the timeline.
            left.speedCurve = nil
            right.speedCurve = nil
            left.speed = sourceCut / local
            right.speed = (clip.sourceDuration - sourceCut) / (clip.duration - local)
        }
        left.sourceDuration = sourceCut
        right.sourceStart = clip.sourceStart + (clip.isPhoto ? 0 : sourceCut)
        right.sourceDuration = clip.sourceDuration - sourceCut
        left.transitionOut = nil
        left.animationOut = ItemAnimation()
        right.animationIn = ItemAnimation()
        left.fadeOut = 0
        right.fadeIn = 0
        left.keyframes = clip.keyframes.filter { $0.time <= local }
        right.keyframes = clip.keyframes.filter { $0.time >= local }.map {
            var k = $0
            k.id = UUID()
            k.time -= local
            return k
        }
        return (left, right)
    }

    /// Sets new source in/out points, kept inside the media and above the minimum length.
    mutating func trimClip(_ id: UUID, sourceStart: Double, sourceDuration: Double) {
        updateClip(id) { clip in
            clip = Self.trimmed(clip, sourceStart: sourceStart, sourceDuration: sourceDuration)
        }
    }

    static func trimmed(_ clip: Clip, sourceStart: Double, sourceDuration: Double) -> Clip {
        guard !clip.isCompound else { return clip }
        var clip = clip
        let minimum = Timeline.minimumDuration * clip.speed
        if clip.isPhoto {
            clip.sourceStart = 0
            clip.sourceDuration = max(minimum, sourceDuration)
        } else {
            let mediaEnd = clip.media.duration
            let start = Motion.clamp(sourceStart, 0, max(0, mediaEnd - minimum))
            clip.sourceStart = start
            clip.sourceDuration = Motion.clamp(sourceDuration, minimum, mediaEnd - start)
        }
        let duration = clip.duration
        clip.keyframes = clip.keyframes.filter { $0.time <= duration + 1e-9 }
        return clip
    }

    /// Changes the speed, keeping keyframes at the same place in the source.
    mutating func setSpeed(_ id: UUID, _ speed: Double) {
        let speed = Motion.clamp(speed, 0.1, 10)
        updateClip(id) { clip in
            guard !clip.isCompound else { return }
            let ratio = clip.speed / speed
            clip.speed = speed
            clip.keyframes = clip.keyframes.map { var k = $0; k.time *= ratio; return k }
        }
        updateAudio(id) { $0.speed = speed }
    }

    // MARK: Overlays

    @discardableResult
    mutating func addOverlay(_ content: OverlayContent, at start: Double) -> UUID {
        var item = OverlayItem(start: max(0, start), content: content)
        // A clip overlay is addressed by the same id as its clip.
        if case .clip(let clip) = content { item.id = clip.id }
        materializeLayers()
        item.layer = topFreeLayer(start: item.start, end: item.end, excluding: nil)
        overlays.append(item)
        return item.id
    }

    mutating func deleteOverlay(_ id: UUID) {
        overlays.removeAll { $0.id == id }
    }

    @discardableResult
    mutating func duplicateOverlay(_ id: UUID) -> UUID? {
        guard let index = overlayIndex(id) else { return nil }
        var copy = overlays[index]
        copy.id = UUID()
        copy.start = overlays[index].end
        switch copy.content {
        case .clip(var clip):
            clip.id = copy.id
            copy.content = .clip(clip)
        case .text:
            break
        }
        overlays.insert(copy, at: index + 1)
        return copy.id
    }

    @discardableResult
    mutating func splitOverlay(_ id: UUID, at time: Double) -> UUID? {
        guard let index = overlayIndex(id) else { return nil }
        let item = overlays[index]
        let local = time - item.start
        switch item.content {
        case .clip(let clip):
            guard let (left, right) = Self.split(clip, atLocal: local) else { return nil }
            var second = item
            second.id = right.id
            second.start = time
            second.content = .clip(right)
            overlays[index].content = .clip(left)
            overlays.insert(second, at: index + 1)
            return second.id
        case .text(let text):
            guard local >= Timeline.minimumDuration, text.duration - local >= Timeline.minimumDuration else { return nil }
            var left = text
            var right = text
            left.duration = local
            left.animationOut = ItemAnimation()
            right.duration = text.duration - local
            right.animationIn = ItemAnimation()
            left.keyframes = text.keyframes.filter { $0.time <= local }
            right.keyframes = text.keyframes.filter { $0.time >= local }.map { var k = $0; k.id = UUID(); k.time -= local; return k }
            overlays[index].content = .text(left)
            let second = OverlayItem(start: time, content: .text(right))
            overlays.insert(second, at: index + 1)
            return second.id
        }
    }

    // MARK: Audio

    @discardableResult
    mutating func addAudio(_ media: MediaRef, role: AudioRole, at start: Double) -> UUID {
        let item = AudioItem(media: media, role: role, start: max(0, start), sourceDuration: media.duration)
        audio.append(item)
        return item.id
    }

    mutating func deleteAudio(_ id: UUID) {
        audio.removeAll { $0.id == id }
    }

    @discardableResult
    mutating func duplicateAudio(_ id: UUID) -> UUID? {
        guard let index = audioIndex(id) else { return nil }
        var copy = audio[index]
        copy.id = UUID()
        copy.start = audio[index].end
        audio.insert(copy, at: index + 1)
        return copy.id
    }

    @discardableResult
    mutating func splitAudio(_ id: UUID, at time: Double) -> UUID? {
        guard let index = audioIndex(id) else { return nil }
        let item = audio[index]
        let local = time - item.start
        guard local >= Timeline.minimumDuration, item.duration - local >= Timeline.minimumDuration else { return nil }
        let sourceCut = local * item.speed
        var right = item
        right.id = UUID()
        right.start = time
        right.sourceStart += sourceCut
        right.sourceDuration -= sourceCut
        right.fadeIn = 0
        audio[index].sourceDuration = sourceCut
        audio[index].fadeOut = 0
        audio.insert(right, at: index + 1)
        return right.id
    }

    mutating func trimAudio(_ id: UUID, start: Double, sourceStart: Double, sourceDuration: Double) {
        updateAudio(id) { item in
            let minimum = Timeline.minimumDuration * item.speed
            let newSourceStart = Motion.clamp(sourceStart, 0, max(0, item.media.duration - minimum))
            item.sourceStart = newSourceStart
            item.sourceDuration = Motion.clamp(sourceDuration, minimum, item.media.duration - newSourceStart)
            item.start = max(0, start)
        }
    }

    /// Moves the end of each main-track clip to the nearest beat (the last clip stays as it is), so
    /// cuts land on the music. A clip whose new length would be under `minimum` seconds, or longer
    /// than its media allows, keeps its length. Returns how many cuts moved.
    @discardableResult
    mutating func snapCuts(to beats: [Double], minimum: Double = 0.4) -> Int {
        guard clips.count > 1, !beats.isEmpty else { return 0 }
        var moved = 0
        var begin = 0.0
        for index in 0 ..< clips.count - 1 {
            let clip = clips[index]
            let end = begin + clip.duration
            var next = end
            if let beat = beats.min(by: { abs($0 - end) < abs($1 - end) }) {
                let length = beat - begin
                let fits = clip.isPhoto || clip.sourceStart + length * clip.speed <= clip.media.duration + 1e-6
                if length >= minimum, fits { next = beat }
            }
            if abs(next - end) > 1e-6 {
                clips[index] = Self.trimmed(clip, sourceStart: clip.sourceStart, sourceDuration: (next - begin) * clip.speed)
                moved += 1
            }
            begin += clips[index].duration
        }
        return moved
    }

    /// Moves a clip's sound to its own audio track and mutes the clip.
    @discardableResult
    mutating func extractAudio(fromClip id: UUID) -> UUID? {
        guard let clip = clip(id), clip.media.hasAudio, !clip.isCompound else { return nil }
        let begin: Double
        if let main = start(ofClip: id) {
            begin = main
        } else if let index = overlayIndex(id) {
            begin = overlays[index].start
        } else {
            return nil
        }
        var item = AudioItem(media: clip.media, role: .extracted, start: begin, sourceStart: clip.sourceStart, sourceDuration: clip.sourceDuration)
        item.speed = clip.speed
        item.volume = clip.muted ? 1 : clip.volume
        item.fadeIn = clip.fadeIn
        item.fadeOut = clip.fadeOut
        audio.append(item)
        updateClip(id) { $0.muted = true }
        return item.id
    }

    // MARK: Splitting whatever is selected

    /// Splits the selected item at `time`; returns the new selection (the second part).
    mutating func split(_ selection: Selection, at time: Double) -> Selection? {
        switch selection {
        case .clip(let id):
            guard let index = clipIndex(id) else { return nil }
            let start = Timeline.starts(of: clips)[index]
            guard let (left, right) = Self.split(clips[index], atLocal: time - start) else { return nil }
            clips[index] = left
            clips.insert(right, at: index + 1)
            return .clip(right.id)
        case .overlay(let id):
            return splitOverlay(id, at: time).map { .overlay($0) }
        case .audio(let id):
            return splitAudio(id, at: time).map { .audio($0) }
        case .transition:
            return nil
        }
    }

    mutating func delete(_ selection: Selection) {
        switch selection {
        case .clip(let id): deleteClip(id)
        case .overlay(let id): deleteOverlay(id)
        case .audio(let id): deleteAudio(id)
        case .transition(let id): updateClip(id) { $0.transitionOut = nil }
        }
    }

    /// Like `delete`, but a main clip is removed with `rippleDeleteClip`.
    mutating func rippleDelete(_ selection: Selection) {
        if case .clip(let id) = selection {
            rippleDeleteClip(id)
        } else {
            delete(selection)
        }
    }

    /// Sets the easing of the keyframe at `local` seconds (within 1/30 s) of the selected item.
    mutating func setKeyframeEasing(_ id: UUID, at local: Double, to easing: KeyframeEasing) {
        func apply(_ keyframes: inout [Keyframe]) {
            if let index = keyframes.firstIndex(where: { abs($0.time - local) < 1.0 / 30 }) {
                keyframes[index].easing = easing == .easeInOut ? nil : easing
            }
        }
        updateClip(id) { apply(&$0.keyframes) }
        updateText(id) { apply(&$0.keyframes) }
    }

    mutating func duplicate(_ selection: Selection) -> Selection? {
        switch selection {
        case .clip(let id): duplicateClip(id).map { .clip($0) }
        case .overlay(let id): duplicateOverlay(id).map { .overlay($0) }
        case .audio(let id): duplicateAudio(id).map { .audio($0) }
        case .transition: nil
        }
    }

    // MARK: Several items at once

    /// Deletes every selected item.
    mutating func delete(_ selections: [Selection]) {
        for selection in selections { delete(selection) }
    }

    /// Duplicates every selected item; returns the new selections.
    mutating func duplicate(_ selections: [Selection]) -> [Selection] {
        selections.compactMap { duplicate($0) }
    }

    /// Sets the speed of every selected clip and audio item.
    mutating func setSpeed(_ speed: Double, for selections: [Selection]) {
        for selection in selections {
            switch selection {
            case .clip(let id), .overlay(let id), .audio(let id): setSpeed(id, speed)
            case .transition: break
            }
        }
    }

    /// Mutes (or unmutes) every selected clip and audio item.
    mutating func setMuted(_ muted: Bool, for selections: [Selection]) {
        for selection in selections {
            switch selection {
            case .clip(let id), .overlay(let id): updateClip(id) { $0.muted = muted }
            case .audio(let id): updateAudio(id) { $0.volume = muted ? 0 : 1 }
            case .transition: break
            }
        }
    }

    /// Copies the look (filter, adjustments, effects) of the first selected clip to the other clips.
    mutating func shareLook(of selections: [Selection]) {
        let ids = selections.compactMap { selection -> UUID? in
            switch selection {
            case .clip(let id), .overlay(let id): clip(id) != nil ? id : nil
            default: nil
            }
        }
        guard let first = ids.first, let source = clip(first) else { return }
        for id in ids.dropFirst() {
            updateClip(id) {
                $0.filter = source.filter
                $0.adjust = source.adjust
                $0.effects = source.effects
            }
        }
    }

    // MARK: Keyframes

    /// Adds a keyframe at `local` seconds or replaces the one already there.
    static func upsertKeyframe(_ keyframes: [Keyframe], at local: Double, transform: Transform, opacity: Double) -> [Keyframe] {
        var result = keyframes
        if let index = result.firstIndex(where: { abs($0.time - local) < 1.0 / 60 }) {
            // The keyframe keeps its easing when its values change.
            result[index].transform = transform
            result[index].opacity = opacity
        } else {
            result.append(Keyframe(time: local, transform: transform, opacity: opacity))
            result.sort { $0.time < $1.time }
        }
        return result
    }
}
