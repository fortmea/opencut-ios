import Foundation

/// Timeline markers: named-less flags on the ruler the user jumps between.
extension Project {
    static let markerTolerance = 0.15

    var sortedMarkers: [Double] { (markers ?? []).sorted() }

    /// Adds a marker at `time`, or removes the one already there. Returns true when one was added.
    @discardableResult
    mutating func toggleMarker(at time: Double) -> Bool {
        var list = markers ?? []
        if let index = list.firstIndex(where: { abs($0 - time) < Self.markerTolerance }) {
            list.remove(at: index)
            markers = list.isEmpty ? nil : list
            pruneMarkerLabels()
            return false
        }
        list.append(max(0, time))
        markers = list.sorted()
        return true
    }

    func hasMarker(near time: Double) -> Bool {
        (markers ?? []).contains { abs($0 - time) < Self.markerTolerance }
    }

    /// The closest marker after (or before) `time`, ignoring the one the playhead is on.
    func marker(after time: Double) -> Double? { sortedMarkers.first { $0 > time + Self.markerTolerance } }
    func marker(before time: Double) -> Double? { sortedMarkers.last { $0 < time - Self.markerTolerance } }
}
