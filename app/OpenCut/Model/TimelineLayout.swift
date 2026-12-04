import Foundation

/// Pure geometry and rules for the timeline UI (row hit-testing, auto-scroll, zone heights, fades),
/// kept out of the views so unit tests can cover them.
enum TimelineLayout {
    // MARK: Rows

    /// The row under a vertical position `y` (measured from the top of the first row), from the
    /// cumulative row geometry: row heights differ (rows with video are taller), so a fixed pitch
    /// drifts. Returns -1 above the first row and `heights.count` below the last one (meaning "a new
    /// layer there"). Inside the gap between two rows the nearer row wins.
    static func rowIndex(atY y: Double, heights: [Double], spacing: Double) -> Int {
        guard !heights.isEmpty else { return 0 }
        if y < 0 { return -1 }
        var top = 0.0
        for (index, height) in heights.enumerated() {
            let bottom = top + height
            if y < bottom + spacing / 2 { return index }
            top = bottom + spacing
        }
        return heights.count
    }

    /// Vertical centre of row `index`.
    static func rowCentre(_ index: Int, heights: [Double], spacing: Double) -> Double {
        var top = 0.0
        for row in 0 ..< min(index, heights.count) { top += heights[row] + spacing }
        return top + (index < heights.count ? heights[index] / 2 : 0)
    }

    enum LayerLimit: Equatable, Sendable { case alreadyTop, alreadyBottom }

    struct LayerDrop: Equatable, Sendable {
        /// Rows to move (positive = towards the front/top), as `Project.moveOverlayLayer(_:by:)` takes it.
        var rows: Int
        /// Set when the drop cannot change anything (a lone item already in the outermost row).
        var limit: LayerLimit?
        /// Row to highlight while dragging: -1 = new layer above, `rowCount` = new layer below.
        var target: Int
    }

    /// Where dropping an item that sits in row `ownRow` on row `target` leads.
    static func layerDrop(ownRow: Int, target: Int, rowCount: Int, aloneInRow: Bool) -> LayerDrop {
        let clamped = min(max(target, -1), rowCount)
        let rows = ownRow - clamped
        var limit: LayerLimit?
        if aloneInRow, clamped < 0, ownRow == 0 { limit = .alreadyTop }
        if aloneInRow, clamped >= rowCount, ownRow == rowCount - 1 { limit = .alreadyBottom }
        return LayerDrop(rows: rows, limit: limit, target: clamped)
    }

    // MARK: Auto-scroll

    /// Width of the strip at each edge of the timeline where a dragged item scrolls it.
    static let autoScrollEdge = 56.0
    static let autoScrollMaxSpeed = 520.0 // points per second

    /// Signed scroll speed (points per second, positive = later) for a finger at `x` in a viewport
    /// `width` wide: 0 in the middle, growing towards the edges, and capped.
    static func autoScrollSpeed(fingerX x: Double, width: Double, edge: Double = autoScrollEdge, maxSpeed: Double = autoScrollMaxSpeed) -> Double {
        guard width > 2 * edge, edge > 0 else { return 0 }
        if x < edge { return -maxSpeed * min(1, (edge - x) / edge) }
        if x > width - edge { return maxSpeed * min(1, (x - (width - edge)) / edge) }
        return 0
    }

    /// The scroll offset after `speed` for `dt` seconds, held inside `0 ... limit`.
    static func scrolledOffset(_ offset: Double, speed: Double, dt: Double, limit: Double) -> Double {
        min(max(0, offset + speed * dt), max(0, limit))
    }

    // MARK: Reordering the main track

    /// The index a main clip moved to when its centre is at `centre` seconds.
    static func reorderTarget(index: Int, centre: Double, starts: [Double], durations: [Double]) -> Int {
        var target = index
        for other in starts.indices where other != index {
            let otherCentre = starts[other] + durations[other] / 2
            if other < index, centre < otherCentre { target = min(target, other) }
            if other > index, centre > otherCentre { target = max(target, other) }
        }
        return target
    }

    /// Where the insertion marker goes for a clip dropped at `target`: the start of the clip it
    /// would precede, or the end of the clip it would follow. Nil when it would not move.
    static func insertionTime(index: Int, target: Int, starts: [Double], durations: [Double]) -> Double? {
        guard target != index, starts.indices.contains(target), durations.indices.contains(target) else { return nil }
        return target < index ? starts[target] : starts[target] + durations[target]
    }

    // MARK: Zones

    /// Height of the layers zone above the pinned main track and the audio zone below it. Each zone
    /// takes what it needs; when both do not fit, the audio zone keeps at most 40 % (at least one
    /// row) and the layers zone gets the rest, so the main track is always on screen.
    static func zoneHeights(available: Double, overlayNeeded: Double, audioNeeded: Double, minimumRow: Double = 34) -> (overlay: Double, audio: Double) {
        let space = max(0, available)
        if overlayNeeded + audioNeeded <= space { return (overlayNeeded, audioNeeded) }
        let audio = min(audioNeeded, max(minimumRow, space * 0.4), space)
        let overlay = min(overlayNeeded, max(0, space - audio))
        return (overlay, audio)
    }

    static let heightRange: ClosedRange<Double> = 150 ... 400
    static let defaultHeight = 236.0

    static func clampedHeight(_ value: Double) -> Double { min(max(value, heightRange.lowerBound), heightRange.upperBound) }

    // MARK: Fades

    static let maximumFade = 5.0

    /// A fade length held to 0 ... 5 s and to what is left of the item once the other fade is taken.
    static func clampedFade(_ value: Double, other: Double, duration: Double) -> Double {
        let room = max(0, duration - max(0, other))
        return min(max(0, value), min(maximumFade, room))
    }

    /// Where the fade handle's centre sits, in points from its block edge: at the end of the drawn fade
    /// wedge, but never closer than `minimumOffset` (the trim handle's touch area ends 15 pt inside the
    /// edge and the fade handle's own touch area is 30 wide) and never past the middle of the block.
    static func fadeHandleOffset(fade: Double, pps: Double, blockWidth: Double) -> Double {
        let wedge = max(0, fade) * pps
        return min(max(wedge, fadeHandleMinimumOffset), max(fadeHandleMinimumOffset, blockWidth / 2))
    }

    /// Half the handle's 30 pt touch area plus the 15 pt the trim handle reaches into the block.
    static let fadeHandleMinimumOffset = 30.0
}
