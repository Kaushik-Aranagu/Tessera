import Observation
import SwiftUI

/// Keeps the room on screen's content between changes. A room's facts take from a few to hundreds of milliseconds to
/// load, on the main thread, and the shell's body runs many times during one change; loading once per real change is
/// what lets a room arrive without a stop.
///
/// The content is loaded again when the model's revision, the scheme or the minute moves, when anything observable the
/// load read changes (a session's rest, the weather), when a tap is answered inside the room, and on every visit.
@MainActor
@Observable
final class RoomContentCache {
    struct Stamp: Equatable {
        var revision: Int
        var dark: Bool
        var minute: Int
    }

    private struct Entry {
        let stamp: Stamp
        let token: Int
        let content: any RoomContent
    }

    /// Read by the shell's body, so a change the load depended on draws again.
    private(set) var tick = 0
    @ObservationIgnored private var entries: [String: Entry] = [:]
    @ObservationIgnored private var token = 0

    func content(_ room: String, stamp: Stamp, load: () -> any RoomContent) -> any RoomContent {
        if let entry = entries[room], entry.stamp == stamp {
            return entry.content
        }
        token += 1
        let mine = token
        let content = withObservationTracking(load) { [weak self] in
            Task { @MainActor in self?.expire(room, token: mine) }
        }
        entries[room] = Entry(stamp: stamp, token: mine, content: content)
        return content
    }

    /// Drops one room's content and draws again.
    func invalidate(_ room: String) {
        guard entries.removeValue(forKey: room) != nil else { return }
        tick += 1
    }

    /// Drops every room's content, for the next visit to load. Nothing draws again for it.
    func clear() {
        entries = [:]
    }

    /// A change to something an earlier load read; a newer load has already seen it.
    private func expire(_ room: String, token: Int) {
        guard entries[room]?.token == token else { return }
        invalidate(room)
    }
}
