import XCTest

/// Slow gesture demos for the user guide and the site. Opt-in like `DocShotsTests`; `scripts/docs-media.sh`
/// records the simulator while each test runs and cuts the video between the two time stamps the test writes.
final class DocVideosTests: UITestCase {
    private let folder = URL(fileURLWithPath: "/tmp/opencut-docshots", isDirectory: true)
    private var started = Date()

    override func setUp() async throws {
        try await super.setUp()
        try XCTSkipUnless(FileManager.default.fileExists(atPath: folder.path), "doc videos are opt-in")
    }

    private func begin() {
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        started = Date()
    }

    private func end(_ name: String) {
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        let text = "\(started.timeIntervalSince1970) \(Date().timeIntervalSince1970)"
        try? text.write(to: folder.appendingPathComponent("mark-\(name).txt"), atomically: true, encoding: .utf8)
    }

    private func slowDrag(_ from: XCUICoordinate, by offset: CGVector, hold: TimeInterval = 0.5) {
        from.press(forDuration: hold, thenDragTo: from.withOffset(offset), withVelocity: .slow, thenHoldForDuration: 0.6)
    }

    private func pause(_ seconds: TimeInterval = 0.8) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    func testLayersDemo() {
        launch("basic")
        begin()
        scroll(bySeconds: 2)
        tapAtPlayhead("overlay-0")
        pause()
        let block = screenPoint(el("timeline").frame.midX, el("overlay-0").frame.midY)
        slowDrag(block, by: CGVector(dx: 0, dy: -70))
        pause(1.2)
        slowDrag(screenPoint(el("timeline").frame.midX, el("overlay-0").frame.midY), by: CGVector(dx: 0, dy: 70))
        end("layers")
    }

    func testTrimDemo() {
        launch("basic")
        begin()
        scroll(bySeconds: 1.5)
        tapAtPlayhead("clip-0")
        pause()
        trim("trim-trailing", by: -70)
        pause()
        trim("trim-leading", by: 50)
        pause()
        end("trim")
    }

    func testPreviewDemo() {
        launch("basic")
        begin()
        scroll(bySeconds: 2)
        tapAtPlayhead("overlay-0")
        pause()
        let preview = el("preview")
        slowDrag(preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), by: CGVector(dx: 70, dy: -30), hold: 0.2)
        preview.pinch(withScale: 1.5, velocity: 0.8)
        pause()
        preview.rotate(.pi / 6, withVelocity: 0.6)
        end("preview")
    }

    func testTimelineAndMarkersDemo() {
        launch("basic")
        begin()
        el("timeline").pinch(withScale: 1.6, velocity: 0.8)
        pause()
        scroll(bySeconds: 1.2)
        // The pinch can leave the clip under the fingers selected; the marker tools need no selection.
        if el("deselect").exists { el("deselect").tap() }
        tapTool("Marcador")
        pause()
        scroll(bySeconds: 2)
        tapTool("Marcador")
        pause()
        tapTool("Marcador anterior")
        end("timeline")
    }
}
