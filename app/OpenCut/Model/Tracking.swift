import CoreGraphics
import Foundation

/// Where a followed subject was at a moment: `time` in seconds after the clip's start, `rect`
/// normalised to the upright picture with the origin at the top left.
struct TrackedBox: Sendable, Equatable {
    var time: Double
    var rect: CGRect
}

/// Turns the positions of a followed subject into keyframes that keep it centred on the canvas
/// (subject tracking and auto reframe). Pure; the Vision part is `SubjectTracker`.
enum Tracking {
    /// The fraction of the canvas a picture fills in each direction when fitted, for the picture's
    /// aspect (width / height) on a canvas of aspect `canvasAspect`.
    static func fit(pictureAspect: Double, canvasAspect: Double) -> (width: Double, height: Double) {
        guard pictureAspect > 0, canvasAspect > 0 else { return (1, 1) }
        return pictureAspect >= canvasAspect ? (1, canvasAspect / pictureAspect) : (pictureAspect / canvasAspect, 1)
    }

    /// The scale at which a fitted picture just covers the canvas.
    static func fillZoom(fitWidth: Double, fitHeight: Double) -> Double {
        max(1, 1 / max(0.001, fitWidth), 1 / max(0.001, fitHeight))
    }

    /// Keyframes that move the picture so the subject sits in the middle of the canvas.
    /// - Parameters:
    ///   - fitWidth/fitHeight: what fraction of the canvas the fitted picture covers.
    ///   - zoom: the scale of the keyframes; offsets are limited so the picture never leaves an empty edge.
    ///   - smoothing: 0 follows every sample, closer to 1 follows more slowly.
    ///   - minimumInterval: seconds between keyframes (samples closer than this are dropped).
    static func keyframes(from boxes: [TrackedBox], fitWidth: Double = 1, fitHeight: Double = 1, zoom: Double = 1,
                          rotation: Double = 0, opacity: Double = 1, smoothing: Double = 0.6,
                          minimumInterval: Double = 0.1) -> [Keyframe] {
        let ordered = boxes.sorted { $0.time < $1.time }
        guard !ordered.isEmpty else { return [] }
        let limitX = max(0, (zoom * fitWidth - 1) / 2)
        let limitY = max(0, (zoom * fitHeight - 1) / 2)
        let alpha = 1 - Motion.clamp(smoothing, 0, 0.95)
        var result: [Keyframe] = []
        var smoothX = Double(ordered[0].rect.midX)
        var smoothY = Double(ordered[0].rect.midY)
        for (index, box) in ordered.enumerated() {
            smoothX += (Double(box.rect.midX) - smoothX) * alpha
            smoothY += (Double(box.rect.midY) - smoothY) * alpha
            if let last = result.last, box.time - last.time < minimumInterval, index != ordered.count - 1 { continue }
            let x = Motion.clamp((0.5 - smoothX) * zoom * fitWidth, -limitX, limitX)
            let y = Motion.clamp((0.5 - smoothY) * zoom * fitHeight, -limitY, limitY)
            let frame = Keyframe(time: max(0, box.time), transform: Transform(x: x, y: y, scale: zoom, rotation: rotation), opacity: opacity)
            if let last = result.last, frame.time - last.time < 0.001 { result[result.count - 1] = frame } else { result.append(frame) }
        }
        return result
    }
}
