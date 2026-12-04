import XCTest

final class HelpTests: UITestCase {
    func testHelpListsEveryTopicAndOpensOne() {
        launch("library")
        el("help").tap()
        XCTAssertTrue(exists("help-start", timeout: 5))
        for id in ["timeline", "layers", "export", "keys"] { XCTAssertTrue(exists("help-\(id)"), id) }
        el("help-layers").tap()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 3))
        app.navigationBars.buttons.firstMatch.tap()
        el("help-close").tap()
        XCTAssertTrue(exists("resume-project", timeout: 5))
    }

    func testTourPagesThroughAndFinishes() {
        launch("library", arguments: ["-ShowTour"])
        XCTAssertTrue(exists("tour", timeout: 10))
        for _ in 0 ..< 3 { el("tour-next").tap() }
        el("tour-next").tap() // "Começar" on the last page
        XCTAssertTrue(exists("resume-project", timeout: 5))
    }

    func testTourCanBeSkippedAndDoesNotReturnInTests() {
        launch("library", arguments: ["-ShowTour"])
        el("tour-skip").tap()
        XCTAssertTrue(exists("resume-project", timeout: 5))
    }

    func testHelpCanReopenTheTour() {
        launch("library")
        el("help").tap()
        el("help-tour").tap()
        XCTAssertTrue(exists("tour", timeout: 5))
    }
}
