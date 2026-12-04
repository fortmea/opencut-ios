import AVFoundation
import Foundation

/// Where a visual item's pixels come from.
enum PlanSource: Sendable, Hashable {
    /// A video track of the composition, with the `CGImagePropertyOrientation` of its pixels.
    case track(CMPersistentTrackID, orientation: UInt32)
    /// A still image file.
    case image(URL)
    /// Rendered text.
    case text
    /// A compound clip: the frame of its own plan (its clips, with their transitions, over the canvas background).
    case nested(RenderPlan)
}

/// One visual item placed in time, as the compositor sees it.
struct PlanVisual: Sendable, Hashable {
    let id: UUID
    let start: Double
    let end: Double
    let source: PlanSource
    let content: OverlayContent
    /// On the main track: the transition from the previous clip, with its effective length.
    let transitionIn: ClipTransition?

    func isActive(at time: Double) -> Bool {
        time >= start - 1e-6 && time < end - 1e-6
    }
}

/// Everything the compositor needs to draw any frame of the timeline. A value, so it can be
/// handed to AVFoundation's rendering threads.
struct RenderPlan: Sendable, Hashable {
    var main: [PlanVisual] = []
    /// Drawn in order, after the main track (media overlays first, then texts).
    var overlays: [PlanVisual] = []
    var background: CanvasBackground = .color(.black)
    /// Imported look files by `ImportedLUT.id`.
    var luts: [String: URL] = [:]
}

/// The instruction carried by the video composition: one covering the whole timeline.
final class RenderInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID: CMPersistentTrackID = kCMPersistentTrackID_Invalid
    let plan: RenderPlan

    init(timeRange: CMTimeRange, trackIDs: [CMPersistentTrackID], plan: RenderPlan) {
        self.timeRange = timeRange
        self.requiredSourceTrackIDs = trackIDs.map { NSNumber(value: $0) }
        self.plan = plan
        super.init()
    }
}
