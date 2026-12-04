import Foundation

/// What copy puts on the clipboard: a main-track clip, an overlay (clip, text or sticker) or an audio item.
enum ClipboardContent: Sendable, Hashable {
    case clip(Clip)
    case overlay(OverlayItem)
    case audio(AudioItem)

    /// Media files (names inside a project's `Media` folder) the content needs.
    var mediaFiles: [String] {
        switch self {
        case .clip(let clip): clip.mediaRefs.map(\.fileName)
        case .overlay(let item): item.clip.map { [$0.media.fileName] } ?? []
        case .audio(let item): [item.media.fileName]
        }
    }
}

extension Project {
    func clipboardContent(of selection: Selection) -> ClipboardContent? {
        switch selection {
        case .clip(let id): clipIndex(id).map { .clip(clips[$0]) }
        case .overlay(let id): overlayIndex(id).map { .overlay(overlays[$0]) }
        case .audio(let id): audioIndex(id).map { .audio(audio[$0]) }
        case .transition: nil
        }
    }

    /// Pastes with fresh ids: clips go to the main track at `time`, overlays and audio start at `time`.
    @discardableResult
    mutating func paste(_ content: ClipboardContent, at time: Double) -> Selection {
        func fresh(_ clip: Clip) -> Clip {
            var copy = clip
            copy.id = UUID()
            copy.keyframes = copy.keyframes.map { var k = $0; k.id = UUID(); return k }
            copy.transitionOut = nil
            return copy
        }
        switch content {
        case .clip(let clip):
            let copy = fresh(clip)
            insertClips([copy], at: time)
            return .clip(copy.id)
        case .overlay(let item):
            switch item.content {
            case .clip(let clip):
                let copy = fresh(clip)
                return .overlay(addOverlay(.clip(copy), at: time))
            case .text(var text):
                text.keyframes = text.keyframes.map { var k = $0; k.id = UUID(); return k }
                return .overlay(addOverlay(.text(text), at: time))
            }
        case .audio(var item):
            item.id = UUID()
            item.start = max(0, time)
            audio.append(item)
            return .audio(item.id)
        }
    }
}
