import CoreGraphics
import Foundation
import Testing
@testable import OpenCut

@Suite("Preview hit testing")
struct PreviewHitTests {
    @Test func unrotatedRectangleWithSlop() {
        let center = CGPoint(x: 100, y: 100)
        let size = CGSize(width: 80, height: 40)
        #expect(PreviewHit.contains(CGPoint(x: 139, y: 119), center: center, size: size, degrees: 0, slop: 0))
        #expect(!PreviewHit.contains(CGPoint(x: 141, y: 100), center: center, size: size, degrees: 0, slop: 0))
        #expect(PreviewHit.contains(CGPoint(x: 150, y: 100), center: center, size: size, degrees: 0, slop: 12))
    }

    @Test func rotatedRectangleFollowsItsCorners() {
        let center = CGPoint.zero
        let size = CGSize(width: 100, height: 20)
        // Turned 90 degrees the rectangle is tall: (0, 45) is inside, (45, 0) is not.
        #expect(PreviewHit.contains(CGPoint(x: 0, y: 45), center: center, size: size, degrees: 90, slop: 0))
        #expect(!PreviewHit.contains(CGPoint(x: 45, y: 0), center: center, size: size, degrees: 90, slop: 0))
        // Turned 45 degrees a point on the diagonal is inside, one at the old corner is not.
        #expect(PreviewHit.contains(CGPoint(x: 30, y: 30), center: center, size: size, degrees: 45, slop: 0))
        #expect(!PreviewHit.contains(CGPoint(x: 48, y: -8), center: center, size: size, degrees: 45, slop: 0))
    }

    @Test func tapOnTheSelectedItemKeepsIt() {
        #expect(PreviewHit.pick(among: ["top", "back"], current: "back", repeated: false) == "back")
        #expect(PreviewHit.pick(among: ["top", "back"], current: nil, repeated: false) == "top")
        #expect(PreviewHit.pick(among: ["top"], current: "other", repeated: false) == "top")
        #expect(PreviewHit.pick(among: [String](), current: "x", repeated: false) == nil)
    }

    @Test func repeatedTapsCycleThroughOverlappedItems() {
        let hits = ["a", "b", "c"]
        var current: String? = "a"
        var seen: [String] = []
        for _ in 0 ..< 4 {
            current = PreviewHit.pick(among: hits, current: current, repeated: true)
            seen.append(current ?? "-")
        }
        #expect(seen == ["b", "c", "a", "b"])
    }
}

@Suite("Panels follow the selection")
struct PanelFollowTests {
    @Test func itemPanelsFollowCompatibleSelections() {
        #expect(Panel.transform.follows(.mainClip))
        #expect(Panel.transform.follows(.text))
        #expect(Panel.transform.follows(.sticker))
        #expect(Panel.speed.follows(.audio))
        #expect(Panel.blend.follows(.overlayClip))
        #expect(Panel.text.follows(.text))
    }

    @Test func incompatibleSelectionsCloseThePanel() {
        #expect(!Panel.blend.follows(.mainClip))
        #expect(!Panel.text.follows(.sticker))
        #expect(!Panel.filters.follows(.text))
        #expect(!Panel.beats.follows(.mainClip))
        #expect(!Panel.transition.follows(.mainClip))
        #expect(!Panel.transform.follows(.none))
        #expect(!Panel.transform.follows(.audio))
    }

    @Test func panelsThatDoNotEditTheSelectionNeverFollow() {
        for panel in [Panel.export, .canvas, .background, .captions, .stickers, .voiceover, .speech] {
            for kind in [SelectionKind.none, .mainClip, .overlayClip, .text, .sticker, .audio, .transition] {
                #expect(!panel.follows(kind))
            }
        }
    }
}

@Suite("Editor layout")
struct EditorLayoutTests {
    @Test func layoutFollowsSizeClasses() {
        #expect(EditorLayout(regularWidth: true, regularHeight: true, compactHeight: false) == .sidebar)
        #expect(EditorLayout(regularWidth: false, regularHeight: true, compactHeight: false) == .stacked)
        #expect(EditorLayout(regularWidth: false, regularHeight: false, compactHeight: true) == .landscape)
        // A Pro Max in landscape is regular width but compact height.
        #expect(EditorLayout(regularWidth: true, regularHeight: false, compactHeight: true) == .landscape)
    }

    @Test func timelineHeightGrowsWithTheScreenWithinLimits() {
        #expect(EditorLayout.timelineHeight(totalHeight: 800) == 236)
        #expect(abs(EditorLayout.timelineHeight(totalHeight: 1200) - 336) < 0.001)
        #expect(EditorLayout.timelineHeight(totalHeight: 3000) == 420)
    }
}
