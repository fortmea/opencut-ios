import XCTest

final class CompoundClipTests: UITestCase {
    override func setUp() async throws {
        try await super.setUp()
        launch("basic")
    }

    /// Picks the first two main clips in "Selecionar" mode and groups them.
    private func groupFirstTwo() {
        tapTool("Selecionar")
        XCTAssertTrue(tool("Concluir").waitForExistence(timeout: 3))
        el("clip-0").tap()
        bringIntoView("clip-1", at: 1)
        el("clip-1").tap()
        tapTool("Agrupar")
        wait("not grouped", until: { self.clipCount == 2 })
        wait("no compound", until: { self.text("clip-0", "group") == "2" })
    }

    func testGroupThenUngroupWithUndo() {
        groupFirstTwo()
        XCTAssertTrue(tool("Desagrupar").waitForExistence(timeout: 3), "the new group should be selected")
        tapTool("Desagrupar")
        wait("not ungrouped", until: { self.clipCount == 3 })
        XCTAssertEqual(text("clip-0", "group"), "0")
        el("undo").tap()
        wait("undo did not bring the group back", until: { self.clipCount == 2 && self.text("clip-0", "group") == "2" })
        el("undo").tap()
        wait("undo did not undo the grouping", until: { self.clipCount == 3 && self.text("clip-0", "group") == "0" })
    }

    func testEnterEditInsideAndExit() {
        groupFirstTwo()
        let before = number("clip-0", "dur")
        tapTool("Abrir grupo")
        XCTAssertTrue(tool("Sair do grupo").waitForExistence(timeout: 3), "the exit button is missing")
        // Inside: the two clips of the group, with a fresh undo history.
        XCTAssertEqual(clipCount, 2)
        XCTAssertFalse(el("undo").isEnabled)
        select("clip-1")
        tapTool("Excluir")
        wait("not deleted inside", until: { self.clipCount == 1 })
        tapTool("Sair do grupo")
        wait("still inside", until: { !self.tool("Sair do grupo").exists })
        wait("not back", until: { self.clipCount == 2 && self.text("clip-0", "group") == "1" })
        XCTAssertLessThan(number("clip-0", "dur"), before - 0.5, "the group should have become shorter")
        // The whole visit is one undo step.
        el("undo").tap()
        wait("undo", until: { self.text("clip-0", "group") == "2" })
        XCTAssertEqual(number("clip-0", "dur"), before, accuracy: 0.05)
    }
}
