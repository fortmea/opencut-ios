import XCTest

final class ClipboardTests: UITestCase {
    func testCopyPasteAClipInTheSameProject() {
        launch("basic")
        select("clip-0")
        tapTool("Copiar")
        seek(to: 4)
        deselectAll()
        tapTool("Colar")
        wait("not pasted", until: { self.clipCount == 4 })
    }

    func testPasteIsDisabledUntilSomethingIsCopied() {
        launch("basic")
        XCTAssertFalse(tool("Colar").isEnabled)
    }

    func testCopyAnOverlayThenPasteMakesAnotherLayer() {
        launch("basic")
        select("overlay-0")
        tapTool("Copiar")
        deselectAll()
        tapTool("Colar")
        wait("overlay not pasted", until: { self.overlayCount == 4 })
    }

    /// Cut (copy, then delete), close the editor, reopen the project and paste: the media must have survived.
    func testCutCloseReopenPasteKeepsMedia() {
        launch("basic")
        select("clip-0")
        tapTool("Copiar")
        tapTool("Excluir")
        wait("not cut", until: { self.clipCount == 2 })
        el("close").tap()
        XCTAssertTrue(exists("resume-project", timeout: 10), "back at the library")
        el("resume-project").tap()
        XCTAssertTrue(el("timeline").waitForExistence(timeout: 30), "the editor did not reopen")
        wait("project not reloaded", until: { self.clipCount == 2 })
        seek(to: 0)
        tapTool("Colar")
        wait("not pasted (media lost?)", until: { self.clipCount == 3 })
        XCTAssertTrue(el("clip-0").exists)
    }
}
