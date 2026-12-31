import Foundation

/// One routine's flower (sheet 407, the Watch).
struct MeadowFlower: Identifiable, Equatable {
    /// Open is done today, a bud is still to come, drooping and pale is thirsty. A closed upright bud that asks for
    /// nothing is paused or not due today.
    enum Bloom: Equatable { case open, bud, thirsty, resting }

    let id: UUID
    let name: String
    let isPrivate: Bool
    /// One of five kinds, fixed by the routine's id.
    let kind: Int
    /// Slot points, 84 to 134, by growth stage.
    let height: Double
    let bloom: Bloom
    /// Its one line under the piece.
    let caption: String
}

/// What the meadow shows: at most five routines, the five nearest in time, in their usual order. Which five, and
/// their places, are chosen once a day. Pure but for that one remembered choice.
struct MeadowFacts: Equatable {
    var flowers: [MeadowFlower] = []
    /// Where the moth rests: what is next, else the last one done.
    var moth: UUID?

    static let most = 5
    static let hint = "Hold a flower when its routine is done"
    static let empty = "Plant the first one"

    init() {}

    init(items: [WatchPages.Item], now: Date, calendar: Calendar = .current, defaults: UserDefaults = .standard) {
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        let minute = (parts.hour ?? 12) * 60 + (parts.minute ?? 0)
        let day = "\(Int(calendar.startOfDay(for: now.addingTimeInterval(-4 * 3600)).timeIntervalSince1970))"
        let shown = Self.choose(items, minute: minute, day: day, defaults: defaults)
        // What is next is the Today list's own answer, so the moth, the list and the words never disagree.
        let next = WatchPages.ordered(shown, now: now).first { [.bud, .thirsty].contains(Self.bloom($0)) }?.id
        flowers = shown.map { item in
            let bloom = Self.bloom(item)
            return MeadowFlower(id: item.id, name: item.isPrivate ? "Private" : item.name, isPrivate: item.isPrivate,
                                kind: Self.kind(item.id), height: Self.height(days: item.days.count), bloom: bloom,
                                caption: item.isPrivate ? "Private" : Self.caption(item, bloom: bloom,
                                                                                   isNext: item.id == next, now: now,
                                                                                   calendar: calendar))
        }
        moth = next ?? shown.filter(\.done).max { ($0.doneAt ?? .distantPast) < ($1.doneAt ?? .distantPast) }?.id
    }

    static func choose(_ items: [WatchPages.Item], minute: Int, day: String,
                       defaults: UserDefaults) -> [WatchPages.Item]
    {
        let key = "watch.meadow.five"
        let kept = defaults.stringArray(forKey: key) ?? []
        let ids = Set(items.map(\.id.uuidString))
        var chosen = kept.first == day ? Set(kept.dropFirst()).intersection(ids) : []
        if chosen.count < min(most, items.count) {
            let near = items.filter { !chosen.contains($0.id.uuidString) }
                .sorted { (abs(($0.minute ?? 3000) - minute), $0.name) < (abs(($1.minute ?? 3000) - minute), $1.name) }
            chosen.formUnion(near.prefix(most - chosen.count).map(\.id.uuidString))
            defaults.set([day] + chosen.sorted(), forKey: key)
        }
        return items.filter { chosen.contains($0.id.uuidString) }
            .sorted { ($0.minute ?? 3000, $0.name) < ($1.minute ?? 3000, $1.name) }
    }

    static func bloom(_ item: WatchPages.Item) -> MeadowFlower.Bloom {
        if item.done {
            return .open
        }
        if item.pausedUntil != nil || !item.dueToday {
            return .resting
        }
        return item.thirsty ? .thirsty : .bud
    }

    /// The same flower every day, on every launch: from the id's own bytes, never `hashValue`.
    static func kind(_ id: UUID) -> Int {
        withUnsafeBytes(of: id.uuid) { bytes in bytes.reduce(0) { $0 + Int($1) } } % 5
    }

    /// 84 for a sprout up to 134 for a tree, by times done in all.
    static func height(days: Int) -> Double {
        switch WoodlandStage.of(days: days) {
        case .sprout: 84
        case .smallPlant: 100
        case .mediumPlant: 116
        case .tree: 134
        }
    }

    static func caption(_ item: WatchPages.Item, bloom: MeadowFlower.Bloom, isNext: Bool, now: Date,
                        calendar: Calendar) -> String
    {
        switch bloom {
        case .open:
            let when = item.doneAt.map { " at \(RoutinesLandingWords.clock(minute(of: $0, calendar)))" } ?? " today"
            let times = item.days.count
            return "Done\(when), \(times) \(times == 1 ? "time" : "times") in all"
        case .bud:
            return budCaption(item, isNext: isNext, now: now)
        case .thirsty:
            guard let last = item.lastRun else { return "Thirsty, not done yet" }
            return "Thirsty, last time \(ago(last, now: now, calendar: calendar))"
        case .resting:
            return item.pausedUntil != nil ? "Paused" : "Not today"
        }
    }

    /// The most characters one caption line holds (354 pt of Figtree 15).
    static let captionMost = 44

    /// "Next, after Journal, around 9:50 pm", "Next, Journal is done", "Around 9:50 pm". A name too long for the line
    /// goes, and the time stays.
    private static func budCaption(_ item: WatchPages.Item, isNext: Bool, now: Date) -> String {
        let around = item.minute.map { "around \(RoutinesLandingWords.clock($0))" }
        var forms: [String] = []
        if let after = item.after {
            if isNext, WatchPages.isCued(item, now: now) {
                forms.append("\(after.name) is done")
            }
            forms.append("after \(after.name)" + (around.map { ", \($0)" } ?? ""))
        }
        if let around {
            forms.append(around)
        }
        let words = forms.first { $0.count + 6 <= captionMost }
        if isNext {
            return words.map { "Next, \($0)" } ?? "Next"
        }
        return words.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "Still to come"
    }

    private static func minute(of date: Date, _ calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private static func ago(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        if days <= 1 {
            return days <= 0 ? "today" : "yesterday"
        }
        guard days < 7 else { return "\(days) days ago" }
        let name = calendar.weekdaySymbols[calendar.component(.weekday, from: date) - 1]
        return "on \(name)"
    }
}
