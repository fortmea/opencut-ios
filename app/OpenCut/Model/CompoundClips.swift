import Foundation

/// Compound clips: several contiguous main-track clips shown and edited as one. The compound is an
/// ordinary `Clip` whose `compound` holds the inner clips; its `media` is a placeholder (like a gap's)
/// that carries the picture size and audio flag of the first inner clip.
extension Clip {
    /// The media files this clip needs: none for a gap, the inner clips' for a compound.
    var mediaRefs: [MediaRef] {
        if let compound { return compound.clips.flatMap(\.mediaRefs) }
        return media.fileName.isEmpty ? [] : [media]
    }

    /// Whether the clip has a look, animation or placement of its own (what ungrouping would drop).
    var hasOwnLook: Bool {
        filter != nil || !adjust.isNeutral || !effects.isEmpty || chromaKey != nil || mask != nil || removeBackground
            || !crop.isFull || rotationSteps % 4 != 0 || flipH || flipV || transform != .identity || opacity != 1
            || blend != .normal || animationIn.kind != .none || animationOut.kind != .none || !keyframes.isEmpty
    }

    /// A compound clip holding `clips` (at least one), with the placeholder media described above.
    static func compound(of clips: [Clip]) -> Clip {
        var clip = Clip(media: placeholderMedia(for: clips), sourceDuration: max(Timeline.minimumDuration, Timeline.mainDuration(of: clips)))
        clip.compound = CompoundContent(clips: clips)
        return clip
    }

    private static func placeholderMedia(for clips: [Clip]) -> MediaRef {
        var width = 0.0
        var height = 0.0
        if let first = clips.first(where: { !$0.isGapClip }) {
            let w = first.media.width * first.crop.width
            let h = first.media.height * first.crop.height
            let odd = ((first.rotationSteps % 4) + 4) % 4 % 2 == 1
            width = odd ? h : w
            height = odd ? w : h
        }
        let sound = clips.contains { $0.media.hasAudio }
        return MediaRef(fileName: "", kind: .photo, width: width, height: height, duration: 0, hasAudio: sound)
    }

    /// This compound with new inner clips: length, picture size and audio flag are recomputed and
    /// keyframes beyond the new end are dropped.
    func settingCompoundClips(_ inner: [Clip]) -> Clip {
        var clip = self
        clip.compound = CompoundContent(clips: inner)
        clip.media = Self.placeholderMedia(for: inner)
        clip.sourceDuration = max(Timeline.minimumDuration, Timeline.mainDuration(of: inner))
        let duration = clip.duration
        clip.keyframes = clip.keyframes.filter { $0.time <= duration + 1e-9 }
        return clip
    }
}

extension Project {
    /// Groups contiguous main-track clips (2 or more, none already a compound) into one compound clip
    /// at the first one's place. It lasts as long as they did and carries the transition after the
    /// last of them. Returns its id, or nil (nothing changed) when the clips cannot be grouped.
    @discardableResult
    mutating func group(_ ids: [UUID]) -> UUID? {
        let indices = ids.compactMap { clipIndex($0) }.sorted()
        guard ids.count >= 2, Set(ids).count == ids.count, indices.count == ids.count,
              let first = indices.first, let last = indices.last, last - first == indices.count - 1,
              !indices.contains(where: { clips[$0].isCompound })
        else { return nil }
        let outgoing = Timeline.transitionDuration(after: last, in: clips)
        var inner = Array(clips[first ... last])
        let transition = inner[inner.count - 1].transitionOut
        inner[inner.count - 1].transitionOut = nil
        var compound = Clip.compound(of: inner)
        if let transition, outgoing > 0 { compound.transitionOut = ClipTransition(kind: transition.kind, duration: outgoing) }
        clips.replaceSubrange(first ... last, with: [compound])
        return compound.id
    }

    /// Replaces a compound clip by its inner clips (ids kept). Its volume, mute, fades and transition are
    /// passed on to them; its own look, animation and keyframes are dropped. Returns the ids, or nil
    /// when the clip is not a compound.
    @discardableResult
    mutating func ungroup(_ id: UUID) -> [UUID]? {
        guard let index = clipIndex(id), let content = clips[index].compound, !content.clips.isEmpty else { return nil }
        let compound = clips[index]
        var inner = content.clips
        for position in inner.indices {
            inner[position].volume *= compound.volume
            if compound.muted { inner[position].muted = true }
        }
        inner[0].fadeIn = max(inner[0].fadeIn, compound.fadeIn)
        inner[inner.count - 1].fadeOut = max(inner[inner.count - 1].fadeOut, compound.fadeOut)
        inner[inner.count - 1].transitionOut = compound.transitionOut
        clips.replaceSubrange(index ... index, with: inner)
        return inner.map(\.id)
    }

    /// The project as shown while editing inside a compound: its clips are the main track, nothing else.
    func compoundView(of id: UUID) -> Project? {
        guard let index = clipIndex(id), let content = clips[index].compound else { return nil }
        var view = self
        view.clips = content.clips
        view.overlays = []
        view.audio = []
        view.markers = nil
        return view
    }

    /// This project (with the compound clip `id`) after the edits made to the `view` made by
    /// `compoundView(of:)`. Leaving the group empty removes the compound.
    func mergingCompoundEdit(_ view: Project, clipID id: UUID) -> Project {
        var result = self
        result.name = view.name
        result.canvas = view.canvas
        result.export = view.export
        result.luts = view.luts
        result.modified = max(result.modified, view.modified)
        var inner = view.clips
        if !inner.isEmpty { inner[inner.count - 1].transitionOut = nil }
        if inner.isEmpty {
            result.deleteClip(id)
        } else {
            result.updateClip(id) { $0 = $0.settingCompoundClips(inner) }
        }
        return result
    }
}
