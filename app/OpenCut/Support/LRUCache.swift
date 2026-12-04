import Foundation

/// A cache that forgets the least recently used entries once the total cost passes `maxCost`.
/// The entry just inserted is always kept, even when it alone is above the cap.
struct LRUCache<Key: Hashable, Value> {
    private struct Entry {
        var value: Value
        var cost: Int
        var tick: Int
    }

    let maxCost: Int
    private var storage: [Key: Entry] = [:]
    private var tick = 0
    private(set) var totalCost = 0

    init(maxCost: Int) {
        self.maxCost = maxCost
    }

    var count: Int { storage.count }

    func contains(_ key: Key) -> Bool { storage[key] != nil }

    /// The value for `key`, marking it as just used.
    mutating func value(for key: Key) -> Value? {
        guard var entry = storage[key] else { return nil }
        tick += 1
        entry.tick = tick
        storage[key] = entry
        return entry.value
    }

    mutating func insert(_ value: Value, cost: Int, for key: Key) {
        if let old = storage[key] { totalCost -= old.cost }
        tick += 1
        let cost = max(0, cost)
        storage[key] = Entry(value: value, cost: cost, tick: tick)
        totalCost += cost
        while totalCost > maxCost, storage.count > 1 {
            guard let oldest = storage.min(by: { $0.value.tick < $1.value.tick }), oldest.key != key else { break }
            totalCost -= oldest.value.cost
            storage[oldest.key] = nil
        }
    }

    mutating func removeAll() {
        storage.removeAll()
        totalCost = 0
    }
}
