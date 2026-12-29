import Foundation

/// The rooms he made by saying what to keep track of (sheet 395's rows): each one with a kind of his own, in the order
/// he made them. Home's dial shows at most five; the empty Chart room holds all of them.
@MainActor
public struct MadeRooms {
    public struct Room: Equatable, Sendable, Identifiable {
        public let id: UUID
        /// The name `RoomBook` finds it by, and the title it shows.
        public let name: String
        public let title: String
        /// A color role from `RoomKit.colorRoles`.
        public let color: String
        /// Its one live fact ("2 cups today").
        public let fact: String
        public let made: Date
        /// The last time he opened it; when he made it, until then.
        public let opened: Date
        /// It keeps money or something about his body: in the Chart room's dial, never on Home.
        public let isPrivate: Bool
    }

    public nonisolated static let onHome = 5

    /// Every one that is up, in the order made.
    public let all: [Room]

    /// `opened` is when he last opened each, by room id (kept on the phone, never in the store's history).
    public init(bind: RoomBind, opened: [UUID: Date] = [:]) {
        let book = RoomBook(store: bind.store, classes: bind.classes)
        all = book.rooms().filter { $0.title.caseInsensitiveCompare(StartTracking.chartRoom) != .orderedSame }
            .map { room in
                let document = book.document(of: room)
                let shown = document.part("title")?.text("text") ?? room.title
                return Room(id: room.id, name: room.title, title: shown, color: document.color,
                            fact: TrackedReading.read(document, bind: bind)?.fact ?? "", made: room.createdAt,
                            opened: opened[room.id] ?? room.createdAt,
                            isPrivate: PrivateKinds.isPrivate(document, in: bind.store))
            }
            .sorted { ($0.made, $0.id.uuidString) < ($1.made, $1.id.uuidString) }
    }

    /// The rows Home's dial shows after Purse: the five he opened last, still in the order made, so none moves.
    /// Never a private one.
    public var home: [Room] {
        let shown = all.filter { !$0.isPrivate }
        guard shown.count > Self.onHome else { return shown }
        let kept = Set(recent.filter { !$0.isPrivate }.prefix(Self.onHome).map(\.id))
        return shown.filter { kept.contains($0.id) }
    }

    /// The Chart room's own dial: last opened first.
    public var recent: [Room] {
        all.sorted { ($0.opened, $0.made) > ($1.opened, $1.made) }
    }

    /// The one he names ("open coffee"): its title or name, a plural or "the" and "my" included. Nil when none or two fit.
    public func named(_ said: String) -> Room? {
        func key(_ text: String) -> String {
            var words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            while let first = words.first, ["the", "my", "a"].contains(first), words.count > 1 {
                words.removeFirst()
            }
            if words.count > 1, words.last == "room" {
                words.removeLast()
            }
            return words.map(TrackedKind.singular).joined(separator: " ")
        }
        let asked = key(said)
        guard !asked.isEmpty else { return nil }
        let hits = all.filter { key($0.title) == asked || key($0.name) == asked }
        return hits.count == 1 ? hits[0] : nil
    }
}
