import CoreGraphics
import Foundation

/// Hit testing on the preview picture, pure so it can be unit-tested.
enum PreviewHit {
    /// Whether `point` is inside a rectangle of `size` centred on `center` and turned by `degrees`,
    /// grown by `slop` points on every side (a finger is not a pixel).
    static func contains(_ point: CGPoint, center: CGPoint, size: CGSize, degrees: Double, slop: CGFloat = 12) -> Bool {
        let radians = -degrees * .pi / 180
        let dx = point.x - center.x
        let dy = point.y - center.y
        let x = dx * cos(radians) - dy * sin(radians)
        let y = dx * sin(radians) + dy * cos(radians)
        return abs(x) <= size.width / 2 + slop && abs(y) <= size.height / 2 + slop
    }

    /// Picks what a tap selects among the items under the finger, ordered front to back.
    /// - The selected item stays selected when it is among them (a tap on it must not drop it).
    /// - A repeated tap in the same place moves to the next item behind, wrapping around, so items
    ///   hidden under others can be reached.
    /// - Otherwise the front item wins.
    static func pick<ID: Equatable>(among hits: [ID], current: ID?, repeated: Bool) -> ID? {
        guard !hits.isEmpty else { return nil }
        guard let current, let index = hits.firstIndex(of: current) else { return hits[0] }
        return repeated ? hits[(index + 1) % hits.count] : current
    }
}
