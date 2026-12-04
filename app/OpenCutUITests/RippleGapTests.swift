import XCTest

final class RippleGapTests: UITestCase {
    override func setUp() async throws {
        try await super.setUp()
        launch("basic")
    }

    func testRippleDeleteRemovesTheClipAndUndoBringsItBack() {
        select("clip-1")
        tapTool("Excluir e fechar espaço")
        wait("not deleted", until: { self.clipCount == 2 })
        el("undo").tap()
        wait("not restored", until: { self.clipCount == 3 })
    }

    func testInsertGapAddsAnEmptyClip() {
        tapTool("Inserir vazio")
        wait("no gap", until: { self.clipCount == 4 })
    }
}
