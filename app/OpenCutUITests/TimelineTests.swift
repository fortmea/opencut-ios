import XCTest

/// Gestures on the timeline: selecting, scrolling, zooming, trimming, moving, reordering, layers.
final class TimelineTests: UITestCase {
    override func setUp() async throws {
        try await super.setUp()
        launch("basic")
    }

    // MARK: Selecting

    func testTapSelectsEachKindOfBlock() {
        select("clip-0")
        XCTAssertFalse(isSelected("overlay-0"))
        select("overlay-0")
        XCTAssertFalse(isSelected("clip-0"), "selecting another block clears the first")
        select("overlay-1")
        select("audio-0")
        XCTAssertTrue(isSelected("audio-0"))
    }

    func testTappingTheSelectedBlockAgainDeselectsIt() {
        select("clip-0")
        tapAtPlayhead("clip-0")
        wait("still selected", until: { !self.isSelected("clip-0") })
    }

    func testTappingEmptyTimelineSpaceDeselects() {
        select("clip-0")
        // The ruler is empty background.
        let ruler = el("timeline").frame
        screenPoint(ruler.minX + 30, ruler.minY + 8).tap()
        wait("selection stayed", until: { !self.isSelected("clip-0") })
    }

    func testChevronDeselects() {
        select("clip-0")
        el("deselect").tap()
        wait("selection stayed", until: { !self.isSelected("clip-0") })
        XCTAssertFalse(el("deselect").exists)
    }

    // MARK: Scrolling and zooming

    func testScrollingTheTimelineMovesThePlayhead() {
        XCTAssertEqual(time, 0, accuracy: 0.05)
        scroll(bySeconds: 2)
        XCTAssertEqual(time, 2, accuracy: 0.6)
        let later = time
        scroll(bySeconds: -1)
        XCTAssertLessThan(time, later - 0.4)
    }

    func testTimeLabelFollowsThePlayhead() {
        seek(to: 2)
        let label = el("time-label").label
        XCTAssertTrue(label.contains("0:02") || label.contains("0:01"), "label \(label)")
    }

    func testPinchZoomsTheTimeline() {
        let before = zoom
        el("timeline").pinch(withScale: 2.0, velocity: 1.5)
        wait("zoom did not grow", until: { self.zoom > before * 1.3 })
        let zoomed = zoom
        el("timeline").pinch(withScale: 0.4, velocity: -1.5)
        wait("zoom did not shrink", until: { self.zoom < zoomed * 0.8 })
    }

    func testZoomIsClamped() {
        for _ in 0 ..< 4 { el("timeline").pinch(withScale: 3, velocity: 3) }
        XCTAssertLessThanOrEqual(zoom, 600.01)
        for _ in 0 ..< 6 { el("timeline").pinch(withScale: 0.2, velocity: -3) }
        XCTAssertGreaterThanOrEqual(zoom, 7.99)
    }

    // MARK: Trimming

    func testTrimAfterAbortedTrimStillWorks() {
        // XCUITest cannot cancel a drag halfway (a press-drag blocks until it lifts), so the closest
        // honest scenario is: trim, lose the handles by changing the selection, trim again.
        select("clip-0")
        trim("trim-trailing", by: -30)
        wait("first trim", until: { self.number("clip-0", "dur") < 2.8 })
        let afterFirst = number("clip-0", "dur")
        el("deselect").tap()
        wait("deselected", until: { !self.isSelected("clip-0") })
        select("clip-0")
        trim("trim-trailing", by: -30)
        wait("second trim after the selection changed", until: { self.number("clip-0", "dur") < afterFirst - 0.2 })
        let afterSecond = number("clip-0", "dur")
        el("undo").tap()
        wait("undo did not revert exactly the second trim", until: { abs(self.number("clip-0", "dur") - afterFirst) < 0.05 })
        XCTAssertLessThan(afterSecond, afterFirst)
    }

    func testHitTargetsAre44pt() {
        select("clip-0")
        for id in ["undo", "redo", "keyframe", "trim-leading", "trim-trailing", "transition-0", "close", "deselect"] {
            let element = el(id)
            XCTAssertTrue(element.waitForExistence(timeout: 3), "\(id) missing")
            XCTAssertGreaterThanOrEqual(element.frame.width, 43.5, "\(id) is \(element.frame.width) pt wide")
            XCTAssertGreaterThanOrEqual(element.frame.height, 43.5, "\(id) is \(element.frame.height) pt tall")
        }
        // Accessibility labels on the icon-only controls.
        for (id, label) in [("undo", "Desfazer"), ("redo", "Refazer"), ("keyframe", "Quadro-chave"), ("close", "Fechar"),
                            ("deselect", "Desmarcar"), ("trim-leading", "Ajustar início"), ("trim-trailing", "Ajustar fim"),
                            ("transition-0", "Transição")] {
            XCTAssertEqual(el(id).label, label, "label of \(id)")
        }
        // The slider reset button appears once a value differs from its neutral value.
        select("overlay-0")
        openTool("Transformar")
        setSlider("Opacidade", to: 0.4)
        let reset = el("slider-reset")
        XCTAssertTrue(reset.waitForExistence(timeout: 3), "reset button missing")
        // The panel sheet is drawn at about 96% of its layout size, so a 44 pt button reports ~42.2 pt.
        XCTAssertGreaterThanOrEqual(reset.frame.width, 42, "reset frame \(reset.frame)")
        XCTAssertGreaterThanOrEqual(reset.frame.height, 42, "reset frame \(reset.frame)")
        XCTAssertEqual(reset.label, "Redefinir")
    }

    func testTrimmingTheTrailingEdgeShortensAClip() {
        select("clip-0")
        let before = number("clip-0", "dur")
        trim("trim-trailing", by: -60)
        wait("clip not shortened", until: { self.number("clip-0", "dur") < before - 0.5 })
        XCTAssertEqual(clipCount, 3)
    }

    func testTrimmingCannotExtendPastTheMedia() {
        select("clip-0")
        trim("trim-trailing", by: 120)
        // The source is 3 s long and already fully used.
        XCTAssertEqual(number("clip-0", "dur"), 3, accuracy: 0.05)
    }

    func testTrimmingTheLeadingEdgeMovesTheInPoint() {
        select("clip-0", at: 0.5)
        trim("trim-leading", by: 60)
        wait("in-point did not move", until: { self.number("clip-0", "src") > 0.5 })
        XCTAssertLessThan(number("clip-0", "dur"), 2.6)
    }

    func testTrimIsOneUndoStep() {
        select("clip-0")
        trim("trim-trailing", by: -60)
        wait("trimmed", until: { self.number("clip-0", "dur") < 2.5 })
        el("undo").tap()
        wait("undo did not restore the whole trim", until: { abs(self.number("clip-0", "dur") - 3) < 0.05 })
    }

    func testTrimmingAnOverlayAndATextAndAnAudioItem() {
        select("overlay-1") // the text
        let text = number("overlay-1", "dur")
        trim("trim-trailing", by: -40)
        wait("text not trimmed", until: { self.number("overlay-1", "dur") < text - 0.3 })

        select("audio-0", at: 8) // so the end of the block is on screen
        let audio = number("audio-0", "dur")
        trim("trim-trailing", by: -60)
        wait("audio not trimmed", until: { self.number("audio-0", "dur") < audio - 0.5 })

        select("overlay-0")
        let overlay = number("overlay-0", "dur")
        trim("trim-trailing", by: -30)
        wait("overlay not trimmed", until: { self.number("overlay-0", "dur") < overlay - 0.2 })
    }

    // MARK: Moving

    func testLongPressDragReordersMainClips() {
        select("clip-0")
        let firstDuration = number("clip-0", "dur")
        // Drag the first clip past the second one.
        dragBlock("clip-0", dx: 200)
        wait("clips were not reordered", until: { self.number("clip-0", "start") == 0 && !self.isSelected("clip-0") || self.isSelected("clip-1") })
        XCTAssertEqual(clipCount, 3)
        XCTAssertEqual(number("clip-1", "dur"), firstDuration, accuracy: 0.05)
    }

    func testDraggingAnOverlayMovesItInTime() {
        let before = number("overlay-2", "start") // the sticker
        select("overlay-2")
        dragBlock("overlay-2", dx: 60)
        wait("sticker did not move later", until: { self.number("overlay-2", "start") > before + 0.5 })
    }

    func testDraggingAnOverlayCannotGoBeforeZero() {
        select("overlay-1")
        dragBlock("overlay-1", dx: -400)
        wait("not at the start", until: { self.number("overlay-1", "start") < 0.01 })
    }

    func testDraggingAnAudioItemMovesItInTime() {
        select("audio-0")
        dragBlock("audio-0", dx: 80)
        wait("audio did not move", until: { self.number("audio-0", "start") > 0.8 })
    }

    // MARK: Layers

    func testOverlappingItemsLiveOnDifferentLayers() {
        let clipLayer = number("overlay-0", "layer")
        let textLayer = number("overlay-1", "layer")
        XCTAssertNotEqual(clipLayer, textLayer, "the text overlaps the clip overlay in time")
        XCTAssertGreaterThan(textLayer, clipLayer, "later items go on top")
    }

    func testDraggingUpMovesAnOverlayToAHigherLayer() {
        select("overlay-0") // the clip overlay, on the lower layer
        let before = number("overlay-0", "layer")
        dragBlock("overlay-0", dx: 0, dy: -80)
        wait("layer did not rise", until: { self.number("overlay-0", "layer") > before })
    }

    func testDraggingDownMovesAnOverlayToALowerLayer() {
        select("overlay-1") // text on the upper layer
        let before = number("overlay-1", "layer")
        dragBlock("overlay-1", dx: 0, dy: 70)
        wait("layer did not drop", until: { self.number("overlay-1", "layer") < before })
    }

    func testLayerButtonsChangeTheStackingOrder() {
        select("overlay-0")
        let before = number("overlay-0", "layer")
        tapLayer("Camada acima")
        wait("not raised", until: { self.number("overlay-0", "layer") > before })
        let raised = number("overlay-0", "layer")
        tapLayer("Camada abaixo")
        wait("not lowered", until: { self.number("overlay-0", "layer") < raised })
    }

    // MARK: Transitions and adding

    func testTransitionMarkerOpensItsPanel() {
        bringIntoView("clip-1", at: 0.01)
        el("transition-0").tap()
        XCTAssertTrue(exists("panel-title"))
        closePanel()
    }

    func testAddButtonIsAtTheEndOfTheMainTrack() {
        seek(to: 9)
        XCTAssertTrue(el("add-media").exists)
    }

    // MARK: Snapping

    /// The sticker (`overlay-2`) starts at 4 s; the main clips meet at 3 s. At 60 pt/s the drag moves the
    /// block about 8 pt less than the finger (long-press slop), so -63 pt leaves its start near 3.07 s
    /// (4 pt after the boundary): inside the 8 pt snap distance, and clearly not 3.0 without snapping.
    func testOverlayMoveSnapsToClipBoundary() {
        select("overlay-2")
        dragBlock("overlay-2", dx: -63)
        wait("overlay did not move", until: { self.number("overlay-2", "start") < 3.5 })
        XCTAssertEqual(number("overlay-2", "start"), 3.0, accuracy: 0.0005, "start must land exactly on the clip boundary")
        el("undo").tap()
        wait("undo did not revert the move in one step", until: { abs(self.number("overlay-2", "start") - 4) < 0.0005 })
    }

    func testAudioMoveSnapsToPlayhead() {
        select("audio-0")
        seek(to: 2.0)
        let playhead = time
        dragBlock("audio-0", dx: 123)
        wait("audio did not move", until: { self.number("audio-0", "start") > 1 })
        XCTAssertEqual(number("audio-0", "start"), playhead, accuracy: 0.0005)
        el("undo").tap()
        wait("undo did not revert the move in one step", until: { self.number("audio-0", "start") < 0.0005 })
    }

    /// A marker at 2.5 s; the clip overlay (1 s to 3 s) is trimmed at its end by 27 pt (0.45 s) to 2.55 s.
    func testOverlayTrimSnapsToMarker() {
        seek(to: 2.5)
        tapTool("Marcador")
        wait("marker not added", until: { Int(self.number("timeline", "markers")) == 1 })
        select("overlay-0")
        trim("trim-trailing", by: -27)
        wait("overlay was not trimmed", until: { self.number("overlay-0", "dur") < 1.9 })
        XCTAssertEqual(number("overlay-0", "start") + number("overlay-0", "dur"), 2.5, accuracy: 0.0015)
        el("undo").tap()
        wait("undo did not revert the trim in one step", until: { abs(self.number("overlay-0", "dur") - 2) < 0.0005 })
    }

    func testSnapOffDoesNotSnap() {
        app.terminate()
        launch("basic", arguments: ["-snapEnabled", "NO"])
        select("overlay-2")
        dragBlock("overlay-2", dx: -63)
        wait("overlay did not move", until: { self.number("overlay-2", "start") < 3.5 })
        let start = number("overlay-2", "start")
        XCTAssertGreaterThan(abs(start - 3.0), 0.02, "with snapping off the start stays where the finger left it (\(start))")
        XCTAssertEqual(start, 3.07, accuracy: 0.1)
    }

    func testSnapToolTogglesTheSetting() {
        select("overlay-2")
        let tool = reveal("Ímã")
        XCTAssertTrue(tool.exists, "the snap tool is missing from the overlay toolbar")
        tool.tap()
        dragBlock("overlay-2", dx: -63)
        wait("overlay did not move", until: { self.number("overlay-2", "start") < 3.5 })
        XCTAssertGreaterThan(abs(number("overlay-2", "start") - 3.0), 0.02, "snapping was switched off by the tool")
        reveal("Ímã").tap() // switch it back on: the setting lives in UserDefaults and must not leak
    }
}
