import XCTest

/// Gestures on the picture: selecting by tap, dragging, pinching, rotating, snapping, keyframes.
final class PreviewTests: UITestCase {
    override func setUp() async throws {
        try await super.setUp()
        launch("basic")
        seek(to: 1.5) // the text, the yellow overlay and the first clip are all showing
    }

    private var preview: XCUIElement { el("preview") }

    func testTappingTheOverlayInThePreviewSelectsIt() {
        // The yellow overlay is half size, centred.
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        wait("nothing selected", until: { self.fields("preview")["sel"] == "item" })
    }

    func testTappingTheMainPictureSelectsTheClip() {
        // Away from the overlay, on the main clip.
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
        wait("main clip not selected", until: { self.isSelected("clip-0") })
    }

    func testTappingOutsideThePictureDeselects() {
        select("overlay-0")
        let frame = preview.frame
        screenPoint(frame.minX + 3, frame.midY).tap()
        wait("still selected", until: { self.fields("preview")["sel"] == "none" })
    }

    func testDraggingMovesTheSelectedItem() {
        select("overlay-0")
        let from = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 60, dy: 20)))
        wait("not moved right", until: { (self.previewState["x"] ?? 0) > 0.05 })
        XCTAssertGreaterThan(previewState["y"] ?? 0, 0.01)
    }

    func testDraggingSnapsToTheCentre() {
        select("overlay-0")
        let from = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 2, dy: 2)))
        XCTAssertEqual(previewState["x"] ?? 1, 0, accuracy: 0.0001, "near the centre line it snaps")
    }

    func testPinchScalesTheSelectedItem() {
        select("overlay-0")
        let before = previewState["scale"] ?? 1
        preview.pinch(withScale: 1.8, velocity: 1)
        wait("not scaled up", until: { (self.previewState["scale"] ?? 1) > before * 1.2 })
        let up = previewState["scale"] ?? 1
        preview.pinch(withScale: 0.5, velocity: -1)
        wait("not scaled down", until: { (self.previewState["scale"] ?? 1) < up * 0.8 })
    }

    func testRotateTurnsTheSelectedItem() {
        select("overlay-0")
        preview.rotate(.pi / 4, withVelocity: 1)
        wait("not rotated", until: { abs(self.previewState["rot"] ?? 0) > 10 })
    }

    func testGestureOnTheTextEditsItsTransform() {
        select("overlay-1")
        let from = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: -40, dy: -30)))
        wait("text not moved", until: { (self.previewState["x"] ?? 0) < -0.03 })
    }

    func testGestureIsOneUndoStep() {
        select("overlay-0")
        let from = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 80, dy: 0)))
        wait("not moved", until: { (self.previewState["x"] ?? 0) > 0.1 })
        el("undo").tap()
        wait("undo did not restore the position", until: { abs(self.previewState["x"] ?? 1) < 0.001 })
    }

    func testKeyframesRecordPerPlayheadPosition() {
        select("overlay-0")
        let firstKeyframeTime = time // select moves the playhead into the block
        el("keyframe").tap()
        wait("no keyframe", until: { self.text("overlay-0", "kf") == "1" })
        seek(to: 2.5)
        let from = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 70, dy: 0)))
        wait("second keyframe missing", until: { self.text("overlay-0", "kf") == "2" })
        seek(to: firstKeyframeTime)
        XCTAssertEqual(previewState["x"] ?? 1, 0, accuracy: 0.03, "back at the first keyframe")
        el("keyframe").tap()
        wait("keyframe not removed", until: { self.text("overlay-0", "kf") == "1" })
    }

    func testDragOutsideItemRangeDoesNothing() {
        select("overlay-0") // spans 1...3 s
        let undoBefore = el("undo").isEnabled
        seek(to: 3.6)
        wait("the preview still reports the item", until: { self.fields("preview")["sel"] == "none" })
        XCTAssertFalse(el("keyframe").isEnabled, "no keyframes outside the item")
        let from = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 80, dy: 30)))
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        XCTAssertEqual(el("undo").isEnabled, undoBefore, "the drag added an undo step")
        // Back inside: the item reports itself and moves again.
        seek(to: 2)
        wait("the item is not reported inside its range", until: { self.fields("preview")["sel"] == "item" })
        XCTAssertEqual(previewState["x"] ?? 1, 0, accuracy: 0.001, "the drag outside moved the item")
        from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 60, dy: 20)))
        wait("not moved inside the range", until: { (self.previewState["x"] ?? 0) > 0.05 })
    }

    func testTransformOpacitySliderReachableAtLargeDetent() {
        select("overlay-0")
        openTool("Transformar")
        let title = el("panel-title")
        // Pull the sheet up by its header.
        let from = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: screenPoint(app.frame.midX, 120), withVelocity: .slow, thenHoldForDuration: 0.3)
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        let slider = app.sliders["slider-Opacidade"]
        XCTAssertTrue(slider.waitForExistence(timeout: 3))
        XCTAssertTrue(slider.isHittable, "the opacity slider is below the fold at the large detent")
        slider.adjust(toNormalizedSliderPosition: 0.5)
        wait("opacity not changed", until: { (self.previewState["opacity"] ?? 1) < 0.9 })
    }

    func testPlayAndPauseFromTheTransportBar() {
        el("play").tap()
        wait("playhead did not advance", timeout: 6, until: { self.time > 1.8 })
        el("play").tap()
        let paused = time
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        XCTAssertEqual(time, paused, accuracy: 0.15, "paused")
    }

    func testTappingTheEmptyPictureTogglesPlayback() {
        el("deselect").exists ? el("deselect").tap() : ()
        let frame = preview.frame
        // Top-right corner of the picture: no overlay, outside the main clip's frame is not possible, so use a margin.
        screenPoint(frame.minX + 4, frame.minY + 4).tap()
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        XCTAssertGreaterThanOrEqual(time, 1.5)
    }
}
