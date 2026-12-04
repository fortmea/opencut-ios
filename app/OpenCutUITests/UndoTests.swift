import XCTest

final class UndoTests: UITestCase {
    override func setUp() async throws {
        try await super.setUp()
        launch("basic")
    }

    func testUndoAndRedoAreDisabledAtStart() {
        XCTAssertFalse(el("undo").isEnabled)
        XCTAssertFalse(el("redo").isEnabled)
    }

    func testEachEditIsOneStep() {
        select("clip-0")
        tapTool("Duplicar")
        wait("copy", until: { self.clipCount == 4 })
        tapTool("Excluir")
        wait("delete", until: { self.clipCount == 3 })
        el("undo").tap()
        wait("undo 1", until: { self.clipCount == 4 })
        el("undo").tap()
        wait("undo 2", until: { self.clipCount == 3 })
        XCTAssertFalse(el("undo").isEnabled)
        el("redo").tap()
        wait("redo", until: { self.clipCount == 4 })
    }

    func testANewEditClearsRedo() {
        select("clip-0")
        tapTool("Duplicar")
        wait("copy", until: { self.clipCount == 4 })
        el("undo").tap()
        wait("undo", until: { self.clipCount == 3 })
        XCTAssertTrue(el("redo").isEnabled)
        select("clip-0")
        tapTool("Excluir")
        wait("delete", until: { self.clipCount == 2 })
        XCTAssertFalse(el("redo").isEnabled)
    }

    func testSliderDragIsOneUndoStep() {
        select("clip-0")
        openTool("Ajustar")
        setSlider("Brilho", to: 0.9)
        closePanel()
        el("undo").tap()
        wait("brightness not undone", until: { self.text("clip-0", "adj") == "0" })
    }
}
