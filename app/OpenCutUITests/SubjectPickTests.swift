import XCTest

/// "Seguir objeto": the button waits for a tap on the preview that names the subject.
final class SubjectPickTests: UITestCase {
    override func setUp() async throws {
        try await super.setUp()
        launch("basic")
        seek(to: 0.5)
        select("clip-0")
        openTool("Transformar")
        pullPanelUp()
        let follow = el("follow-subject")
        XCTAssertTrue(follow.waitForExistence(timeout: 5), "Seguir objeto missing")
        follow.tap()
    }

    func testTheButtonAsksForATapAndCancelLeavesNothingChanged() {
        XCTAssertTrue(exists("subject-hint", timeout: 5), "no hint to tap the object")
        XCTAssertFalse(exists("panel-title", timeout: 1), "the panel should step aside")
        el("subject-cancel").tap()
        wait("hint still showing", until: { !self.el("subject-hint").exists })
        XCTAssertFalse(exists("busy-cancel", timeout: 1))
    }

    func testTappingThePictureStartsAndFinishesTheTracking() {
        XCTAssertTrue(exists("subject-hint", timeout: 5))
        el("preview").coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        wait("hint still showing after the tap", until: { !self.el("subject-hint").exists })
        // The busy overlay (with Cancelar) shows while Vision runs; a short generated clip may finish first,
        // so only require that the editor ends up usable again.
        wait("the editor stayed busy", timeout: 60, until: { !self.el("busy-cancel").exists })
    }
}
