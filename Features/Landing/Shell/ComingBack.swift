import Foundation
import Observation
import SwiftUI
import TesseraCore

/// The one small thing a room opens with after days away (sheet 417). The room picks it: 10 minutes at most, or what
/// can't wait (a bill due within 2 days, an event today). It never says how long he was gone or what he missed.
struct RoomBack: Equatable {
    /// The id its room's `handle(.openItem)` opens when the words are tapped.
    let id: String
    /// "Where you left it".
    var header: String
    /// "Just the bench".
    var big: String
    /// "Three sets, about 10 minutes".
    var middle: String
    /// The even smaller line under it.
    var small = ""
    /// The action word: one of the room's own steps ("Start", "just this").
    var step: ShellStep

    static let needs = ["Welcome back", "One thing is enough"]
    static let caption = "Nothing piled up while you were out"

    /// Puts it on the room's landing. The centerpiece, the title and the doors stay as they are.
    func show(on screen: Screen, room: String, accent: Color) -> Screen {
        guard screen.layout == .landing else { return screen }
        var screen = screen
        screen.slots[.needs] = SlotContent(id: ContentID("\(room).back.needs"), kind: .text,
                                           payload: .lines(Self.needs))
        screen.slots[.caption] = SlotContent(id: ContentID("\(room).back.caption"), kind: .text,
                                             payload: .lines([Self.caption]))
        var item = WidgetItem(id: id, header: header, big: big, middle: middle, small: small, bigColor: accent,
                              strikeable: false)
        // In the room's own lettering, with a picture of its own.
        if case let .widget(items)? = screen.slots[.widget]?.payload, let face = items.first?.face {
            item.face = face
        }
        screen.slots[.glyph] = SlotContent(id: ContentID("\(room).back.glyph"), kind: .glyph,
                                           payload: .glyph(item, color: accent))
        screen.slots[.widget] = SlotContent(id: ContentID("\(room).back.widget"), kind: .widget,
                                            payload: .widget([item]))
        screen.slots[.actionWord] = SlotContent(id: ContentID("\(room).back.action"), kind: .action,
                                                payload: .action([step], accent: accent))
        return screen
    }
}

/// How many days he was away: since he last opened the app or did something in it, whichever is later. Home and every
/// room ask here, so they never disagree. The answer holds for the whole day he came back.
@MainActor
final class DaysAway {
    static let shared = DaysAway()

    private struct Opened: Codable {
        var day: Date
        /// Days between this day and the one he opened it on before; nil the first time.
        var gap: Int?
    }

    private let defaults: UserDefaults
    private static let key = "shell.lastOpened"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// `-daysAway 5` plays an absence on the simulator.
    func days(engine: ActionEngine, at now: Date) -> Int {
        if let played = LaunchFlags.value(after: "-daysAway").flatMap(Int.init) {
            return played
        }
        return days(sinceDone: NowPicker(engine: engine).daysAway(at: now), today: TesseraDay().today(now))
    }

    /// Asking also notes that the app is open today.
    func days(sinceDone: Int, today: Date, calendar: Calendar = .current) -> Int {
        var opened = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Opened.self, from: $0) }
        if opened?.day != today {
            let gap = opened.flatMap { calendar.dateComponents([.day], from: $0.day, to: today).day }
            opened = Opened(day: today, gap: gap.map { max(0, $0) })
            if let data = try? JSONEncoder().encode(opened) {
                defaults.set(data, forKey: Self.key)
            }
        }
        return min(sinceDone, opened?.gap ?? sinceDone)
    }
}

/// Which rooms still open with one thing. An absence is `DaysAway`, 3 days, the same one Home uses. Each one is met
/// once, and it is over at the end of the day he came back.
@MainActor
@Observable
final class ComingBack {
    struct Visit: Codable, Equatable {
        /// The day he was last about before it, so the same absence is never met twice.
        var left: Date
        /// The day he came back.
        var day: Date
        /// Rooms he has already had whole again.
        var met: Set<String> = []
    }

    private(set) var visit: Visit?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var today = Date.distantPast

    static let days = 3
    private static let key = "shell.comingBack"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        visit = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Visit.self, from: $0) }
    }

    /// He opened the app. `today` is the day it is by the app's own rule (a day starts at 4 am).
    func opened(daysAway: Int, today: Date, calendar: Calendar = .current) {
        self.today = today
        guard daysAway >= Self.days, let left = calendar.date(byAdding: .day, value: -daysAway, to: today),
              visit?.left != left else { return }
        visit = Visit(left: left, day: today)
        save()
    }

    func meets(_ room: String) -> Bool {
        visit.map { $0.day == today && !$0.met.contains(room) } ?? false
    }

    /// He did the one thing, opened a door or left: the whole room is back.
    func met(_ room: String) {
        guard meets(room) else { return }
        visit?.met.insert(room)
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(visit) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
