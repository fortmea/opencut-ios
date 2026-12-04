import XCTest

/// Texts, stickers, captions and audio items.
final class TextAudioTests: UITestCase {
    override func setUp() async throws {
        try await super.setUp()
        launch("basic")
    }

    func testAddTextCreatesAnOverlayOnTop() {
        let before = overlayCount
        seek(to: 4)
        tapTool("Texto")
        wait("no text added", until: { self.overlayCount == before + 1 })
        XCTAssertTrue(exists("panel-title"), "the text panel opens")
    }

    func testEditingTheTextUpdatesTheItem() {
        select("overlay-1")
        openTool("Editar")
        let field = el("text-field")
        XCTAssertTrue(field.waitForExistence(timeout: 3), "text field missing")
        field.tap()
        app.typeText("Oi")
        wait("text not updated", until: { self.text("overlay-1", "text").contains("Oi") })
    }

    func testStickerPanelAddsASticker() {
        let before = overlayCount
        seek(to: 4)
        tapTool("Stickers")
        XCTAssertTrue(exists("panel-title"))
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tile-' OR identifier BEGINSWITH 'sticker-'")).firstMatch
        if first.waitForExistence(timeout: 3) { first.tap() } else { app.scrollViews.buttons.firstMatch.tap() }
        wait("no sticker added", until: { self.overlayCount > before })
    }

    func testCaptionsPanelOpens() {
        tapTool("Legendas")
        XCTAssertTrue(exists("panel-title"))
        closePanel()
    }

    func testAudioVolumeAndSpeed() {
        select("audio-0")
        openTool("Volume")
        setSlider("Volume", to: 0.3)
        wait("volume unchanged", until: { Double(self.text("audio-0", "vol"))! < 0.9 })
        closePanel()
        openTool("Velocidade")
        app.buttons["2x"].tap()
        wait("speed unchanged", until: { Double(self.text("audio-0", "speed"))! == 2 })
    }

    func testAudioSplitDuplicateDelete() {
        select("audio-0", at: 4)
        tapTool("Dividir")
        wait("audio not split", until: { self.audioCount == 2 })
        select("audio-0", at: 1)
        tapTool("Duplicar")
        wait("audio not duplicated", until: { self.audioCount == 3 })
        tapTool("Excluir")
        wait("audio not deleted", until: { self.audioCount == 2 })
    }

    func testVoiceEffectsPanelOpens() {
        select("audio-0")
        openTool("Voz")
        XCTAssertTrue(app.buttons.matching(identifier: "panel-done").firstMatch.exists)
        closePanel()
    }

    func testBeatsPanelOpens() {
        select("audio-0")
        openTool("Batidas")
        XCTAssertTrue(exists("panel-title"))
        closePanel()
    }
}
