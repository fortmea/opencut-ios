import XCTest

/// Squad H: tool bar tiles that do not overlap (English too) and the iPhone landscape layout.
final class InterfacePolishUITests: UITestCase {
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
        try await super.tearDown()
    }

    /// Frames of the tool tiles that are on screen, left to right.
    private func toolFrames() -> [(id: String, frame: CGRect)] {
        let bar = el("toolbar").frame
        return app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tool-'")).allElementsBoundByIndex
            .map { (id: $0.identifier, frame: $0.frame) }
            // Only tiles wholly inside the scrolling bar: a tile scrolled half out of it reports its full frame,
            // which then reaches under the pinned Excluir/Camada buttons beside the bar.
            .filter { $0.frame.width > 0 && $0.frame.minX >= bar.minX - 1 && $0.frame.maxX <= bar.maxX + 1 }
            .sorted { $0.frame.minX < $1.frame.minX }
    }

    private func assertTilesDoNotOverlap(_ context: String, file: StaticString = #filePath, line: UInt = #line) {
        let tiles = toolFrames()
        XCTAssertGreaterThan(tiles.count, 3, "no tool tiles found", file: file, line: line)
        for pair in zip(tiles, tiles.dropFirst()) {
            XCTAssertLessThanOrEqual(pair.0.frame.maxX, pair.1.frame.minX + 1,
                                     "\(context): \(pair.0.id) overlaps \(pair.1.id)", file: file, line: line)
        }
    }

    func testEnglishToolTilesDoNotOverlapForEveryTool() {
        launch("basic", language: "en")
        // The main-clip tools are the longest set; look at the start of the bar and scroll through it.
        select("clip-0")
        for _ in 0 ..< 12 {
            assertTilesDoNotOverlap("clip tools")
            let bar = el("toolbar")
            let from = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: -250, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        el("deselect").tap()
        for _ in 0 ..< 12 {
            assertTilesDoNotOverlap("project tools")
            let bar = el("toolbar")
            let from = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: -250, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.1)
        }
    }

    func testPhoneLandscapeLayout() throws {
        try XCTSkipIf(isPad, "iPad uses the sidebar layout, covered by PanelsLayoutTests")
        launch("basic")
        XCUIDevice.shared.orientation = .landscapeLeft
        wait("the editor did not turn", until: { self.app.frame.width > self.app.frame.height })
        RunLoop.current.run(until: Date().addingTimeInterval(1))

        let screen = app.frame
        let preview = el("preview").frame
        let timeline = el("timeline").frame
        let toolbar = el("toolbar").frame
        let play = el("play").frame
        let close = el("close").frame
        let export = el("export").frame

        // Preview and transport on the left, timeline over tools on the right.
        XCTAssertLessThanOrEqual(preview.maxX, timeline.minX + 1, "preview must sit left of the timeline")
        XCTAssertLessThanOrEqual(preview.maxX, toolbar.minX + 1, "preview must sit left of the tool bar")
        XCTAssertLessThanOrEqual(timeline.maxY, toolbar.minY + 1, "timeline must sit above the tool bar")
        XCTAssertLessThanOrEqual(play.maxX, timeline.minX + 1, "the transport belongs to the preview column")
        XCTAssertGreaterThanOrEqual(play.minY, preview.maxY - 1, "the transport sits under the preview")
        XCTAssertLessThanOrEqual(close.maxY, min(preview.minY, timeline.minY) + 1, "top bar above both columns")
        XCTAssertLessThanOrEqual(export.maxY, timeline.minY + 1)

        // Nothing overlaps and everything stays on screen.
        let named: [(String, CGRect)] = [("preview", preview), ("timeline", timeline), ("toolbar", toolbar),
                                          ("play", play), ("close", close), ("export", export)]
        for (index, first) in named.enumerated() {
            XCTAssertTrue(screen.insetBy(dx: -1, dy: -1).contains(first.1), "\(first.0) leaves the screen: \(first.1)")
            for second in named[(index + 1)...] {
                let overlap = first.1.intersection(second.1)
                XCTAssertTrue(overlap.isNull || overlap.width < 1 || overlap.height < 1, "\(first.0) overlaps \(second.0)")
            }
        }
        assertTilesDoNotOverlap("landscape tools")
        XCTAssertGreaterThanOrEqual(preview.height, 120, "the preview must keep a usable height")
        XCTAssertGreaterThanOrEqual(timeline.height, 100, "the timeline must keep a usable height")

        // Still usable: a tool in the bar works.
        tapTool("Marcador")
        wait("the marker tool did nothing", until: { self.number("timeline", "markers") == 1 })
        XCUIDevice.shared.orientation = .portrait
    }
}
