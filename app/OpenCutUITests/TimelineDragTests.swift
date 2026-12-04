import XCTest

/// Timeline height and pinned main track, many layers, layer drag feedback, edge auto-scroll,
/// reorder marker and audio fade handles. A gesture blocks the test until it ends, so what is shown
/// during a drag is read afterwards from the timeline's `*seen` fields.
final class TimelineDragTests: UITestCase {
    /// Long press, drag by (dx, dy) and keep the finger down for `hold` seconds before lifting.
    private func dragBlock(_ id: String, dx: CGFloat, dy: CGFloat = 0, endHold: TimeInterval) {
        let frame = el(id).frame
        let from = screenPoint(el("timeline").frame.midX, frame.midY)
        from.press(forDuration: 0.6, thenDragTo: from.withOffset(CGVector(dx: dx, dy: dy)), withVelocity: .slow, thenHoldForDuration: endHold)
    }

    // MARK: Height and pinned main track

    func testGripResizesTheTimelineAndItIsClamped() {
        launch("basic")
        let before = number("timeline", "height")
        XCTAssertEqual(before, 236, accuracy: 1)
        let grip = el("timeline-grip")
        XCTAssertTrue(grip.waitForExistence(timeout: 3), "grip missing")
        XCTAssertGreaterThanOrEqual(grip.frame.width, 44)
        XCTAssertGreaterThanOrEqual(grip.frame.height, 44)
        var from = grip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -60)), withVelocity: .slow, thenHoldForDuration: 0.2)
        wait("the timeline did not grow", until: { self.number("timeline", "height") > before + 40 })
        from = el("timeline-grip").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 400)), withVelocity: .slow, thenHoldForDuration: 0.2)
        wait("the timeline did not shrink to its minimum", until: { abs(self.number("timeline", "height") - 150) < 1 })
        XCTAssertTrue(el("clip-0").isHittable, "the main track must stay reachable at the minimum height")
    }

    func testMainTrackStaysVisibleWithManyLayers() {
        launch("basic", arguments: ["-UITestLayers", "7"])
        XCTAssertGreaterThanOrEqual(overlayCount, 10)
        let timeline = el("timeline").frame
        let clip = el("clip-0").frame
        XCTAssertTrue(timeline.contains(clip), "the main track left the timeline: \(clip) vs \(timeline)")
        XCTAssertTrue(el("clip-0").isHittable)
        XCTAssertTrue(el("add-media").exists)
        XCTAssertTrue(el("audio-0").isHittable, "the audio row must stay reachable")
    }

    func testSelectionScrollsIntoViewWithManyLayers() {
        launch("basic", arguments: ["-UITestLayers", "7"])
        seek(to: 1.5)
        // The newest text is on the top row, scrolled out of the layers zone; selecting it from the picture brings it back.
        el("preview").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        wait("nothing selected", until: { self.fields("preview")["sel"] == "item" })
        var selected: String?
        for index in 0 ..< overlayCount where isSelected("overlay-\(index)") { selected = "overlay-\(index)" }
        let id = try! XCTUnwrap(selected)
        wait("the selected layer was not scrolled into view", until: { self.el(id).isHittable })
    }

    // MARK: Layer drag

    func testLayerDragShowsDropRowAndBadge() {
        launch("basic")
        select("overlay-0") // the clip overlay, alone on the lower row
        let before = number("overlay-0", "layer")
        dragBlock("overlay-0", dx: 0, dy: -80)
        wait("the layer did not rise", until: { self.number("overlay-0", "layer") > before })
        XCTAssertEqual(number("timeline", "dropseen"), -1, "the new-layer-above line was not shown")
        XCTAssertEqual(number("timeline", "badgeseen"), 1, "the time badge was not shown")
        XCTAssertFalse(el("drag-badge").exists, "the badge must go away when the drag ends")
    }

    func testLayerDragLimitShowsAToast() {
        launch("basic")
        select("overlay-0") // alone on the lowest row
        dragBlock("overlay-0", dx: 0, dy: 90)
        XCTAssertTrue(app.staticTexts["Já está na camada mais baixa."].waitForExistence(timeout: 3), "the limit toast is missing")
    }

    // MARK: Auto-scroll and reorder marker

    func testDraggingToTheEdgeScrollsTheTimeline() {
        launch("basic")
        select("overlay-2") // the sticker, starts at 4 s
        let startTime = time
        let edge = el("timeline").frame.width / 2 - 30
        dragBlock("overlay-2", dx: edge, endHold: 2.0)
        wait("the drag did not finish", until: { self.number("overlay-2", "start") > 4 })
        XCTAssertGreaterThan(number("timeline", "dragscroll"), 100, "the timeline did not scroll while the finger waited at the edge")
        XCTAssertGreaterThan(time, startTime + 0.5, "the playhead should follow the scroll")
        // The block went further than the finger alone (edge / 60 pt per second ~ 2.8 s).
        XCTAssertGreaterThan(number("overlay-2", "start"), 4 + Double(edge) / zoom + 0.8)
    }

    func testReorderShowsAnInsertionMarker() {
        launch("basic")
        select("clip-0")
        dragBlock("clip-0", dx: 200)
        wait("clips were not reordered \(fields("clip-0")) \(fields("clip-1")) \(fields("timeline"))", until: { self.isSelected("clip-1") || !self.isSelected("clip-0") })
        XCTAssertEqual(number("timeline", "markerseen"), 1, "the insertion marker was not shown")
        XCTAssertEqual(number("timeline", "badgeseen"), 1)
        XCTAssertFalse(el("reorder-marker").exists, "the marker must go away when the drag ends")
    }

    // MARK: Fade handles

    func testFadeHandlesSetTheAudioFades() {
        launch("basic")
        select("audio-0")
        XCTAssertFalse(el("fade-in-handle").exists && !isSelected("audio-0"))
        seek(to: 0.5)
        let start = number("audio-0", "start")
        let dur = number("audio-0", "dur")
        trim("fade-in-handle", by: 60)
        wait("the fade in did not grow", until: { self.number("audio-0", "fadeIn") >= 0.9 })
        XCTAssertEqual(number("audio-0", "start"), start, accuracy: 0.001, "a fade drag must not move or trim the item")
        XCTAssertEqual(number("audio-0", "dur"), dur, accuracy: 0.001)
        el("undo").tap()
        wait("one undo step must remove the fade", until: { self.number("audio-0", "fadeIn") < 0.05 })

        seek(to: dur - 0.5)
        trim("fade-out-handle", by: -60)
        wait("the fade out did not grow", until: { self.number("audio-0", "fadeOut") >= 0.9 })
        XCTAssertEqual(number("audio-0", "dur"), dur, accuracy: 0.001)
    }

    func testFadeIsClampedAndTrimHandlesStillWork() {
        launch("basic")
        select("audio-0")
        seek(to: 0.5)
        trim("fade-in-handle", by: 340)
        wait("the fade in was not set", until: { self.number("audio-0", "fadeIn") > 1 })
        XCTAssertLessThanOrEqual(number("audio-0", "fadeIn"), 5.0)
        // The trailing trim handle next to the fade-out handle is not shadowed.
        seek(to: 8)
        let dur = number("audio-0", "dur")
        trim("trim-trailing", by: -60)
        wait("the audio was not trimmed", until: { self.number("audio-0", "dur") < dur - 0.5 })
        XCTAssertEqual(number("audio-0", "fadeOut"), 0, accuracy: 0.01, "a trim must not touch the fade")
    }

    // MARK: Pinch

    func testPinchOnTheTimelineSelectsNothing() {
        launch("basic")
        XCTAssertFalse(el("deselect").exists)
        el("timeline").pinch(withScale: 1.6, velocity: 0.8)
        wait("the zoom did not change", until: { self.zoom > 70 })
        for id in ["clip-0", "clip-1", "clip-2"] { XCTAssertFalse(isSelected(id), "\(id) was selected by a pinch") }
        XCTAssertFalse(el("deselect").exists, "a pinch must not select anything")
        el("timeline").pinch(withScale: 0.5, velocity: -0.8)
        XCTAssertFalse(el("deselect").exists, "a pinch must not select anything")
    }

    // MARK: Leading trim of audio

    func testAudioLeadingTrimHandleTrimsTheStart() {
        launch("basic")
        select("audio-0")
        seek(to: 0)  // the handle of a block at 0 sits under the playhead; elsewhere it is off screen
        let start = number("audio-0", "start")
        let dur = number("audio-0", "dur")
        trim("trim-leading", by: 60)
        wait("the leading trim changed nothing \(fields("audio-0"))", until: { self.number("audio-0", "dur") < dur - 0.5 })
        XCTAssertGreaterThan(number("audio-0", "start"), start + 0.5)
    }
}
