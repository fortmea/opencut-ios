import XCTest

/// Markers, resume shortcut and audio-only export.
final class FeatureTests: UITestCase {
    func testMarkersAddJumpAndRemove() {
        launch("basic")
        seek(to: 2)
        tapTool("Marcador")
        wait("no marker", until: { self.number("timeline", "markers") == 1 })
        seek(to: 6)
        tapTool("Marcador")
        wait("no second marker", until: { self.number("timeline", "markers") == 2 })
        tapTool("Marcador anterior")
        wait("did not jump back", until: { abs(self.time - 2) < 0.2 })
        tapTool("Próximo marcador")
        wait("did not jump forward", until: { abs(self.time - 6) < 0.2 })
        tapTool("Marcador")
        wait("marker not removed", until: { self.number("timeline", "markers") == 1 })
        el("undo").tap()
        wait("undo did not restore", until: { self.number("timeline", "markers") == 2 })
    }

    func testResumeShortcutOpensTheMostRecentProject() {
        launch("library")
        // The first "library" launch of a run builds the media: the shortcut appears with the first project,
        // while the "preparing" overlay still covers the screen. Wait for the last project.
        XCTAssertTrue(exists("project-card-Beta", timeout: 30))
        XCTAssertTrue(exists("resume-project", timeout: 5))
        el("resume-project").tap()
        XCTAssertTrue(exists("timeline", timeout: 10))
    }

    func testAudioOnlyExportRunsAndFinishes() {
        launch("basic")
        el("export").tap()
        XCTAssertTrue(exists("export-audio", timeout: 5))
        el("export-audio").tap()
        XCTAssertTrue(app.staticTexts["Áudio pronto"].waitForExistence(timeout: 60), "audio export did not finish")
    }
}
