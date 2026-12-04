import Foundation
import Testing
@testable import OpenCut

@Suite("TimelineLayout")
struct TimelineLayoutTests {
    // Rows of unequal height: 30, 38, 30 with 5 pt between (tops 0, 35, 78).
    let heights: [Double] = [30, 38, 30]

    @Test func rowHitUsesCumulativeGeometry() {
        #expect(TimelineLayout.rowIndex(atY: -1, heights: heights, spacing: 5) == -1)
        #expect(TimelineLayout.rowIndex(atY: 10, heights: heights, spacing: 5) == 0)
        #expect(TimelineLayout.rowIndex(atY: 50, heights: heights, spacing: 5) == 1)
        // A fixed pitch of 35 would call y=80 row 2 only by luck; y=72 is still row 1 (ends at 73).
        #expect(TimelineLayout.rowIndex(atY: 72, heights: heights, spacing: 5) == 1)
        #expect(TimelineLayout.rowIndex(atY: 90, heights: heights, spacing: 5) == 2)
        #expect(TimelineLayout.rowIndex(atY: 200, heights: heights, spacing: 5) == 3)
    }

    @Test func gapGoesToTheNearerRow() {
        #expect(TimelineLayout.rowIndex(atY: 31, heights: heights, spacing: 5) == 0)
        #expect(TimelineLayout.rowIndex(atY: 33, heights: heights, spacing: 5) == 1)
    }

    @Test func rowCentres() {
        #expect(TimelineLayout.rowCentre(0, heights: heights, spacing: 5) == 15)
        #expect(TimelineLayout.rowCentre(1, heights: heights, spacing: 5) == 54)
        #expect(TimelineLayout.rowCentre(2, heights: heights, spacing: 5) == 93)
    }

    @Test func dragDoesNotDriftOverManyRows() {
        // Dragging the bottom row's centre up by exactly the distance to row 0's centre lands on row 0.
        let distance = TimelineLayout.rowCentre(2, heights: heights, spacing: 5) - TimelineLayout.rowCentre(0, heights: heights, spacing: 5)
        let target = TimelineLayout.rowIndex(atY: TimelineLayout.rowCentre(2, heights: heights, spacing: 5) - distance, heights: heights, spacing: 5)
        #expect(target == 0)
    }

    @Test func layerDropDirectionAndLimits() {
        // Row 1 of 3 dropped on row 0: one row up.
        #expect(TimelineLayout.layerDrop(ownRow: 1, target: 0, rowCount: 3, aloneInRow: false).rows == 1)
        // Above the first row: a new layer above (two rows from row 1).
        let above = TimelineLayout.layerDrop(ownRow: 1, target: -1, rowCount: 3, aloneInRow: false)
        #expect(above.rows == 2 && above.target == -1 && above.limit == nil)
        // Below the last row.
        let below = TimelineLayout.layerDrop(ownRow: 1, target: 5, rowCount: 3, aloneInRow: false)
        #expect(below.rows == -2 && below.target == 3)
        // A lone item already at the top / bottom cannot go further.
        #expect(TimelineLayout.layerDrop(ownRow: 0, target: -1, rowCount: 3, aloneInRow: true).limit == .alreadyTop)
        #expect(TimelineLayout.layerDrop(ownRow: 2, target: 3, rowCount: 3, aloneInRow: true).limit == .alreadyBottom)
        #expect(TimelineLayout.layerDrop(ownRow: 0, target: -1, rowCount: 3, aloneInRow: false).limit == nil)
        #expect(TimelineLayout.layerDrop(ownRow: 1, target: 1, rowCount: 3, aloneInRow: true).rows == 0)
    }

    @Test func layerDropMatchesTheModel() {
        var project = Project(name: "T")
        let first = project.addOverlay(.text(TextItem(text: "a", duration: 2)), at: 0)
        let second = project.addOverlay(.text(TextItem(text: "b", duration: 2)), at: 0)
        let rows = project.overlayRows()
        #expect(rows.count == 2)
        let ownRow = rows.firstIndex { $0.contains { $0.id == first } }!
        let drop = TimelineLayout.layerDrop(ownRow: ownRow, target: -1, rowCount: rows.count, aloneInRow: true)
        project.moveOverlayLayer(first, by: drop.rows)
        let layers = project.overlayLayers()
        #expect(layers[first]! > layers[second]!)
    }

    // MARK: Auto-scroll

    @Test func autoScrollSpeed() {
        #expect(TimelineLayout.autoScrollSpeed(fingerX: 200, width: 400) == 0)
        #expect(TimelineLayout.autoScrollSpeed(fingerX: 0, width: 400) == -TimelineLayout.autoScrollMaxSpeed)
        #expect(TimelineLayout.autoScrollSpeed(fingerX: -30, width: 400) == -TimelineLayout.autoScrollMaxSpeed)
        #expect(TimelineLayout.autoScrollSpeed(fingerX: 400, width: 400) == TimelineLayout.autoScrollMaxSpeed)
        let half = TimelineLayout.autoScrollSpeed(fingerX: 400 - TimelineLayout.autoScrollEdge / 2, width: 400)
        #expect(abs(half - TimelineLayout.autoScrollMaxSpeed / 2) < 1e-9)
        // A viewport too narrow for two edges never scrolls.
        #expect(TimelineLayout.autoScrollSpeed(fingerX: 0, width: 100) == 0)
    }

    @Test func scrolledOffsetIsClamped() {
        #expect(TimelineLayout.scrolledOffset(10, speed: 100, dt: 0.5, limit: 1000) == 60)
        #expect(TimelineLayout.scrolledOffset(10, speed: -100, dt: 0.5, limit: 1000) == 0)
        #expect(TimelineLayout.scrolledOffset(990, speed: 100, dt: 0.5, limit: 1000) == 1000)
        #expect(TimelineLayout.scrolledOffset(0, speed: 100, dt: 1, limit: 0) == 0)
    }

    // MARK: Reorder

    @Test func reorderTargetAndInsertionMarker() {
        let starts = [0.0, 2, 5]
        let durations = [2.0, 3, 1]
        #expect(TimelineLayout.reorderTarget(index: 0, centre: 1, starts: starts, durations: durations) == 0)
        #expect(TimelineLayout.reorderTarget(index: 0, centre: 4, starts: starts, durations: durations) == 1)
        #expect(TimelineLayout.reorderTarget(index: 0, centre: 6, starts: starts, durations: durations) == 2)
        #expect(TimelineLayout.reorderTarget(index: 2, centre: 0.5, starts: starts, durations: durations) == 0)
        #expect(TimelineLayout.insertionTime(index: 0, target: 0, starts: starts, durations: durations) == nil)
        #expect(TimelineLayout.insertionTime(index: 0, target: 1, starts: starts, durations: durations) == 5)
        #expect(TimelineLayout.insertionTime(index: 2, target: 0, starts: starts, durations: durations) == 0)
    }

    // MARK: Zones and height

    @Test func zonesGiveEachWhatItNeedsWhenTheyFit() {
        let zones = TimelineLayout.zoneHeights(available: 200, overlayNeeded: 80, audioNeeded: 34)
        #expect(zones.overlay == 80 && zones.audio == 34)
    }

    @Test func zonesKeepTheMainTrackOnScreenWithManyLayers() {
        let zones = TimelineLayout.zoneHeights(available: 100, overlayNeeded: 400, audioNeeded: 200)
        #expect(zones.audio == 40)
        #expect(zones.overlay == 60)
        #expect(zones.overlay + zones.audio <= 100)
        let tiny = TimelineLayout.zoneHeights(available: 20, overlayNeeded: 400, audioNeeded: 200)
        #expect(tiny.overlay + tiny.audio <= 20)
        #expect(TimelineLayout.zoneHeights(available: -5, overlayNeeded: 10, audioNeeded: 10) == (0, 0))
    }

    @Test func heightIsClamped() {
        #expect(TimelineLayout.clampedHeight(10) == 150)
        #expect(TimelineLayout.clampedHeight(236) == 236)
        #expect(TimelineLayout.clampedHeight(900) == 400)
    }

    // MARK: Fades

    @Test func fadeClamp() {
        #expect(TimelineLayout.clampedFade(-1, other: 0, duration: 10) == 0)
        #expect(TimelineLayout.clampedFade(3, other: 0, duration: 10) == 3)
        #expect(TimelineLayout.clampedFade(9, other: 0, duration: 10) == 5)
        // Fades never overlap: 10 s item with a 4 s fade out leaves 6 s, 3 s item with 2 s out leaves 1 s.
        #expect(TimelineLayout.clampedFade(5, other: 4, duration: 10) == 5)
        #expect(TimelineLayout.clampedFade(5, other: 2, duration: 3) == 1)
        #expect(TimelineLayout.clampedFade(1, other: 5, duration: 3) == 0)
    }
}
