import Foundation

/// What kind of thing is selected; decides which tool panels still make sense when the selection
/// changes while a panel is open (the panel then follows the new item instead of closing).
enum SelectionKind: Equatable, Sendable {
    case none, mainClip, overlayClip, text, sticker, audio, transition
}

extension Panel {
    /// Whether the panel edits the selected item and can follow a selection of this kind.
    /// Panels that do not depend on the selection (export, canvas...) return false: they close
    /// (or stay, see `EditorModel.selection`) as before.
    func follows(_ kind: SelectionKind) -> Bool {
        switch (self, kind) {
        case (.speed, .mainClip), (.speed, .overlayClip), (.speed, .audio): true
        case (.volume, .mainClip), (.volume, .overlayClip), (.volume, .audio): true
        case (.filters, .mainClip), (.filters, .overlayClip): true
        case (.adjust, .mainClip), (.adjust, .overlayClip): true
        case (.effects, .mainClip), (.effects, .overlayClip): true
        case (.crop, .mainClip), (.crop, .overlayClip): true
        case (.mask, .mainClip), (.mask, .overlayClip): true
        case (.chromaKey, .mainClip), (.chromaKey, .overlayClip): true
        case (.cutout, .mainClip), (.cutout, .overlayClip): true
        case (.faceBlur, .mainClip), (.faceBlur, .overlayClip): true
        case (.blend, .overlayClip): true
        case (.animation, .mainClip), (.animation, .overlayClip), (.animation, .text), (.animation, .sticker): true
        case (.transform, .mainClip), (.transform, .overlayClip), (.transform, .text), (.transform, .sticker): true
        case (.text, .text): true
        case (.voiceEffects, .audio), (.beats, .audio): true
        case (.voiceSeparation, .mainClip), (.voiceSeparation, .overlayClip), (.voiceSeparation, .audio): true
        case (.transition, .transition): true
        // The assistant acts on whatever is selected when a command is confirmed, so it stays open.
        case (.assistant, _): true
        default: false
        }
    }
}

extension EditorModel {
    var selectionKind: SelectionKind {
        switch selection {
        case nil: .none
        case .clip: .mainClip
        case .overlay: selectedText.map { $0.isSticker ? .sticker : .text } ?? .overlayClip
        case .audio: .audio
        case .transition: .transition
        }
    }
}
