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
}
