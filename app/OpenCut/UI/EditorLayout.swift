import CoreGraphics

/// How the editor screen is arranged for the space it has. Pure, so it can be unit-tested.
enum EditorLayout: Equatable {
    /// Preview, transport, timeline and tools stacked; tool panels are sheets (iPhone portrait).
    case stacked
    /// As stacked, but tool panels sit in a sidebar next to the editor (iPad, full-screen sizes).
    case sidebar
    /// Preview on the left, timeline and tools on the right (iPhone landscape).
    case landscape

    init(regularWidth: Bool, regularHeight: Bool, compactHeight: Bool) {
        if regularWidth, regularHeight {
            self = .sidebar
        } else if compactHeight {
            self = .landscape
        } else {
            self = .stacked
        }
    }

    /// Height of the timeline in the stacked and sidebar layouts: 236 pt on an iPhone, growing with
    /// the screen (28 %) up to 420 pt on a big iPad so more layers fit.
    static func timelineHeight(totalHeight: CGFloat) -> CGFloat {
        min(max(236, totalHeight * 0.28), 420)
    }

    /// Width of the preview column in the landscape layout.
    static func landscapePreviewWidth(totalWidth: CGFloat) -> CGFloat {
        (totalWidth * 0.42).rounded()
    }

    /// Width of the tool panel sidebar.
    static let sidebarWidth: CGFloat = 360
}
