import SwiftUI
import TesseraCore

/// When he last opened each thing he made, by room id: kept on this iPhone, never in the store's history.
enum MadeRoomsOpened {
    static let key = "chartRoom.opened"

    static func all(_ defaults: UserDefaults = .standard) -> [UUID: Date] {
        let raw = defaults.dictionary(forKey: key) as? [String: Double] ?? [:]
        return raw.reduce(into: [:]) { out, entry in
            if let id = UUID(uuidString: entry.key) {
                out[id] = Date(timeIntervalSince1970: entry.value)
            }
        }
    }

    static func mark(_ id: UUID, at date: Date = .now, _ defaults: UserDefaults = .standard) {
        var raw = defaults.dictionary(forKey: key) as? [String: Double] ?? [:]
        raw[id.uuidString] = date.timeIntervalSince1970
        defaults.set(raw, forKey: key)
    }
}

extension MadeRooms {
    /// Everything he made in this store. Home's dial shows `home` after Purse; `home[n].id` opens with
    /// `openMadeRoom` in the environment.
    init(engine: ActionEngine, opened: [UUID: Date] = MadeRoomsOpened.all()) {
        var bind = RoomBind(store: engine.store, classes: engine.classes)
        bind.now = { AppClock.now }
        self.init(bind: bind, opened: opened)
    }
}

extension MadeRooms.Room {
    var accent: Color {
        ChartRoomSummary.color(color)
    }

    /// The shell's id for its room.
    var route: String {
        Self.route(id)
    }

    static let prefix = DocumentRoom.room + ":"

    static func route(_ id: UUID) -> String {
        prefix + id.uuidString
    }

    static func id(of route: String) -> UUID? {
        route.hasPrefix(prefix) ? UUID(uuidString: String(route.dropFirst(prefix.count))) : nil
    }
}

extension EnvironmentValues {
    /// Opens the room of a thing he made, by `MadeRooms.Room.id`; false when it isn't up.
    @Entry var openMadeRoom: @MainActor (UUID) -> Bool = { _ in false }
}

/// The drivers of the rooms he made, one each, made the first time a room is opened. A class, so the shell can ask for
/// one while it draws.
@MainActor
final class MadeRoomDrivers {
    private var drivers: [String: ChartRoomDriver] = [:]

    func driver(_ route: String, in model: AppModel) -> ChartRoomDriver? {
        guard let id = MadeRooms.Room.id(of: route) else { return nil }
        if let driver = drivers[route] {
            return driver
        }
        guard let room = MadeRooms(engine: model.engine).all.first(where: { $0.id == id }) else { return nil }
        let driver = ChartRoomDriver(route: route, named: room.name)
        drivers[route] = driver
        return driver
    }
}

/// "Open coffee", from any screen.
enum OpenByName {
    /// What he asks to open, or nil when the sentence isn't that.
    static func asked(_ phrase: String) -> String? {
        let words = phrase.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        for start in ["open ", "show me ", "show ", "go to ", "take me to "] where words.lowercased().hasPrefix(start) {
            let rest = words.dropFirst(start.count).trimmingCharacters(in: .whitespaces)
            return rest.isEmpty ? nil : rest
        }
        return nil
    }
}
