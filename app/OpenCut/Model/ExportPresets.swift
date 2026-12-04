import Foundation

/// One-tap export settings for common destinations. They set resolution, frame rate and codec;
/// the canvas aspect stays the project's.
enum ExportPreset: String, CaseIterable, Sendable, Identifiable {
    case social, youtube, youtube4K, quick, smallFile

    var id: String { rawValue }

    var settings: ExportSettings {
        switch self {
        case .social: ExportSettings(resolution: .p1080, frameRate: 30, codec: .h264)
        case .youtube: ExportSettings(resolution: .p1080, frameRate: 60, codec: .h264)
        case .youtube4K: ExportSettings(resolution: .p2160, frameRate: 30, codec: .hevc)
        case .quick: ExportSettings(resolution: .p720, frameRate: 30, codec: .h264)
        case .smallFile: ExportSettings(resolution: .p720, frameRate: 24, codec: .hevc)
        }
    }

    /// Name shown to the user (a localisation key).
    var title: String {
        switch self {
        case .social: "Redes sociais"
        case .youtube: "YouTube 1080p60"
        case .youtube4K: "YouTube 4K"
        case .quick: "Rápido"
        case .smallFile: "Arquivo pequeno"
        }
    }

    /// The preset whose settings equal these, if any.
    static func matching(_ settings: ExportSettings) -> ExportPreset? {
        allCases.first { $0.settings == settings }
    }
}

/// Which moments of a timeline become frames of a GIF.
enum GIFPlan {
    static let maxDuration = 15.0
    static let framesPerSecond = 12
    static let shortSide = 480

    /// Frame times in seconds, evenly spaced from the start, at most `maxDuration` long.
    static func frameTimes(duration: Double, fps: Int = framesPerSecond, maxDuration: Double = maxDuration) -> [Double] {
        let length = min(max(0, duration), maxDuration)
        guard length > 0, fps > 0 else { return [] }
        let count = max(1, Int((length * Double(fps)).rounded(.down)))
        return (0 ..< count).map { Double($0) / Double(fps) }
    }

    /// Delay of each frame in the GIF, in seconds (GIF stores hundredths).
    static func frameDelay(fps: Int = framesPerSecond) -> Double {
        (1.0 / Double(max(1, fps)) * 100).rounded() / 100
    }
}
