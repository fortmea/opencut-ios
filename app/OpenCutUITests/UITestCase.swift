import XCTest

/// Base class: launches the app on a generated project and offers helpers that read what the app
/// reports through accessibility values ("key=value;key=value"). Those values are attached only
/// under UI tests (`View.machineState`), never for VoiceOver users.
@MainActor
class UITestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
    }

    /// Launches with a seed scenario: `basic`, `blank`, `library` or `empty`.
    func launch(_ scenario: String = "basic", arguments: [String] = [], language: String = "pt-BR") {
        app = XCUIApplication()
        app.launchArguments = ["-UITestScenario", scenario, "-AppleLanguages", "(\(language))", "-AppleLocale", language.replacingOccurrences(of: "-", with: "_")] + arguments
        app.launch()
        if scenario == "basic" || scenario == "blank" || scenario == "reopen" {
            XCTAssertTrue(el("timeline").waitForExistence(timeout: 60), "the editor did not open")
        }
        if scenario == "basic" { XCTAssertTrue(el("clip-2").waitForExistence(timeout: 30)) }
    }

    // MARK: Elements

    func el(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func tool(_ title: String) -> XCUIElement { el("tool-\(title)") }

    /// Scrolls the tool bar until the tool can be tapped.
    @discardableResult
    func reveal(_ title: String) -> XCUIElement {
        let button = tool(title)
        let bar = el("toolbar")
        // Pinned tools (Excluir, Camada) sit beside the scrolling bar and are always reachable.
        if ["Excluir", "Camada"].contains(title) { return button }
        func drag(by dx: CGFloat) {
            let from = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: dx, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        for _ in 0 ..< 30 {
            guard button.exists else { return button }
            let frame = button.frame
            if frame.minX >= bar.frame.minX, frame.maxX <= bar.frame.maxX { return button }
            drag(by: frame.minX < bar.frame.minX ? 120 : -120) // small steps: a swipe overshoots
        }
        return button
    }

    func tapTool(_ title: String) {
        let button = reveal(title)
        XCTAssertTrue(button.exists, "tool \(title) missing")
        XCTAssertTrue(button.isEnabled, "tool \(title) disabled")
        button.tap()
    }

    /// Picks an entry of the pinned "Camada" menu.
    func tapLayer(_ title: String) {
        let menu = tool("Camada")
        XCTAssertTrue(menu.waitForExistence(timeout: 3), "layer menu missing")
        menu.tap()
        let item = tool(title)  // by identifier, so it also works in the English run
        XCTAssertTrue(item.waitForExistence(timeout: 3), "\(title) missing")
        item.tap()
    }

    func tile(_ title: String) -> XCUIElement { el("tile-\(title)") }

    func exists(_ id: String, timeout: TimeInterval = 3) -> Bool { el(id).waitForExistence(timeout: timeout) }

    /// Waits until `condition` holds (polling), failing the test with `message` otherwise.
    func wait(_ message: String, timeout: TimeInterval = 8, until condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        XCTFail(message, file: file, line: line)
    }

    // MARK: Values

    func fields(_ id: String) -> [String: String] {
        guard let value = el(id).value as? String else { return [:] }
        var result: [String: String] = [:]
        for part in value.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1)
            if pair.count == 2 { result[String(pair[0])] = String(pair[1]) }
        }
        return result
    }

    func number(_ id: String, _ key: String) -> Double {
        Double(fields(id)[key] ?? "") ?? .nan
    }

    var time: Double { number("timeline", "time") }
    var zoom: Double { number("timeline", "zoom") }
    var clipCount: Int { Int(number("timeline", "clips")) }
    var overlayCount: Int { Int(number("timeline", "overlays")) }
    var audioCount: Int { Int(number("timeline", "audio")) }

    func isSelected(_ id: String) -> Bool { fields(id)["sel"] == "1" }

    // MARK: Gestures

    /// Moves the playhead to `seconds` by typing it in the hidden test field (exact; the scrolling
    /// gesture itself is covered by `scroll(bySeconds:)`).
    func seek(to seconds: Double) {
        let field = app.textFields["debug-seek"]
        XCTAssertTrue(field.waitForExistence(timeout: 3), "debug field missing")
        for _ in 0 ..< 3 {
            field.tap()
            field.typeText(String(format: "%.3f\n", seconds))
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
            if abs(time - seconds) < 0.12 { return }
        }
    }

    /// Scrolls the timeline with a finger drag; positive moves the playhead later.
    func scroll(bySeconds seconds: Double) {
        let timeline = el("timeline")
        let start = timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.1))
        let end = start.withOffset(CGVector(dx: -CGFloat(seconds * zoom), dy: 0))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.4)
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
    }

    /// A screen coordinate, in points from the top-left corner of the screen.
    func screenPoint(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    /// Scrolls the timeline so the playhead is `seconds` into the block, then returns where its centre is.
    func bringIntoView(_ id: String, at seconds: Double? = nil) {
        let start = number(id, "start")
        seek(to: start + (seconds ?? number(id, "dur") / 2))
    }

    /// Taps a timeline block at the playhead (the block must span it).
    func tapAtPlayhead(_ id: String) {
        screenPoint(el("timeline").frame.midX, el(id).frame.midY).tap()
    }

    /// Selects a timeline block: scrolls to it, then taps it under the playhead.
    func select(_ id: String, at seconds: Double? = nil) {
        bringIntoView(id, at: seconds)
        tapAtPlayhead(id)
        wait("\(id) was not selected", until: { self.isSelected(id) })
    }

    /// Long press then drag on a block's centre, by (dx, dy) points.
    func dragBlock(_ id: String, dx: CGFloat, dy: CGFloat = 0, hold: TimeInterval = 0.6) {
        let frame = el(id).frame
        let from = screenPoint(el("timeline").frame.midX, frame.midY)
        from.press(forDuration: hold, thenDragTo: from.withOffset(CGVector(dx: dx, dy: dy)))
    }

    /// Drags a trim handle of the selected block by `dx` points.
    func trim(_ handle: String, by dx: CGFloat) {
        let target = el(handle)
        XCTAssertTrue(target.waitForExistence(timeout: 3), "\(handle) not shown")
        let from = target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: dx, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    func center(of id: String) -> XCUICoordinate {
        el(id).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    }

    func closePanel() {
        if el("panel-done").exists { el("panel-done").tap() }
        wait("the panel did not close", until: { !self.el("panel-title").exists })
    }
}

extension UITestCase {
    /// A string field of a block's accessibility value (for text such as `filter=vivid`).
    func text(_ id: String, _ key: String) -> String { fields(id)[key] ?? "" }

    /// Taps a tool, waiting for it to be enabled.
    func openTool(_ title: String, panel: Bool = true) {
        tapTool(title)
        if panel { XCTAssertTrue(exists("panel-title", timeout: 5), "panel for \(title) did not open") }
    }

    /// Drags the panel sheet up by its title (to the large detent), or scrolls its content when it is
    /// already large.
    func pullPanelUp() {
        let title = el("panel-title")
        if title.exists, title.frame.minY > 200 {
            title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: screenPoint(app.frame.midX, 120), withVelocity: .slow, thenHoldForDuration: 0.3)
        } else {
            screenPoint(16, app.frame.maxY - 120)
                .press(forDuration: 0.05, thenDragTo: screenPoint(16, app.frame.maxY - 320), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
    }

    /// Hittable and clear of the home-indicator strip at the bottom edge (a slider drawn there is
    /// reported hittable, but a finger on it opens the app switcher instead).
    func sliderReachable(_ slider: XCUIElement) -> Bool {
        slider.isHittable && slider.frame.maxY < app.frame.maxY - 60
    }

    /// Moves a panel slider to a fraction (0...1) of its range.
    func setSlider(_ title: String, to fraction: CGFloat) {
        let slider = app.sliders["slider-\(title)"]
        XCTAssertTrue(slider.waitForExistence(timeout: 3), "slider \(title) missing")
        // Panels scroll: pull the slider up from below the fold.
        var tries = 0
        while !sliderReachable(slider), tries < 4 {
            pullPanelUp()
            tries += 1
            RunLoop.current.run(until: Date().addingTimeInterval(0.8)) // let the scrolling settle
        }
        slider.adjust(toNormalizedSliderPosition: fraction)
    }

    /// Drags the thumb of a slider like a finger would (for sliders that `adjust` does not move).
    func dragSlider(_ title: String, from start: CGFloat, to end: CGFloat) {
        let slider = app.sliders["slider-\(title)"]
        var tries = 0
        while !sliderReachable(slider), tries < 4 {
            pullPanelUp()
            tries += 1
            RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        }
        let a = slider.coordinate(withNormalizedOffset: CGVector(dx: start, dy: 0.5))
        let b = slider.coordinate(withNormalizedOffset: CGVector(dx: end, dy: 0.5))
        a.press(forDuration: 0.1, thenDragTo: b)
    }

    func sliderValue(_ title: String) -> Double { Double(app.sliders["slider-\(title)"].value as? String ?? "") ?? .nan }

    /// Preview state of the selected item.
    var previewState: [String: Double] {
        var result: [String: Double] = [:]
        for (key, value) in fields("preview") { if let number = Double(value) { result[key] = number } }
        return result
    }
}
