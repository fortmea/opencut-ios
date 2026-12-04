import XCTest

final class LifecycleTests: UITestCase {
    /// Edit, leave the app (Home) and kill it without closing the editor, then start it again.
    /// The 0.7 s autosave is switched off, so only the save on leaving the foreground can have kept the edit.
    func testEditSurvivesHomeAndTerminate() {
        let documents = UUID().uuidString
        launch("basic", arguments: ["-UITestDocuments", documents, "-UITestNoAutosave"])
        select("clip-0")
        tapTool("Duplicar")
        wait("not duplicated", until: { self.clipCount == 4 })
        XCUIDevice.shared.press(.home)
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        app.terminate()

        launch("reopen", arguments: ["-UITestDocuments", documents])
        wait("the edit was lost", until: { self.clipCount == 4 })
    }
}
