import Observation
import SwiftUI

/// Keeps the room on screen's content between changes. A room's facts take from a few to hundreds of milliseconds to
/// load, on the main thread, and the shell's body runs many times during one change; loading once per real change is
/// what lets a room arrive without a stop.
///
/// The content is loaded again when the model's revision, the scheme or the minute moves, when anything observable the
/// load read changes (a session's rest, the weather), when a tap is answered inside the room, and on every visit.
///
/// The room in front on Home's wheel is loaded while Home rests (`prepare`), so opening it starts at once. That load
/// counts as the visit's own only when nothing has changed since: the same rules, and no touch on Home but the tap that
/// opens the room, as his taps there also change settings no one can watch.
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
    /// The room made ready on Home, and how many touches Home had felt by then.
    @ObservationIgnored private var ready: (room: String, touches: Int, entry: Entry)?
    /// What was last made ready, kept when it goes stale, so resting never loads in a loop.
    @ObservationIgnored private var tried: (room: String, touches: Int, stamp: Stamp, count: Int, isStale: Bool)?

    /// The most loads between two touches: one, one for each of the next minutes, and one for each time something it
    /// read moved (the forecast coming in just after the start).
    static let mostTries = 5

    /// `touches`: how many Home has felt, the one that opened this room included.
    func content(_ room: String, stamp: Stamp, touches: Int = 0,
                 load: () -> any RoomContent) -> any RoomContent
    {
        if let entry = entries[room], entry.stamp == stamp {
            return entry.content
        }
        let made = ready
        ready = nil
        if let made, made.room == room, made.entry.stamp == stamp, touches <= made.touches + 1 {
            entries[room] = made.entry
            return made.entry.content
        }
        let entry = entry(room, stamp: stamp, load: load)
        entries[room] = entry
        return entry.content
    }

    /// Home rests with this room in front: loads it, once for each change.
    func prepare(_ room: String, stamp: Stamp, touches: Int, load: () -> any RoomContent) {
        var count = 0
        if let tried, tried.room == room, tried.touches == touches {
            guard tried.stamp != stamp || tried.isStale, tried.count < Self.mostTries else { return }
            count = tried.count
        }
        tried = (room, touches, stamp, count + 1, false)
        ready = (room, touches, entry(room, stamp: stamp, load: load))
    }

    /// Something no one can watch may have moved (he was in another app): what is ready is let go.
    func dropReady() {
        (ready, tried) = (nil, nil)
    }

    private func entry(_ room: String, stamp: Stamp, load: () -> any RoomContent) -> Entry {
        token += 1
        let mine = token
        let content = withObservationTracking(load) { [weak self] in
            Task { @MainActor in self?.expire(room, token: mine) }
        }
        return Entry(stamp: stamp, token: mine, content: content)
    }

    /// Drops one room's content and draws again.
    func invalidate(_ room: String) {
        guard entries.removeValue(forKey: room) != nil else { return }
        tick += 1
    }

    /// Drops every room's content, for the next visit to load. Nothing draws again for it.
    func clear() {
        entries = [:]
        dropReady()
    }

    /// A change to something an earlier load read; a newer load has already seen it.
    private func expire(_ room: String, token: Int) {
        if ready?.entry.token == token {
            ready = nil
            // It used to stay unready until the next minute.
            tried?.isStale = true
        }
        guard entries[room]?.token == token else { return }
        invalidate(room)
    }
}
