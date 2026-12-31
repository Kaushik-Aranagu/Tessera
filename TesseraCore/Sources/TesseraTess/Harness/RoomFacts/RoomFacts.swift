import Foundation
import TesseraCore

/// What is true in every room right now, in a few lines worked out by the phone (docs/ai/harness/room-facts.md).
///
/// Tess and the room experts read these with each ask, so a common question needs no lookup and no number is ever added
/// up by a model. A room answers three things: what is so now, what is next, and what isn't known (said outright, so
/// nobody guesses). The most useful line comes first: Tess gets only the first lines of a room he is not in.
///
/// Every line is built from the same functions the room's own page uses, so Tess and the page never disagree. To add a
/// fact, compute it in the room's own engine file and give it a line here.
@MainActor
public struct RoomFacts {
    /// The most lines one room gives.
    public static let maxLines = 8
    /// How many of them go along for a room he isn't in.
    public static let elsewhere = 2
    /// The most names one line lists.
    static let maxNames = 4
    static let maxName = 48

    /// One line, and whether it may leave the phone under the strict policy. Money, body and private things may not.
    public struct Line: Equatable, Sendable {
        public var text: String
        public var taint: Taint

        public init(_ text: String, _ taint: Taint = .claudeSafe) {
            self.text = text
            self.taint = taint
        }
    }

    public let engine: ActionEngine
    public let now: Date
    public let calendar: Calendar
    /// The forecast the phone holds; nil when there is none to go by.
    public let forecast: WeatherReport?
    public let fahrenheit: Bool
    /// Days since he was last here, as Home counts them.
    public let daysAway: Int

    public init(engine: ActionEngine, now: Date = .now, calendar: Calendar = .current, forecast: WeatherReport? = nil,
                fahrenheit: Bool = Locale.current.measurementSystem == .us,
                daysAway: Int = 0)
    {
        self.engine = engine
        self.now = now
        self.calendar = calendar
        self.forecast = forecast
        self.fahrenheit = fahrenheit
        self.daysAway = daysAway
    }

    var store: ObjectStore {
        engine.store
    }

    var classes: [SystemCatalog.Key: ClassDef] {
        engine.classes
    }

    /// The rooms that have facts, by agent, in the order Tess reads them.
    public static let rooms: [AgentSpec] = [.today, .training, .kitchen, .watch, .notes, .lookout, .money, .body]

    /// The lines of an agent's room, most useful first; none for an agent whose room has no facts.
    public func lines(for agent: AgentSpec) -> [Line] {
        let all: [Line] = switch agent.name {
        case AgentSpec.today.name: today()
        case AgentSpec.training.name: training()
        case AgentSpec.kitchen.name: kitchen()
        case AgentSpec.watch.name: routines()
        case AgentSpec.notes.name: notes()
        case AgentSpec.lookout.name: weather()
        case AgentSpec.money.name: money()
        case AgentSpec.body.name: body()
        default: []
        }
        return Array(all.prefix(Self.maxLines))
    }

    // MARK: As context

    static let rule = "worked out by the phone. Use these numbers as they are and look up anything they don't say"

    /// A room's own expert gets the whole room.
    public func fragments(for agent: AgentSpec) -> [PackFragment] {
        Self.pack(lines(for: agent).map { ($0.text, $0.taint) }, title: "True in your room now, \(Self.rule):")
    }

    /// Tess gets the room on screen whole and the first lines of the others. `onlyHere` leaves the others out, for the
    /// phone's own model, whose window is small.
    public func forTess(room: String?, policy: DoorPolicy, onlyHere: Bool = false) -> [PackFragment] {
        let here = room?.lowercased()
        var out: [(String, Taint)] = []
        for agent in Self.rooms where !agent.labOnly || policy == .lab {
            let isHere = agent.title.lowercased() == here
            guard isHere || !onlyHere else { continue }
            let lines = lines(for: agent)
            out += lines.prefix(isHere ? lines.count : Self.elsewhere).map { ("\(agent.title): \($0.text)", $0.taint) }
        }
        return Self.pack(out, title: "True in the rooms now, \(Self.rule):")
    }

    /// Two fragments at most, by what may leave the phone, so strict drops only what it must.
    static func pack(_ lines: [(String, Taint)], title: String) -> [PackFragment] {
        [Taint.claudeSafe, .deviceOnly].compactMap { taint in
            let mine = lines.filter { $0.1 == taint }.map(\.0)
            return mine.isEmpty ? nil : PackFragment(([title] + mine).joined(separator: "\n"), taint: taint)
        }
    }

    // MARK: Words

    /// A thing's own name with its wall: a private one goes by its name only where everything may go.
    func name(_ object: ObjectRecord, _ title: String? = nil) -> (text: String, taint: Taint) {
        let words = Self.short(title ?? object.title)
        let walled = ObjectPrivacy.shownLabel(of: object, in: store, classes: classes) != nil
            || TessAskRouter.isUnnameable(object, classes: classes)
        return (words.isEmpty ? "untitled" : words, walled ? .deviceOnly : .claudeSafe)
    }

    /// The first line, cut at a word.
    static func short(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        guard line.count > maxName else { return line }
        let cut = line.prefix(maxName)
        return String(cut[..<(cut.lastIndex(of: " ") ?? cut.endIndex)]) + "…"
    }

    /// "a, b, c and 3 more".
    static func list(_ names: [String]) -> String {
        guard names.count > maxNames else { return names.joined(separator: ", ") }
        return names.prefix(maxNames).joined(separator: ", ") + " and \(names.count - maxNames) more"
    }

    func clock(_ date: Date) -> String {
        HouseTime.clock(date, calendar: calendar)
    }

    /// "today", "yesterday", "tomorrow", "Friday" within a week, else "Dec 12".
    func day(_ date: Date) -> String {
        let house = TesseraDay(calendar: calendar)
        let gap = calendar.dateComponents([.day], from: house.day(of: now), to: house.day(of: date)).day ?? 0
        return dayWord(date: house.day(of: date), gap: gap)
    }

    /// The same for a plain calendar date (a bill's due day, a forecast's day), which has no 4 AM to it.
    func calendarDay(_ date: Date) -> String {
        let today = TesseraDay(calendar: calendar).day(of: now)
        let gap = calendar.dateComponents([.day], from: calendar.startOfDay(for: today),
                                          to: calendar.startOfDay(for: date)).day ?? 0
        return dayWord(date: date, gap: gap)
    }

    private func dayWord(date: Date, gap: Int) -> String {
        switch gap {
        case 0: "today"
        case 1: "tomorrow"
        case -1: "yesterday"
        case 2 ... 6: format(date, "EEEE")
        case -6 ... -2: "last \(format(date, "EEEE"))"
        default: format(date, "MMM d")
        }
    }

    private func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}
