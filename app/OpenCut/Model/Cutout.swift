import CoreGraphics
import Foundation

/// What "Remover fundo" keeps: people (person segmentation, the behaviour since feature 019) or any
/// foreground object (foreground instance masks).
enum CutoutSubject: String, Codable, Sendable, CaseIterable {
    case people, object
}

/// A point that picks an object to keep, in the clip's upright source picture (0...1, top-left origin),
/// so it stays on the same spot when the crop, turns or flips change.
struct CutoutPoint: Codable, Sendable, Hashable {
    var x: Double = 0.5
    var y: Double = 0.5
}

extension CutoutPoint {
    init(_ point: CGPoint) {
        self.init(x: Double(point.x), y: Double(point.y))
    }

    var point: CGPoint { CGPoint(x: x, y: y) }

    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(CutoutPoint.self)
        self.init()
        try f.fill(&self, \.x, "x")
        try f.fill(&self, \.y, "y")
    }
}

extension Clip {
    /// Whether the clip cuts out foreground objects (not only people).
    var cutsOutObjects: Bool { removeBackground && cutoutSubject == .object }
}

/// The instance labels of one frame: 0 is the background, 1...n are the objects Vision found. Row 0 is
/// the top of the picture.
struct LabelMap: Sendable, Equatable {
    var width: Int
    var height: Int
    var labels: [UInt8]

    var isValid: Bool { width > 0 && height > 0 && labels.count == width * height }

    /// The label under a point (0...1, top-left origin); 0 when the map is empty.
    func label(at point: CGPoint) -> UInt8 {
        guard isValid else { return 0 }
        let x = min(width - 1, max(0, Int(Double(point.x) * Double(width))))
        let y = min(height - 1, max(0, Int(Double(point.y) * Double(height))))
        return labels[y * width + x]
    }

    /// The centre of every object, sorted by label (0...1, top-left origin).
    func centroids() -> [(label: UInt8, x: Double, y: Double)] {
        guard isValid else { return [] }
        var sums: [UInt8: (x: Double, y: Double, count: Double)] = [:]
        for row in 0 ..< height {
            for column in 0 ..< width {
                let label = labels[row * width + column]
                guard label != 0 else { continue }
                let sum = sums[label] ?? (x: 0, y: 0, count: 0)
                sums[label] = (x: sum.x + Double(column) + 0.5, y: sum.y + Double(row) + 0.5, count: sum.count + 1)
            }
        }
        return sums.keys.sorted().compactMap { label -> (label: UInt8, x: Double, y: Double)? in
            guard let sum = sums[label], sum.count > 0 else { return nil }
            return (label: label, x: sum.x / sum.count / Double(width), y: sum.y / sum.count / Double(height))
        }
    }
}

/// The object cutout's pure parts: which objects a set of picks keeps, and how taps change the picks.
enum Cutout {
    /// A tap closer than this (a fraction of the picture) to an existing pick removes it.
    static let toggleDistance = 0.06

    /// Adds a pick, or removes the one the tap lands next to.
    static func toggling(_ point: CutoutPoint, in picks: [CutoutPoint]) -> [CutoutPoint] {
        if let index = picks.firstIndex(where: { hypot($0.x - point.x, $0.y - point.y) < toggleDistance }) {
            var result = picks
            result.remove(at: index)
            return result
        }
        return picks + [point]
    }

    /// The clip's picks in the shown picture (after crop, turns and flips); picks the crop hides are left out.
    static func shownPicks(of clip: Clip) -> [CGPoint] {
        (clip.cutoutPicks ?? []).map { PictureMapping.shown(fromSource: $0.point, of: clip) }.filter(PictureMapping.isInside)
    }

    /// The objects to keep for `picks` (shown picture, 0...1, top-left origin): the object under each pick,
    /// or, when a pick falls on the background (the object moved), the object whose centre is nearest.
    /// Empty when the frame has no object.
    static func instances(in map: LabelMap, picks: [CGPoint]) -> IndexSet {
        var chosen = IndexSet()
        var centres: [(label: UInt8, x: Double, y: Double)]?
        for pick in picks {
            let label = map.label(at: pick)
            if label != 0 {
                chosen.insert(Int(label))
                continue
            }
            if centres == nil { centres = map.centroids() }
            let nearest = (centres ?? []).min { a, b in
                hypot(a.x - Double(pick.x), a.y - Double(pick.y)) < hypot(b.x - Double(pick.x), b.y - Double(pick.y))
            }
            if let nearest { chosen.insert(Int(nearest.label)) }
        }
        return chosen
    }
}
