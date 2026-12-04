import XCTest

/// Squad E: selection model, panel chrome (scrub bar, follow selection), toolbar (pinned tools,
/// reasons), empty state and the iPad sidebar.
final class PanelsLayoutTests: UITestCase {
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    func testEmptyProjectOffersAnAddMediaButton() {
        launch("blank")
        XCTAssertTrue(exists("empty-add-media"), "the empty preview has no button")
        XCTAssertTrue(el("empty-add-media").isHittable)
    }

    func testTappingTheSelectedItemKeepsItSelected() {
        launch("basic")
        seek(to: 1.5)
        let centre = el("preview").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        centre.tap()
        wait("nothing selected", until: { self.fields("preview")["sel"] == "item" })
        centre.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        XCTAssertEqual(fields("preview")["sel"], "item", "a second tap on the selected item must keep it")
    }

    func testOpenPanelFollowsANewSelectionInThePreview() throws {
        launch("basic")
        seek(to: 1.5)
        // The overlay (centre) is selected first, then the main clip (left side) while the panel is open.
        el("preview").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        wait("overlay not selected", until: { self.fields("preview")["sel"] == "item" })
        openTool("Transformar")
        el("preview").coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
        wait("main clip not selected", until: { self.isSelected("clip-0") })
        XCTAssertTrue(el("panel-title").exists, "the transform panel should follow the new selection")
    }

    func testPanelHasAScrubBarThatMovesThePlayhead() {
        launch("basic")
        select("clip-0")
        openTool("Velocidade")
        let scrub = app.sliders["panel-scrub"]
        XCTAssertTrue(scrub.waitForExistence(timeout: 3), "no scrub bar in the panel")
        let before = time
        scrub.adjust(toNormalizedSliderPosition: 0.9)
        wait("playhead did not move", until: { abs(self.time - before) > 1 })
    }

    func testTransformSlidersShareRows() {
        launch("basic")
        select("overlay-0")
        openTool("Transformar")
        let x = app.sliders["slider-Posição X"]
        let y = app.sliders["slider-Posição Y"]
        XCTAssertTrue(x.waitForExistence(timeout: 3) && y.exists)
        XCTAssertEqual(x.frame.minY, y.frame.minY, accuracy: 2, "X and Y sit side by side")
    }

    func testSpeedPresetsAreAllReachable() {
        launch("basic")
        select("clip-0")
        openTool("Velocidade")
        for preset in ["0.25x", "0.5x", "0.75x", "1x", "1.5x", "2x", "3x", "5x", "10x"] {
            XCTAssertTrue(app.buttons[preset].exists, "\(preset) missing")
            XCTAssertGreaterThanOrEqual(app.buttons[preset].frame.minX, 0)
            XCTAssertLessThanOrEqual(app.buttons[preset].frame.maxX, app.frame.maxX)
        }
    }

    func testDeleteAndLayerStayPinned() {
        launch("basic")
        select("overlay-0")
        XCTAssertTrue(tool("Excluir").waitForExistence(timeout: 3))
        XCTAssertGreaterThanOrEqual(tool("Excluir").frame.minX, el("toolbar").frame.maxX - 2, "Excluir sits beside the scrolling bar")
        XCTAssertTrue(tool("Excluir").isHittable)
        XCTAssertTrue(tool("Camada").isHittable)
        // Scrolling the tools to the far end does not move them.
        let bar = el("toolbar")
        let from = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: -300, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(tool("Excluir").isHittable)
    }

    func testDisabledToolExplainsItself() {
        launch("basic")
        // Nothing was copied, so "Colar" is disabled; tapping it says why.
        XCTAssertFalse(tool("Colar").isEnabled)
        reveal("Colar").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["Nada copiado."].waitForExistence(timeout: 3), "no reason toast")
    }

    func testSidebarPanelNextToTheTimelineOnIPad() throws {
        try XCTSkipUnless(isPad, "iPad layout")
        launch("basic")
        select("overlay-0")
        openTool("Transformar")
        XCTAssertTrue(exists("panel-title"))
        XCTAssertGreaterThan(el("panel-title").frame.minX, el("timeline").frame.maxX, "the panel should be a sidebar on iPad")
        XCTAssertTrue(el("timeline").isHittable, "the timeline stays usable beside the panel")
        // A tap on another clip retargets the panel without closing it.
        select("clip-0")
        XCTAssertTrue(el("panel-title").exists)
    }
}
