import XCTest

/// Takes the pictures used in the user guide and on the project site. Opt-in: it only runs when
/// the folder `/tmp/opencut-docshots` exists (see `scripts/docs-media.sh`); the simulator shares the
/// Mac's file system, so the PNGs land there.
final class DocShotsTests: UITestCase {
    private let folder = URL(fileURLWithPath: "/tmp/opencut-docshots", isDirectory: true)

    override func setUp() async throws {
        try await super.setUp()
        try XCTSkipUnless(FileManager.default.fileExists(atPath: folder.path), "doc shots are opt-in")
    }

    private func shot(_ name: String) {
        RunLoop.current.run(until: Date().addingTimeInterval(0.7))
        let suffix = language == "en" ? "en" : "pt"
        let png = app.screenshot().pngRepresentation
        try? png.write(to: folder.appendingPathComponent("\(name)-\(suffix).png"))
    }

    private var language: String { FileManager.default.fileExists(atPath: folder.appendingPathComponent("en").path) ? "en" : "pt-BR" }

    func testLibraryAndHelp() {
        launch("library", language: language)
        XCTAssertTrue(exists("resume-project", timeout: 10))
        shot("library")
        el("help").tap()
        XCTAssertTrue(exists("help-start", timeout: 5))
        shot("help")
        el("help-layers").tap()
        shot("help-topic")
    }

    func testTour() {
        launch("library", arguments: ["-ShowTour"], language: language)
        XCTAssertTrue(exists("tour", timeout: 10))
        shot("tour-1")
        el("tour-next").tap()
        shot("tour-2")
    }

    func testEditorOverview() {
        launch("basic", language: language)
        seek(to: 2)
        shot("editor")
        select("overlay-0")
        shot("selection")
        tapLayer("Camada acima")
        shot("layers")
    }

    func testPanels() {
        launch("basic", language: language)
        select("clip-0")
        for (tool, name) in [("Velocidade", "panel-speed"), ("Filtros", "panel-filters"), ("Efeitos", "panel-effects"),
                             ("Máscara", "panel-mask"), ("Animação", "panel-animation"), ("Ajustar", "panel-adjust")] {
            openTool(tool)
            shot(name)
            closePanel()
        }
    }

    func testTextTransitionExportAndMarkers() {
        launch("basic", language: language)
        select("overlay-1")
        openTool("Editar")
        shot("panel-text")
        closePanel()
        deselectAll()
        seek(to: 2)
        tapTool("Marcador")
        seek(to: 6)
        tapTool("Marcador")
        shot("markers")
        bringIntoView("clip-1", at: 0.01)
        el("transition-0").tap()
        shot("panel-transition")
        closePanel()
        el("export").tap()
        XCTAssertTrue(exists("export-audio", timeout: 5))
        shot("panel-export")
    }

    func testMultiSelect() {
        launch("basic", language: language)
        tapTool("Selecionar")
        el("clip-0").tap()
        bringIntoView("clip-1", at: 1)
        el("clip-1").tap()
        shot("multiselect")
    }
}
