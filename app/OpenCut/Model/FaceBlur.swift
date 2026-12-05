import CoreGraphics
import Foundation

/// How a hidden face looks.
enum FaceBlurStyle: String, Codable, Sendable, CaseIterable {
    case blur, pixelate
}

/// A rectangle in the clip's upright source picture, 0...1, top-left origin.
struct FaceRect: Codable, Sendable, Hashable {
    var x: Double = 0
    var y: Double = 0
    var width: Double = 0
    var height: Double = 0
}

/// Where a face was at a time in the source file (seconds), so speed changes and trims keep it in place.
struct FaceSample: Codable, Sendable, Hashable {
    var time: Double = 0
    var rect = FaceRect()
}

/// One face followed over the clip; `isOn` turns its blur on or off.
struct FaceTrack: Codable, Sendable, Hashable, Identifiable {
    var id = UUID()
    var isOn = true
    /// Sorted by time.
    var samples: [FaceSample] = []
}

/// Faces of a clip hidden by a blur or pixels that follow them.
struct FaceBlur: Codable, Sendable, Hashable {
    var style: FaceBlurStyle = .blur
    /// 0...1: how strong the blur or how big the pixels are, relative to the face.
    var strength: Double = 0.6
    var faces: [FaceTrack] = []
}

extension FaceRect {
    init(_ rect: CGRect) {
        self.init(x: Double(rect.minX), y: Double(rect.minY), width: Double(rect.width), height: Double(rect.height))
    }

    var midX: Double { x + width / 2 }
    var midY: Double { y + height / 2 }
    var area: Double { max(0, width) * max(0, height) }

    func interpolated(to other: FaceRect, _ t: Double) -> FaceRect {
        FaceRect(x: Motion.lerp(x, other.x, t), y: Motion.lerp(y, other.y, t),
                 width: Motion.lerp(width, other.width, t), height: Motion.lerp(height, other.height, t))
    }
}

extension FaceTrack {
    /// The face's rectangle at a time in the source file: interpolated between samples, held for `edge`
    /// seconds past the first and last sample, and nil where the face was missing for longer than
    /// `maximumGap` (outside `edge` of the samples around the gap).
    func rect(at time: Double, maximumGap: Double = FaceTracking.maximumGap, edge: Double = FaceTracking.edge) -> FaceRect? {
        guard let first = samples.first, let last = samples.last else { return nil }
        if time < first.time - edge || time > last.time + edge { return nil }
        if time <= first.time { return first.rect }
        if time >= last.time { return last.rect }
        var low = 0
        var high = samples.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if samples[middle].time <= time { low = middle } else { high = middle }
        }
        let a = samples[low]
        let b = samples[high]
        let span = b.time - a.time
        if span > maximumGap {
            if time - a.time <= edge { return a.rect }
            if b.time - time <= edge { return b.rect }
            return nil
        }
        return a.rect.interpolated(to: b.rect, span > 0 ? (time - a.time) / span : 0)
    }

    /// Source time of the face's first sample.
    var firstTime: Double? { samples.first?.time }
}

/// Faces found in samples of a clip, joined into tracks. Pure; the Vision part is `VisionDetectors.faces`.
enum FaceTracking {
    /// Seconds a face may go undetected and still continue the same track.
    static let maximumGap = 1.0
    /// Seconds a face stays covered before its first and after its last sample.
    static let edge = 0.3
    /// Overlap (intersection over union) that counts as the same face in the next sample.
    static let minimumOverlap = 0.1

    static func overlap(_ a: FaceRect, _ b: FaceRect) -> Double {
        let left = max(a.x, b.x)
        let right = min(a.x + a.width, b.x + b.width)
        let top = max(a.y, b.y)
        let bottom = min(a.y + a.height, b.y + b.height)
        guard right > left, bottom > top else { return 0 }
        let intersection = (right - left) * (bottom - top)
        let union = a.area + b.area - intersection
        return union > 0 ? intersection / union : 0
    }

    /// How well a detection continues a track whose last rectangle is `last`: the overlap when it is
    /// enough; for fast moves without overlap, a small score (always below any overlap match) when the
    /// centres are close and the sizes similar; 0 for no match.
    static func matchScore(_ last: FaceRect, _ next: FaceRect) -> Double {
        let shared = overlap(last, next)
        if shared >= minimumOverlap { return shared }
        let distance = hypot(last.midX - next.midX, last.midY - next.midY)
        let size = max(last.width, last.height, next.width, next.height)
        let ratio = min(last.area, next.area) / max(last.area, next.area, 1e-9)
        guard size > 0, distance < size, ratio > 0.4 else { return 0 }
        return minimumOverlap * 0.5 * (1 - distance / size)
    }

    /// Joins the faces of each sample (`time` in the source, rectangles top-left) into tracks: each face
    /// continues the track it matches best (greedy, best scores first), the others start new tracks.
    /// Tracks with fewer than `minimumSamples` samples (stray detections) are dropped.
    static func associate(_ frames: [(time: Double, rects: [FaceRect])], minimumSamples: Int = 2) -> [FaceTrack] {
        var tracks: [FaceTrack] = []
        for frame in frames.sorted(by: { $0.time < $1.time }) {
            var pairs: [(track: Int, rect: Int, score: Double)] = []
            for (trackIndex, track) in tracks.enumerated() {
                guard let last = track.samples.last, frame.time - last.time <= maximumGap else { continue }
                for (rectIndex, rect) in frame.rects.enumerated() {
                    let score = matchScore(last.rect, rect)
                    if score > 0 { pairs.append((track: trackIndex, rect: rectIndex, score: score)) }
                }
            }
            pairs.sort { $0.score > $1.score }
            var usedTracks = Set<Int>()
            var usedRects = Set<Int>()
            for pair in pairs where !usedTracks.contains(pair.track) && !usedRects.contains(pair.rect) {
                tracks[pair.track].samples.append(FaceSample(time: frame.time, rect: frame.rects[pair.rect]))
                usedTracks.insert(pair.track)
                usedRects.insert(pair.rect)
            }
            for (rectIndex, rect) in frame.rects.enumerated() where !usedRects.contains(rectIndex) {
                tracks.append(FaceTrack(samples: [FaceSample(time: frame.time, rect: rect)]))
            }
        }
        return tracks.filter { $0.samples.count >= minimumSamples }
    }
}

/// Where a face's blur goes in a picture, and how strong it is. Pure.
enum FaceBlurGeometry {
    /// The hidden area is the face grown by this fraction of its size on every side (hair, chin, ears).
    static let padding = 0.25

    /// The area to hide in a picture whose Core Image extent is `extent` (bottom-left origin); empty when
    /// the face is outside the picture.
    static func region(of rect: FaceRect, in extent: CGRect, padding: Double = FaceBlurGeometry.padding) -> CGRect {
        let width = Double(extent.width)
        let height = Double(extent.height)
        let grownWidth = rect.width * (1 + 2 * padding)
        let grownHeight = rect.height * (1 + 2 * padding)
        let left = rect.x - rect.width * padding
        let top = rect.y - rect.height * padding
        let region = CGRect(x: Double(extent.minX) + left * width,
                            y: Double(extent.minY) + (1 - top - grownHeight) * height,
                            width: grownWidth * width,
                            height: grownHeight * height)
        let clipped = region.intersection(extent)
        return clipped.isNull ? .zero : clipped
    }

    /// Gaussian blur radius in pixels for a hidden area whose short side is `size` pixels.
    static func blurRadius(size: Double, strength: Double) -> Double {
        max(1, size * (0.04 + 0.16 * Motion.clamp(strength)))
    }

    /// Side of the pixel blocks in pixels for a hidden area whose short side is `size` pixels.
    static func pixelSize(size: Double, strength: Double) -> Double {
        max(2, size * (0.06 + 0.19 * Motion.clamp(strength)))
    }
}

// MARK: - Lenient decoding (see LenientDecoding.swift)

extension FaceRect {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(FaceRect.self)
        self.init()
        try f.fill(&self, \.x, "x")
        try f.fill(&self, \.y, "y")
        try f.fill(&self, \.width, "width")
        try f.fill(&self, \.height, "height")
    }
}

extension FaceSample {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(FaceSample.self)
        self.init()
        try f.fill(&self, \.time, "time")
        try f.fill(&self, \.rect, "rect")
    }
}

extension FaceTrack {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(FaceTrack.self)
        self.init()
        try f.fill(&self, \.id, "id")
        try f.fill(&self, \.isOn, "isOn")
        try f.fill(&self, \.samples, "samples")
    }
}

extension FaceBlur {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(FaceBlur.self)
        self.init()
        try f.fill(&self, \.style, "style")
        try f.fill(&self, \.strength, "strength")
        try f.fill(&self, \.faces, "faces")
    }
}
