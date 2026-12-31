import Foundation
import Observation

/// A gesture a hint under a centerpiece teaches (sheet 415). The raw value is what is kept, so it never changes.
enum HintGesture: String, CaseIterable, Sendable {
    case bridgeHours = "bridge.hours"
    /// Up or down on Home's one thing: how long he has.
    case bridgeTime = "bridge.time"
    case deckWeight = "deck.weight"
    case deckLift = "deck.lift"
    case railSlide = "galley.slide"
    case railPull = "galley.pull"
    case wallLean = "log.lean"
    case wallOpen = "log.open"
    case wallJoin = "log.join"
    case lookoutNight = "lookout.night"
    case purseSpend = "purse.spend"
    case purseRead = "purse.read"
    case meadowHold = "watch.hold"
    /// A finger on the grass of a routine's own page.
    case grassDay = "watch.grass"

    /// The way a finger went, once it went far enough to mean it; nil for a touch that stayed.
    static func way(_ travel: CGSize, across: HintGesture?, along: HintGesture?) -> HintGesture? {
        guard max(abs(travel.width), abs(travel.height)) > 20 else { return nil }
        return abs(travel.width) > abs(travel.height) ? across : along
    }
}

/// The line a room keeps under its centerpiece: how to touch it, and once he knows, one fact about the room.
struct RoomHint: Equatable {
    let text: String
    /// Every gesture `text` names. The hint stays until each of them is learned.
    let gestures: [HintGesture]
    /// What takes its place. Never what the title, the widget or a door already says; nil keeps the hint.
    var fact: String?
    /// Hints that come after this one, each once the one before is learned.
    var then: [RoomHint] = []

    init(_ text: String, _ gestures: HintGesture..., fact: String? = nil) {
        self.text = text
        self.gestures = gestures
        self.fact = fact
    }

    /// The line for what he has learned: the hint, then the fact, or nothing at all when the room has none.
    func line(learned: Set<HintGesture>) -> String? {
        guard !gestures.isEmpty, learned.isSuperset(of: gestures) else { return text }
        return then.first { !learned.isSuperset(of: $0.gestures) }?.text ?? fact
    }
}

/// How often each gesture was made and when last. About the app, not about him: never logged and never sent.
struct HintBook: Codable, Equatable {
    struct Use: Codable, Equatable {
        var times = 0
        var last = Date.distantPast
    }

    private(set) var uses: [String: Use] = [:]

    static let enough = 3
    /// Not made for this long, a gesture has to be shown again, until he has made it once.
    static let forgets: TimeInterval = 30 * 86400

    mutating func add(_ gesture: HintGesture, at now: Date) {
        var use = uses[gesture.rawValue] ?? Use()
        use.times = min(use.times + 1, Self.enough)
        use.last = now
        uses[gesture.rawValue] = use
    }

    func learned(at now: Date) -> Set<HintGesture> {
        Set(HintGesture.allCases.filter { gesture in
            guard let use = uses[gesture.rawValue] else { return false }
            return use.times >= Self.enough && now.timeIntervalSince(use.last) < Self.forgets
        })
    }
}

/// The one store behind every hint (sheet 415). A use is kept at once; the words change later, at rest and never under
/// his finger.
@MainActor
@Observable
final class HintStore {
    static let shared = HintStore(only: LaunchFlags.value(after: "-hints"))

    /// What the hints on screen may take as learned.
    private(set) var learned: Set<HintGesture> = []

    @ObservationIgnored private var book: HintBook
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var settling: Task<Void, Never>?

    static let settles = Duration.seconds(1.4)
    private static let key = "hints.used"

    init(defaults: UserDefaults?, now: @escaping () -> Date = { .now }) {
        self.defaults = defaults
        self.now = now
        book = defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(HintBook.self, from: $0) }
            ?? HintBook()
        learned = book.learned(at: now())
    }

    /// `-hints new` starts with nothing learned and `-hints known` with everything, and neither is kept: for films.
    convenience init(only flag: String?) {
        self.init(defaults: flag == nil ? .standard : nil)
        if flag == "known" {
            for gesture in HintGesture.allCases {
                for _ in 0 ..< HintBook.enough {
                    book.add(gesture, at: now())
                }
            }
            refresh()
        }
    }

    /// A finger is down: nothing changes under it.
    func hold() {
        settling?.cancel()
    }

    /// The finger left, having made `gesture` or none of them.
    func lifted(_ gesture: HintGesture?) {
        if let gesture {
            book.add(gesture, at: now())
            if let data = try? JSONEncoder().encode(book) {
                defaults?.set(data, forKey: Self.key)
            }
        }
        settling?.cancel()
        guard book.learned(at: now()) != learned else { return }
        settling = Task { [weak self] in
            try? await Task.sleep(for: Self.settles)
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    /// Reads the book again: a room comes in, and 30 days may have passed.
    func refresh() {
        let next = book.learned(at: now())
        if next != learned {
            learned = next
        }
    }
}
