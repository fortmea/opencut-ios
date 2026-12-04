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

// MARK: - Choosing the subject and mapping time

extension Tracking {
    /// Where a tap on the canvas lands on the clip's source picture, or nil when it misses the picture.
    /// - Parameters:
    ///   - tap: position on the canvas, 0...1, origin at the top left.
    ///   - state: the clip's transform at the playhead (keyframes included).
    ///   - fitWidth/fitHeight: fraction of the canvas the fitted, cropped and turned picture covers.
    ///   - crop/rotationSteps/flipH/flipV: how the clip shows its source (the renderer crops, turns, then flips).
    /// - Returns: a point in the upright source picture (before the crop), 0...1, top-left origin.
    static func subjectPoint(tap: CGPoint, state: MotionState, canvasAspect: Double, fitWidth: Double, fitHeight: Double,
                             crop: Crop = Crop(), rotationSteps: Int = 0, flipH: Bool = false, flipV: Bool = false) -> CGPoint? {
        let scale = max(0.001, state.transform.scale)
        // Canvas offsets from the picture's centre, in units of the canvas height (x grows with the aspect).
        let dx = (Double(tap.x) - 0.5 - state.transform.x) * canvasAspect
        let dy = Double(tap.y) - 0.5 - state.transform.y
        // Undo the clockwise rotation, then the scale.
        let angle = state.transform.rotation * .pi / 180
        let rx = (dx * cos(angle) + dy * sin(angle)) / scale
        let ry = (-dx * sin(angle) + dy * cos(angle)) / scale
        let width = max(0.001, fitWidth * canvasAspect)
        let height = max(0.001, fitHeight)
        var u = 0.5 + rx / width
        var v = 0.5 + ry / height
        guard u >= 0, u <= 1, v >= 0, v <= 1 else { return nil }
        if flipV { v = 1 - v }
        if flipH { u = 1 - u }
        let a: Double, b: Double
        switch ((rotationSteps % 4) + 4) % 4 {
        case 1: (a, b) = (v, 1 - u)
        case 2: (a, b) = (1 - u, 1 - v)
        case 3: (a, b) = (1 - v, u)
        default: (a, b) = (u, v)
        }
        return CGPoint(x: crop.x + a * crop.width, y: crop.y + b * crop.height)
    }

    /// The box Vision starts from: `size` (a fraction of the picture) around `point`, kept inside the picture.
    static func subjectBox(around point: CGPoint, size: Double = 0.2) -> CGRect {
        let side = Motion.clamp(size, 0.02, 1)
        let x = Motion.clamp(Double(point.x) - side / 2, 0, 1 - side)
        let y = Motion.clamp(Double(point.y) - side / 2, 0, 1 - side)
        return CGRect(x: x, y: y, width: side, height: side)
    }

    /// Seconds on the timeline (after the clip's start) at which the source reaches `offset` seconds into
    /// the clip's source range, for a clip cut into `slices` that each play at one speed.
    static func localTime(ofSourceOffset offset: Double, slices: [(length: Double, speed: Double)]) -> Double {
        var remaining = max(0, offset)
        var local = 0.0
        for slice in slices {
            if remaining <= slice.length { return local + remaining / slice.speed }
            remaining -= slice.length
            local += slice.length / slice.speed
        }
        return local
    }
}
