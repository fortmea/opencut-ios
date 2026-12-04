import XCTest

final class SmokeTests: UITestCase {
    func testEditorOpensWithTheSeededProject() {
        launch("basic")
        XCTAssertEqual(clipCount, 3)
        XCTAssertEqual(overlayCount, 3)
        XCTAssertEqual(audioCount, 1)
        XCTAssertEqual(number("clip-0", "dur"), 3, accuracy: 0.05)
    }
}
