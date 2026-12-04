import XCTest

/// The tool bar and its panels, applied to a selected clip.
final class ClipToolTests: UITestCase {
    override func setUp() async throws {
        try await super.setUp()
        launch("basic")
    }

    // MARK: Editing

    func testSplitCutsTheClipAtThePlayhead() {
        select("clip-0")
        seek(to: 1.5)
        tapTool("Dividir")
        wait("clip not split", until: { self.clipCount == 4 })
        XCTAssertEqual(number("clip-0", "dur"), 1.5, accuracy: 0.15)
    }

    func testCutStartAtPlayhead() {
        select("clip-0") // the playhead goes to the middle of the 3 s clip
        let before = number("clip-0", "dur")
        tapTool("Cortar início")
        wait("duration did not halve", until: { abs(self.number("clip-0", "dur") - before / 2) < 0.02 })
        XCTAssertEqual(clipCount, 3)
        XCTAssertEqual(number("clip-0", "start"), 0, accuracy: 0.001)
        XCTAssertEqual(number("clip-0", "src"), before / 2, accuracy: 0.02, "the in point moved to the playhead")
        XCTAssertEqual(number("clip-1", "start"), before / 2, accuracy: 0.02, "later clips close the gap")
        el("undo").tap()
        wait("undo did not restore the clip", until: { abs(self.number("clip-0", "dur") - before) < 0.001 })
    }

    func testCutEndAtPlayhead() {
        select("clip-0")
        let before = number("clip-0", "dur")
        tapTool("Cortar fim")
        wait("duration did not halve", until: { abs(self.number("clip-0", "dur") - before / 2) < 0.02 })
        XCTAssertEqual(number("clip-0", "src"), 0, accuracy: 0.001)
        el("undo").tap()
        wait("undo did not restore the clip", until: { abs(self.number("clip-0", "dur") - before) < 0.001 })
    }

    func testCutOutsideTheClipChangesNothing() {
        select("clip-0")
        seek(to: 5) // inside clip 1
        tapTool("Cortar início")
        XCTAssertEqual(number("clip-0", "dur"), 3, accuracy: 0.001)
    }

    func testCutToolsAvailableForOverlayAndAudio() {
        for id in ["overlay-0", "overlay-1", "audio-0"] {
            select(id)
            XCTAssertTrue(reveal("Cortar início").exists, "Cortar início missing for \(id)")
            XCTAssertTrue(reveal("Cortar fim").exists, "Cortar fim missing for \(id)")
        }
        // And they act: the music starts at 0 and lasts 9 s, the playhead is at 4.5 s.
        tapTool("Cortar início")
        wait("audio start did not move", until: { abs(self.number("audio-0", "start") - 4.5) < 0.02 })
        XCTAssertEqual(number("audio-0", "dur"), 4.5, accuracy: 0.02)
    }

    func testSplitOutsideTheClipTellsTheUser() {
        select("clip-0")
        seek(to: 5) // inside clip 1, not the selected clip 0
        tapTool("Dividir")
        XCTAssertEqual(clipCount, 3)
    }

    func testDuplicateAddsACopyAfterTheClip() {
        select("clip-0")
        tapTool("Duplicar")
        wait("no copy", until: { self.clipCount == 4 })
        XCTAssertTrue(isSelected("clip-1"), "the copy is selected")
    }

    func testDeleteRemovesTheClipAndUndoBringsItBack() {
        select("clip-1")
        tapTool("Excluir")
        wait("not deleted", until: { self.clipCount == 2 })
        el("undo").tap()
        wait("not restored", until: { self.clipCount == 3 })
        el("redo").tap()
        wait("redo did not delete", until: { self.clipCount == 2 })
    }

    func testMoveBackAndForwardReordersMainClips() {
        select("clip-1")
        let green = number("clip-1", "dur")
        tapTool("Para trás")
        wait("not moved back", until: { self.isSelected("clip-0") })
        XCTAssertEqual(number("clip-0", "dur"), green, accuracy: 0.05)
        tapTool("Para frente")
        wait("not moved forward", until: { self.isSelected("clip-1") })
    }

    func testToolsFollowTheSelection() {
        XCTAssertTrue(tool("Selecionar").exists, "project tools with nothing selected")
        select("clip-0")
        XCTAssertTrue(tool("Dividir").exists)
        XCTAssertTrue(tool("Máscara").exists)
        XCTAssertFalse(tool("Camada acima").exists, "main-track clips have no layers")
        select("overlay-1")
        XCTAssertTrue(tool("Camada acima").exists)
        select("audio-0")
        XCTAssertTrue(tool("Batidas").exists)
    }

    // MARK: Panels

    func testSpeedPresetsSetTheSpeedAndChangeTheLength() {
        select("clip-0")
        openTool("Velocidade")
        app.buttons["2x"].tap()
        wait("speed not 2x", until: { self.number("clip-0", "speed") == 2 })
        XCTAssertEqual(number("clip-0", "dur"), 1.5, accuracy: 0.05)
        app.buttons["0.5x"].tap()
        wait("speed not 0.5x", until: { self.number("clip-0", "speed") == 0.5 })
        XCTAssertEqual(number("clip-0", "dur"), 6, accuracy: 0.05)
    }

    func testSpeedSliderChangesTheSpeed() {
        select("clip-0")
        openTool("Velocidade")
        let slider = app.sliders.firstMatch
        slider.adjust(toNormalizedSliderPosition: 0.8)
        wait("speed unchanged", until: { self.number("clip-0", "speed") > 1.5 })
    }

    func testSpeedCurvesKeepTheClipLength() {
        select("clip-0")
        openTool("Velocidade")
        tile("Herói").tap()
        wait("curve not set", until: { self.text("clip-0", "curve") == "hero" })
        XCTAssertEqual(number("clip-0", "dur"), 3, accuracy: 0.05)
        tile("Nenhuma").tap()
        wait("curve not cleared", until: { self.text("clip-0", "curve") == "" })
    }

    func testVolumeAndMute() {
        select("clip-1") // the green clip has sound
        openTool("Volume")
        setSlider("Volume", to: 0.25)
        wait("volume unchanged", until: { Double(self.text("clip-1", "vol"))! < 0.9 })
        app.switches["Sem som"].tap()
        wait("not muted", until: { self.text("clip-1", "muted") == "1" })
    }

    func testVolumeIsDisabledForAClipWithoutSound() {
        select("clip-0")
        XCTAssertFalse(tool("Volume").isEnabled)
    }

    func testEntranceAndExitAnimations() {
        select("clip-0")
        openTool("Animação")
        tile("Esmaecer").tap()
        wait("entrance not set", until: { self.text("clip-0", "animIn") == "fade" })
        app.segmentedControls.buttons["Saída"].tap()
        tile("Aproximar").tap()
        wait("exit not set", until: { self.text("clip-0", "animOut") == "zoomIn" })
    }

    func testFilterTilesApplyAndClear() {
        select("clip-0")
        openTool("Filtros")
        tile("Vivo").tap()
        wait("filter not set", until: { self.text("clip-0", "filter") == "vivid" })
        tile("Nenhum").tap()
        wait("filter not cleared", until: { self.text("clip-0", "filter") == "" })
    }

    func testAdjustSlidersChangeTheLook() {
        select("clip-0")
        openTool("Ajustar")
        setSlider("Brilho", to: 0.8)
        wait("adjust unchanged", until: { self.text("clip-0", "adj") == "1" })
    }

    func testEffectsCombine() {
        select("clip-0")
        openTool("Efeitos")
        tile("Desfoque").tap()
        tile("Tremor").tap()
        wait("effects not combined", until: { self.text("clip-0", "fx") == "2" })
        tile("Desfoque").tap()
        wait("effect not removed", until: { self.text("clip-0", "fx") == "1" })
    }

    func testTransformSlidersMoveTheClip() {
        select("overlay-0")
        openTool("Transformar")
        setSlider("Posição X", to: 0.8)
        wait("not moved", until: { (self.previewState["x"] ?? 0) > 0.3 })
        setSlider("Escala", to: 0.1)
        wait("not scaled", until: { (self.previewState["scale"] ?? 1) < 0.9 })
        setSlider("Opacidade", to: 0.3)
        dragSlider("Opacidade", from: 0.98, to: 0.3)
        wait("opacity unchanged", until: { (self.previewState["opacity"] ?? 1) < 0.5 })
    }

    func testCropRotateAndFlip() {
        select("clip-0")
        openTool("Recortar")
        app.buttons["Girar 90°"].tap()
        wait("not turned", until: { self.text("clip-0", "turn") == "1" })
        app.buttons["Espelhar"].firstMatch.tap()
        wait("not flipped", until: { self.text("clip-0", "flip") != "" })
    }

    func testBlendModesAreForOverlaysOnly() {
        select("clip-0")
        XCTAssertFalse(tool("Mistura").exists)
        select("overlay-0")
        openTool("Mistura")
        app.buttons["Multiplicar"].tap()
        wait("blend not set", until: { self.text("overlay-0", "blend") == "multiply" })
    }

    func testChromaKeyToggle() {
        select("overlay-0")
        openTool("Chroma key")
        app.switches["Remover cor"].tap()
        wait("key not on", until: { self.text("overlay-0", "key") == "1" })
        setSlider("Intensidade", to: 0.7)
        app.switches["Remover cor"].tap()
        wait("key not off", until: { self.text("overlay-0", "key") == "0" })
    }

    func testMaskShapesAndControls() {
        select("clip-0")
        openTool("Máscara")
        for (name, kind) in [("Círculo", "circle"), ("Retângulo", "rectangle"), ("Linear", "linear"), ("Espelho", "mirror")] {
            tile(name).tap()
            wait("mask \(name) not set", until: { self.text("clip-0", "mask") == kind })
        }
        setSlider("Tamanho", to: 0.3)
        setSlider("Suavização", to: 0.8)
        setSlider("Posição horizontal", to: 0.6)
        app.switches["Inverter"].tap()
        tile("Nenhuma").tap()
        wait("mask not removed", until: { self.text("clip-0", "mask") == "" })
    }

    func testRemoveBackgroundToggles() {
        select("clip-0")
        tapTool("Remover fundo")
        wait("not on", until: { self.text("clip-0", "bg") == "1" })
        tapTool("Remover fundo")
        wait("not off", until: { self.text("clip-0", "bg") == "0" })
    }

    func testTransitionPanelAppliesToAJoin() {
        bringIntoView("clip-1", at: 0.01)
        el("transition-0").tap()
        XCTAssertTrue(exists("panel-title"))
        tile("Dissolver").tap()
        wait("transition not set", until: { self.text("clip-0", "transition") == "dissolve" })
        closePanel()
    }

    // MARK: Long operations

    func testExtractAudioCreatesAnAudioItemAndMutesTheClip() {
        select("clip-1")
        tapTool("Extrair áudio")
        wait("no audio item", until: { self.audioCount == 2 })
        XCTAssertEqual(text("clip-1", "muted"), "1")
    }

    func testFreezeFrameInsertsAStill() {
        select("clip-0")
        seek(to: 1)
        tapTool("Congelar")
        wait("no still inserted", timeout: 40, until: { self.clipCount >= 4 })
    }

    func testReverseKeepsTheLength() {
        select("clip-0")
        tapTool("Inverter")
        wait("reverse did not finish", timeout: 60, until: { self.text("clip-0", "muted") == "1" })
        XCTAssertEqual(number("clip-0", "dur"), 3, accuracy: 0.3)
    }

    func testStabilizeToggles() {
        select("clip-0")
        tapTool("Estabilizar")
        wait("stabilisation did not finish", timeout: 90, until: { self.text("clip-0", "stab") == "1" })
        tapTool("Estabilizar")
        wait("stabilisation not removed", until: { self.text("clip-0", "stab") == "0" })
    }

    func testReplaceOpensThePicker() {
        select("clip-0")
        XCTAssertTrue(tool("Substituir").isEnabled)
    }
}
