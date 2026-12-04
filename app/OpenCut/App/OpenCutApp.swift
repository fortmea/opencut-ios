import AVFoundation
import SwiftUI

@main
struct OpenCutApp: App {
    @State private var store = ProjectStore()

    init() {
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
