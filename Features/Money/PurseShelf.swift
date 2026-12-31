import SwiftUI
import TesseraCore

/// The Purse's door pages and the pages behind their rows, each made the first time it is asked for and then kept: the
/// landing opens without waiting for a page nobody has opened. It reads the landing's own `MoneyPlan`, so a page and
/// the landing speak of the same moment, and it goes when the shell drops the room's facts (his data, the look or the
/// minute changed).
///
/// Asking for a page changes nothing anyone can see, so nothing draws again for it. A screen is only ever asked for on
/// the main thread.
@MainActor
final class PurseShelf {
    private let makeDoor: @MainActor (String) -> PursePages.Door?
    private let makeKinds: @MainActor () -> [String: PursePages.Kind]
    private let makeOwed: @MainActor () -> [String: PursePages.Kind]
    /// Nil inside is an answer too: there is no such door.
    private var doors: [String: PursePages.Door?] = [:]
    private lazy var kinds = makeKinds()
    private lazy var owed = makeOwed()

    init(plan: MoneyPlan, accent: Color) {
        makeDoor = { PursePages.door($0, plan: plan) }
        makeKinds = { PursePages.kindPages(plan: plan, accent: accent) }
        makeOwed = { PursePages.owedPages(plan: plan, accent: accent) }
    }

    /// Pages already made, for tests and an empty room.
    nonisolated init(doors: [String: PursePages.Door] = [:], kinds: [String: PursePages.Kind] = [:]) {
        makeDoor = { doors[$0] }
        makeKinds = { kinds.filter { $0.key.hasPrefix(PursePages.kindPrefix) } }
        makeOwed = { kinds.filter { !$0.key.hasPrefix(PursePages.kindPrefix) } }
    }

    /// A door's page; nil when there is no such door.
    nonisolated func door(_ id: String) -> PursePages.Door? {
        MainActor.assumeIsolated {
            if let kept = doors[id] {
                return kept
            }
            let door = makeDoor(id)
            doors.updateValue(door, forKey: id)
            return door
        }
    }

    /// The page of a kind of spend, a bill, a debt or a repeating spend; nil when that row has none.
    nonisolated func kind(_ id: String) -> PursePages.Kind? {
        MainActor.assumeIsolated {
            id.hasPrefix(PursePages.kindPrefix) ? kinds[id] : owed[id]
        }
    }
}

extension PurseShelf: Equatable {
    /// Two shelves are equal when they say the same, whichever pages were opened. Only a test compares two different
    /// ones: it makes every page.
    nonisolated static func == (lhs: PurseShelf, rhs: PurseShelf) -> Bool {
        lhs === rhs || MainActor.assumeIsolated {
            PursePages.doors.allSatisfy { lhs.door($0) == rhs.door($0) }
                && lhs.kinds == rhs.kinds && lhs.owed == rhs.owed
        }
    }
}
