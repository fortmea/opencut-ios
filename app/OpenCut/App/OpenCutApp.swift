import AVFoundation
import SwiftUI

@main
struct OpenCutApp: App {
    @State private var store: ProjectStore

    init() {
        #if DEBUG
        // UI tests run on their own documents folder.
        _store = State(initialValue: UITestSeed.scenario == nil ? ProjectStore() : ProjectStore(documents: UITestSeed.freshDocuments()))
        #else
        _store = State(initialValue: ProjectStore())
        #endif
        // Package exports, caption sound and voice takes of an earlier run are not needed any more.
        ProjectStore.cleanTemporaryFiles()
        // The preview must be heard with the silent switch on, like any video player.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    var body: some Scene {
        WindowGroup {
            ProjectsView()
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}
