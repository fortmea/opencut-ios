import XCTest

final class MultiSelectTests: UITestCase {
    override func setUp() async throws {
        try await super.setUp()
        launch("basic")
    }

    func testMultiSelectEnterPickDuplicateAndLeave() {
        tapTool("Selecionar")
        XCTAssertTrue(tool("Concluir").waitForExistence(timeout: 3))
        el("clip-0").tap()
        bringIntoView("clip-1", at: 1)
        el("clip-1").tap()
        tapTool("Duplicar")
        wait("not duplicated", until: { self.clipCount == 5 })
        tapTool("Concluir")
        XCTAssertTrue(tool("Selecionar").waitForExistence(timeout: 3))
    }

    func testMultiSelectMuteAndDelete() {
        tapTool("Selecionar")
        bringIntoView("clip-1", at: 1)
        el("clip-1").tap()
        tapTool("Silenciar")
        wait("not muted", until: { self.text("clip-1", "muted") == "1" })
        tapTool("Excluir")
        wait("not deleted", until: { self.clipCount == 2 })
    }

    func testActionsAreDisabledWithNothingPicked() {
        tapTool("Selecionar")
        XCTAssertFalse(tool("Excluir").isEnabled)
        XCTAssertFalse(tool("Duplicar").isEnabled)
    }
}
