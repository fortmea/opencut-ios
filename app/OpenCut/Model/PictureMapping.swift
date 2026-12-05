import CoreGraphics
import Foundation

/// Maps points between a clip's upright source picture and the picture as the renderer shows it (after
/// crop, quarter turns and flips). Pure; shared by object cutout, auto reframe and face blur.
enum PictureMapping {
    /// The fraction of the canvas the clip's fitted picture covers in each direction (crop and quarter
    /// turns included).
    static func fit(of clip: Clip, canvasAspect: Double) -> (width: Double, height: Double) {
        guard clip.media.width > 0, clip.media.height > 0 else { return (1, 1) }
        var aspect = clip.media.aspect * clip.crop.width / max(0.001, clip.crop.height)
        if ((clip.rotationSteps % 4) + 4) % 4 % 2 == 1 { aspect = 1 / aspect }
        return Tracking.fit(pictureAspect: aspect, canvasAspect: canvasAspect)
    }

    /// Where a point of the upright source (0...1, top-left origin) appears in the shown picture (0...1,
    /// top-left origin). The inverse of the last steps of `Tracking.subjectPoint`: the renderer crops, turns,
    /// then flips. A point outside the crop gives values outside 0...1.
    static func shown(fromSource point: CGPoint, crop: Crop, rotationSteps: Int, flipH: Bool, flipV: Bool) -> CGPoint {
        let a = (Double(point.x) - crop.x) / max(0.0001, crop.width)
        let b = (Double(point.y) - crop.y) / max(0.0001, crop.height)
        var u: Double
        var v: Double
        switch ((rotationSteps % 4) + 4) % 4 {
        case 1: (u, v) = (1 - b, a)
        case 2: (u, v) = (1 - a, 1 - b)
        case 3: (u, v) = (b, 1 - a)
        default: (u, v) = (a, b)
        }
        if flipH { u = 1 - u }
        if flipV { v = 1 - v }
        return CGPoint(x: u, y: v)
    }

    /// `shown(fromSource:)` with the clip's own crop, turns and flips.
    static func shown(fromSource point: CGPoint, of clip: Clip) -> CGPoint {
        shown(fromSource: point, crop: clip.crop, rotationSteps: clip.rotationSteps, flipH: clip.flipH, flipV: clip.flipV)
    }

    static func isInside(_ point: CGPoint) -> Bool {
        point.x >= 0 && point.x <= 1 && point.y >= 0 && point.y <= 1
    }

    /// Times to sample a clip's source for analysis: about `rate` a second from `start` for `duration`
    /// seconds, at most `maximumSamples` (long clips are sampled less often), stopping just short of the
    /// end so the last frame can still be read.
    static func sampleTimes(start: Double, duration: Double, rate: Double = 5, maximumSamples: Int = 600) -> [Double] {
        let end = max(start, start + duration - 0.05)
        guard end - start > 0.001, rate > 0 else { return [start] }
        let count = min(max(2, maximumSamples), max(2, Int(((end - start) * rate).rounded(.up)) + 1))
        let step = (end - start) / Double(count - 1)
        return (0 ..< count).map { start + Double($0) * step }
    }
}
