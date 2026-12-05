import CoreGraphics
import Foundation

/// What the analysis saw in one frame of a clip: faces and the most eye-catching area, normalised to the
/// upright source picture with the origin at the top left. `time` is in seconds of the source file.
struct ReframeSample: Sendable, Equatable {
    var time: Double
    var faces: [CGRect] = []
    var salient: CGRect?
}

/// Auto reframe: turns what the analysis saw into position and scale keyframes that fill the canvas and
/// follow the subject. Pure; the Vision part is `VisionDetectors.reframe`.
enum Reframe {
    /// Analysis samples per second.
    static let rate = 5.0
    /// Seconds on each side of a sample that its smoothed position averages over.
    static let smoothingSeconds = 0.6
    /// Largest difference in position (a fraction of the canvas) a dropped keyframe may make.
    static let tolerance = 0.004

    /// Whether the clip's picture shape differs from the canvas, so filling it means cropping.
    static func needsReframe(fitWidth: Double, fitHeight: Double) -> Bool {
        abs(fitWidth - 1) > 0.02 || abs(fitHeight - 1) > 0.02
    }

    /// The point to keep in view: the faces' centre (bigger faces weigh more), else the centre of the
    /// eye-catching area, else nil.
    static func target(of sample: ReframeSample) -> CGPoint? {
        if !sample.faces.isEmpty {
            var total = 0.0
            var x = 0.0
            var y = 0.0
            for face in sample.faces {
                let weight = max(1e-6, Double(face.width * face.height))
                total += weight
                x += Double(face.midX) * weight
                y += Double(face.midY) * weight
            }
            return CGPoint(x: x / total, y: y / total)
        }
        if let salient = sample.salient { return CGPoint(x: salient.midX, y: salient.midY) }
        return nil
    }

    /// Fills the gaps: a sample with no target keeps the previous one (the first known one at the start);
    /// with nothing known at all, the centre.
    static func filled(_ points: [CGPoint?]) -> [CGPoint] {
        var last = points.compactMap { $0 }.first ?? CGPoint(x: 0.5, y: 0.5)
        return points.map { point in
            if let point { last = point }
            return last
        }
    }

    /// Centred moving average over `window` values on each side (as `Stabilizer.corrections` smooths the
    /// camera path); the window shrinks at the ends.
    static func smooth(_ values: [Double], window: Int) -> [Double] {
        guard window > 0, values.count > 2 else { return values }
        return values.indices.map { index in
            let from = max(0, index - window)
            let to = min(values.count - 1, index + window)
            return values[from ... to].reduce(0, +) / Double(to - from + 1)
        }
    }

    /// Drops keyframes that the straight line between their neighbours already gives (within `tolerance`
    /// of position); the first and last stay.
    static func simplify(_ frames: [Keyframe], tolerance: Double = Reframe.tolerance) -> [Keyframe] {
        guard frames.count > 2 else { return frames }
        var kept = [frames[0]]
        var anchor = 0
        var index = 2
        while index < frames.count {
            let a = frames[anchor]
            let b = frames[index]
            let span = max(1e-9, b.time - a.time)
            let straight = (anchor + 1 ..< index).allSatisfy { middle in
                let t = (frames[middle].time - a.time) / span
                return abs(Motion.lerp(a.transform.x, b.transform.x, t) - frames[middle].transform.x) <= tolerance
                    && abs(Motion.lerp(a.transform.y, b.transform.y, t) - frames[middle].transform.y) <= tolerance
            }
            if !straight {
                kept.append(frames[index - 1])
                anchor = index - 1
            }
            index += 1
        }
        kept.append(frames[frames.count - 1])
        return kept
    }

    /// Keyframes that zoom the clip to fill the canvas and keep the subject in view. Empty when no sample
    /// saw anything.
    /// - Parameters:
    ///   - samples: the analysis, in source time.
    ///   - localTime: turns a source time into seconds after the clip's start on the timeline.
    static func keyframes(samples: [ReframeSample], clip: Clip, canvasAspect: Double,
                          localTime: (Double) -> Double) -> [Keyframe] {
        let ordered = samples.sorted { $0.time < $1.time }
        let targets = ordered.map { target(of: $0) }
        guard targets.contains(where: { $0 != nil }) else { return [] }
        let points = filled(targets)
        var sampleRate = rate
        if let first = ordered.first, let last = ordered.last, last.time > first.time, ordered.count > 1 {
            sampleRate = Double(ordered.count - 1) / (last.time - first.time)
        }
        let window = max(1, Int((smoothingSeconds * sampleRate).rounded()))
        let xs = smooth(points.map { Double($0.x) }, window: window)
        let ys = smooth(points.map { Double($0.y) }, window: window)
        let fit = PictureMapping.fit(of: clip, canvasAspect: canvasAspect)
        let zoom = max(clip.transform.scale, Tracking.fillZoom(fitWidth: fit.width, fitHeight: fit.height))
        let boxes = ordered.indices.map { index -> TrackedBox in
            let shown = PictureMapping.shown(fromSource: CGPoint(x: xs[index], y: ys[index]), of: clip)
            let point = CGPoint(x: Motion.clamp(Double(shown.x)), y: Motion.clamp(Double(shown.y)))
            return TrackedBox(time: localTime(ordered[index].time), rect: CGRect(origin: point, size: .zero))
        }
        var frames = Tracking.keyframes(from: boxes, fitWidth: fit.width, fitHeight: fit.height, zoom: zoom,
                                        rotation: clip.transform.rotation, opacity: clip.opacity,
                                        smoothing: 0, minimumInterval: 0.15)
        // Straight segments between samples: eased ones would stop at every keyframe.
        for index in frames.indices { frames[index].easing = .linear }
        return simplify(frames)
    }
}
