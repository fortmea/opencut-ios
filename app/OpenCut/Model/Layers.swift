import Foundation

/// Overlay layers. A layer is a row on the timeline; higher layers draw on top. Items of one
/// layer never overlap in time. Projects saved before layers existed have no layer numbers: their
/// layout (media rows, then text rows above) is derived until the first layer edit.
extension Project {
    /// The layer of every overlay.
    func overlayLayers() -> [UUID: Int] {
        if overlays.allSatisfy({ $0.layer == nil }) {
            let lanes = Timeline.overlayLanes(overlays)
            let mediaRows = (lanes.media.values.max() ?? -1) + 1
            var result: [UUID: Int] = [:]
            for item in overlays {
                result[item.id] = item.clip != nil ? (lanes.media[item.id] ?? 0) : mediaRows + (lanes.text[item.id] ?? 0)
            }
            return result
        }
        return overlays.reduce(into: [:]) { $0[$1.id] = $1.layer ?? 0 }
    }

    /// Overlays by row, the top (front) row first; each row ordered by start.
    func overlayRows() -> [[OverlayItem]] {
        let layers = overlayLayers()
        let values = Set(layers.values).sorted(by: >)
        return values.map { value in
            overlays.filter { layers[$0.id] == value }.sorted { $0.start < $1.start }
        }
    }

    /// Draw order of overlays: back to front.
    func overlaysBackToFront() -> [OverlayItem] {
        let layers = overlayLayers()
        return overlays.enumerated()
            .sorted { (layers[$0.element.id] ?? 0, $0.element.start, $0.offset) < (layers[$1.element.id] ?? 0, $1.element.start, $1.offset) }
            .map(\.element)
    }

    /// Gives every overlay an explicit layer.
    mutating func materializeLayers() {
        guard overlays.contains(where: { $0.layer == nil }) else { return }
        if overlays.allSatisfy({ $0.layer == nil }) {
            let layers = overlayLayers()
            for index in overlays.indices { overlays[index].layer = layers[overlays[index].id] }
            return
        }
        for index in overlays.indices where overlays[index].layer == nil {
            overlays[index].layer = topFreeLayer(start: overlays[index].start, end: overlays[index].end, excluding: overlays[index].id)
        }
    }

    /// The highest layer with nothing in `start..<end`; a new layer above all when none is free.
    func topFreeLayer(start: Double, end: Double, excluding id: UUID?) -> Int {
        let others = overlays.filter { $0.id != id && $0.layer != nil }
        let layers = Set(others.compactMap(\.layer)).sorted(by: >)
        for layer in layers where !others.contains(where: { $0.layer == layer && $0.start < end - 1e-9 && start < $0.end - 1e-9 }) {
            return layer
        }
        return (layers.first ?? -1) + 1
    }

    /// Keeps the layer rule: when two items of a layer overlap in time, the later one moves to a new
    /// layer right above. Projects without layer numbers are left alone.
    mutating func normalizeOverlayLayers() {
        if overlays.allSatisfy({ $0.layer == nil }) { return }
        materializeLayers()
        var guardCount = 0
        outer: while guardCount < overlays.count * overlays.count + 1 {
            guardCount += 1
            let layers = Set(overlays.compactMap(\.layer)).sorted()
            for layer in layers {
                let items = overlays.filter { $0.layer == layer }.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
                for (a, b) in zip(items, items.dropFirst()) where b.start < a.end - 1e-9 {
                    putAbove(layer: layer, item: b.id)
                    continue outer
                }
            }
            return
        }
    }

    /// Moves an item into a new layer directly above `layer`, shifting the layers above it up.
    private mutating func putAbove(layer: Int, item id: UUID) {
        for index in overlays.indices where (overlays[index].layer ?? 0) > layer { overlays[index].layer = (overlays[index].layer ?? 0) + 1 }
        if let index = overlayIndex(id) { overlays[index].layer = layer + 1 }
    }

    /// Moves an overlay `rows` rows up (negative: down). Past the top or bottom it gets a new layer;
    /// into a row where it would overlap, it gets a new layer just above (moving up) or below (moving down) that row.
    mutating func moveOverlayLayer(_ id: UUID, by rows: Int) {
        guard let index = overlayIndex(id), rows != 0 else { return }
        materializeLayers()
        let layers = Set(overlays.compactMap(\.layer)).sorted()
        guard let current = overlays[index].layer, let position = layers.firstIndex(of: current) else { return }
        let aloneInLayer = overlays.filter { $0.layer == current }.count == 1
        let target = position + rows
        if target >= layers.count {
            if aloneInLayer, position == layers.count - 1 { return }
            overlays[index].layer = layers[layers.count - 1] + 1
        } else if target < 0 {
            if aloneInLayer, position == 0 { return }
            overlays[index].layer = layers[0] - 1
        } else {
            let destination = layers[target]
            if destination == current { return }
            let item = overlays[index]
            let blocked = overlays.contains {
                $0.id != id && $0.layer == destination && $0.start < item.end - 1e-9 && item.start < $0.end - 1e-9
            }
            if !blocked {
                overlays[index].layer = destination
            } else if rows > 0 {
                putAbove(layer: destination, item: id)
            } else {
                // Down into an occupied row: a new layer just below it.
                for other in overlays.indices where (overlays[other].layer ?? 0) >= destination { overlays[other].layer = (overlays[other].layer ?? 0) + 1 }
                overlays[index].layer = destination
            }
        }
    }
}
