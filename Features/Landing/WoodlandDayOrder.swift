import Foundation

/// Where each tree stands today. Set once a day from how things stood when the day began, so nothing he does (water,
/// Undo, Pause, care) moves a tree. A tree planted later takes the next free place at the back; one removed leaves its
/// place empty until the next day.
struct WoodlandDayOrder: Codable, Equatable {
    var day: Date
    /// How many places the day began with.
    var base: Int
    /// The trees by place, at most `WoodlandLayout.capacity`.
    var ids: [UUID]
    /// Every tree seen today, so one past the twelfth isn't taken for a new one.
    var known: Set<UUID>

    static func next(kept: WoodlandDayOrder?, trees: [WoodlandTree], day: Date) -> WoodlandDayOrder {
        let capacity = WoodlandLayout.capacity
        // A wood whose trees are all strangers (reseeded) starts over too.
        guard var order = kept, order.day == day, trees.contains(where: { order.known.contains($0.id) }) else {
            let ids = trees.sorted(by: morning).prefix(capacity).map(\.id)
            return WoodlandDayOrder(day: day, base: ids.count, ids: ids, known: Set(trees.map(\.id)))
        }
        for tree in trees where !order.known.contains(tree.id) {
            order.known.insert(tree.id)
            if order.ids.count < capacity {
                order.ids.append(tree.id)
            } else {
                order.ids[capacity - 1] = tree.id
            }
        }
        return order
    }

    /// Today's and the ones needing care stand in front, then the oldest, all as they were before today's runs.
    private static func morning(_ lhs: WoodlandTree, _ rhs: WoodlandTree) -> Bool {
        func rank(_ tree: WoodlandTree) -> Int {
            if tree.dueToday {
                return 0
            }
            var marks = tree.marks
            if tree.doneToday, marks.last == .kept {
                marks[marks.count - 1] = .open
            }
            let health = WoodlandHealth(marks: marks)
            return health.isWithering || health.isBare ? 1 : 2
        }
        func days(_ tree: WoodlandTree) -> Int {
            tree.days - (tree.doneToday ? 1 : 0)
        }
        let left = rank(lhs), right = rank(rhs)
        if left != right {
            return left < right
        }
        return days(lhs) != days(rhs) ? days(lhs) > days(rhs) : lhs.id.uuidString < rhs.id.uuidString
    }

    /// The trees in their places, each told its spot and colour family.
    func stand(_ trees: [WoodlandTree]) -> [WoodlandTree] {
        let spots = WoodlandLayout.spots(base: base)
        let families = WoodlandLayout.families(for: spots)
        let byID = Dictionary(trees.map { ($0.id, $0) }) { first, _ in first }
        return ids.enumerated().compactMap { index, id in
            guard spots.indices.contains(index), var tree = byID[id] else { return nil }
            tree.spot = spots[index]
            tree.family = families[index]
            return tree
        }
    }

    private static let key = "routines.woodland.dayOrder"

    static func load(_ defaults: UserDefaults) -> WoodlandDayOrder? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(WoodlandDayOrder.self, from: $0) }
    }

    func save(_ defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }
}
