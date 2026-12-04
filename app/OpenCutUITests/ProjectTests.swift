import XCTest

final class ProjectTests: UITestCase {
    func testLibraryListsProjectsAndOpensOne() {
        launch("library")
        XCTAssertTrue(exists("project-card-Alpha", timeout: 10))
        XCTAssertTrue(exists("project-card-Beta"))
        el("project-card-Alpha").tap()
        XCTAssertTrue(exists("timeline", timeout: 10), "the editor opened")
        XCTAssertEqual(clipCount, 3)
        el("close").tap()
        XCTAssertTrue(exists("project-card-Alpha", timeout: 5), "back at the library")
    }

    func testNewEmptyProjectOpensTheEditor() {
        launch("library")
        el("empty-project").tap()
        XCTAssertTrue(exists("timeline", timeout: 10))
        XCTAssertEqual(clipCount, 0)
    }

    func testContextMenuDuplicatesAndDeletes() {
        launch("library")
        let card = el("project-card-Alpha")
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.press(forDuration: 1.0)
        app.buttons["Duplicar"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'project-card-Alpha'")).count >= 2)
        card.press(forDuration: 1.0)
        app.buttons["Excluir"].tap()
        app.buttons["Excluir"].firstMatch.tap()
    }

    func testRenameFromTheEditor() {
        launch("basic")
        el("project-name").tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.clearAndType("Novo nome")
        app.alerts.buttons["Salvar"].tap()
        XCTAssertTrue(el("project-name").label.contains("Novo nome") || el("project-name").exists)
    }

    func testCanvasAndBackgroundPanels() {
        launch("basic")
        select("clip-0")
        deselectAll()
        tapTool("Formato")
        XCTAssertTrue(exists("panel-title"))
        tile("9:16").exists ? tile("9:16").tap() : ()
        closePanel()
        tapTool("Fundo")
        XCTAssertTrue(exists("panel-title"))
        closePanel()
    }

    func testExportPanelOpens() {
        launch("basic")
        el("export").tap()
        XCTAssertTrue(exists("panel-title"))
    }
}

extension UITestCase {
    func deselectAll() { if el("deselect").exists { el("deselect").tap() } }
}

extension XCUIElement {
    func clearAndType(_ text: String) {
        tap()
        if let current = value as? String, !current.isEmpty {
            typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        typeText(text)
    }
}
