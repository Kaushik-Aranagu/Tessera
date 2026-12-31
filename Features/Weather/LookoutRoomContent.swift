import SwiftUI

/// Lookout (Weather) as content for the standing shell (sheet 283 v5): level 0 is the landing, the same content as
/// `WeatherLandingPage` (both read `Facts`, the one source); level 1 is a door page (Hours, Week, Air), the Door title
/// and a Page of its lines. The glass is a scene keystone ("lookout.sky") the host draws over the sky, so it is
/// untouched when a door opens. Never a city. Pure: no views.
struct LookoutRoomContent: RoomContent {
    static let room = "lookout"

    /// Everything Lookout says, from one snapshot; the scaffold landing and the shell both use it.
    struct Facts: Equatable {
        var snapshot: WeatherSnapshot
        var alertOn = false

        /// Without a forecast nothing here says anything: no card, no door, no caption.
        var isEmpty: Bool {
            snapshot.missing != nil
        }

        /// What the glass draws: nothing without a forecast.
        var night: LookoutNight {
            isEmpty ? LookoutNight() : LookoutNight(snapshot)
        }

        var cards: [LookoutCard] {
            isEmpty ? [] : WeatherWords.cards(snapshot, alertOn: alertOn)
        }

        var widget: [WidgetItem] {
            cards.map { card in
                WidgetItem(id: card.id, header: card.header, big: card.big, bigIsNumber: card.bigIsNumber,
                           unit: card.unit, middle: card.middle, small: card.small,
                           bigColor: card.wet ? Theme.Colors.Accent.rain : nil, strikeable: false,
                           smallShort: card.smallShort)
            }
        }

        /// Which door a widget item opens.
        func door(forItem id: String) -> WeatherDoor {
            if id == "tonight", available.contains(.tonight) {
                return .tonight
            }
            return switch cards.first(where: { $0.id == id })?.opens {
            case .week: .week
            case .outside: .outside
            default: .hours
            }
        }

        /// The doors the snapshot can answer: Tonight and Sky need the forecast's night, sun and moon.
        var available: [WeatherDoor] {
            isEmpty ? [] : WeatherDoor.allCases.filter { door in
                switch door {
                case .outside: snapshot.plan != nil
                case .tonight: snapshot.extras?.night != nil
                case .sky: snapshot.extras != nil
                default: true
                }
            }
        }

        var doors: [DialDoor] {
            available.map(dial)
        }

        private func dial(_ door: WeatherDoor) -> DialDoor {
            switch door {
            case .hours:
                // The fact line sits in the summary's label (a text count beside the dial's name hung the shell's
                // landing on the simulator, so Lookout's dial names stand alone).
                DialDoor(id: "hours", name: "Hours", count: nil,
                         color: snapshot.kind.colour(night: snapshot.night),
                         label: snapshot.hours.first
                             .map { _ in "Now \(WeatherWords.degrees(snapshot.temperature)), next hours" },
                         lines: WeatherWords.hourLines(snapshot))
            case .outside:
                DialDoor(id: "outside", name: "Outside", color: WeatherAccent.good,
                         label: snapshot.plan?.walk?.isToday == false ? "Tomorrow" : "When to go out",
                         lines: WeatherWords.outsideLines(snapshot))
            case .tonight:
                DialDoor(id: "tonight", name: "Tonight", color: Theme.Colors.Accent.rain, label: "After dark",
                         lines: WeatherWords.nightLines(snapshot))
            case .week:
                DialDoor(id: "week", name: "This week", color: Theme.Colors.Accent.rain,
                         label: WeatherWords.weekLines(snapshot).isEmpty ? "A steady week" : "Days to note",
                         lines: WeatherWords.weekLines(snapshot))
            case .air:
                DialDoor(id: "air", name: "Air",
                         color: snapshot.air == "good" ? WeatherAccent.good : Theme.Colors.ink,
                         label: "Air, sun and wind now", lines: WeatherWords.airLines(snapshot))
            case .sky:
                DialDoor(id: "sky", name: "Sky", color: WeatherAccent.room, label: "The sun and the moon",
                         lines: WeatherWords.skyLines(snapshot))
            }
        }

        var caption: [String] {
            isEmpty ? [] : WeatherWords.briefForms(snapshot).map { $0.lead + $0.rest }
        }

        func needs(_ switcher: Int) -> [String] {
            isEmpty ? [] : WeatherWords.needs(snapshot, switcher: switcher)
        }

        /// Verb over object (283 v3): Alert (rain), then Hours and Walk across.
        var steps: [ShellStep] {
            switch snapshot.missing {
            case .place: return [ShellStep(id: LookoutActions.allowID, verb: "Allow", object: "location")]
            case .forecast: return [ShellStep(id: LookoutActions.allowID, verb: "Try again")]
            case .waiting, .loading: return []
            case nil: break
            }
            return [
                ShellStep(id: "alert", verb: "Alert", object: WeatherWords.alertObject(on: alertOn)),
                ShellStep(id: "hours", verb: "Hours", object: "Next 12 hours"),
                ShellStep(id: "walk", verb: "Walk", object: "Best time today"),
            ]
        }

        /// A door page's lines: each hour, each notable day, the air.
        func lines(_ door: WeatherDoor, calendar: Calendar = .current) -> [String] {
            switch door {
            case .hours:
                snapshot.hours.map { hour in
                    let name = WeatherWords.name(hour.kind, night: hour.isNight).lowercased()
                    return "\(WeatherWords.hour(hour.date, calendar: calendar)) \(WeatherWords.degrees(hour.temperature)) \(name)"
                }
            case .week:
                snapshot.week.dropFirst().map { day in
                    let weekday = calendar.weekdaySymbols[calendar.component(.weekday, from: day.date) - 1]
                    let name = WeatherWords.name(day.kind, night: false).lowercased()
                    return "\(weekday) \(name), high \(WeatherWords.degrees(day.high)), low \(WeatherWords.degrees(day.low))"
                }
            case .air:
                WeatherWords.airLines(snapshot)
            case .outside, .tonight, .sky:
                rows(door, calendar: calendar).map(Self.plain)
            }
        }

        /// A row as one line: "Low 54°, around 3 am".
        private static func plain(_ row: LevelRow) -> String {
            let tight = ["%", "\u{00B0}"].contains(row.unit) || row.unit.isEmpty
            let sub = row.sub.isEmpty ? "" : ", " + row.sub.prefix(1).lowercased() + row.sub.dropFirst()
            return "\(row.title) \(row.value)\(tight ? "" : " ")\(row.unit)\(sub)"
        }

        /// The Door title's second line.
        func line(_ door: WeatherDoor) -> String {
            switch door {
            // Only the hours the page has rows for; the later ones are across from an hour's own page.
            case .hours: "The next \(min(snapshot.hours.count, RankedLayout.maxRows)) hours"
            case .week: WeatherWords.weekLines(snapshot).isEmpty ? "A steady week" : "The days to note"
            case .air: snapshot.extras.map { WeatherWords.airLine(snapshot, $0) } ?? "Air, sun and wind now"
            case .outside: snapshot.plan.map { WeatherWords.outsideLine(snapshot, $0) } ?? "When to go out"
            case .tonight: snapshot.extras?.night.map { WeatherWords.nightLine($0) } ?? "After dark"
            case .sky: snapshot.extras.map { WeatherWords.skyLine($0.sky) } ?? "The sun and the moon"
            }
        }

        /// A door page's ranked rows, only what the snapshot can answer: each hour (its word and temperature), each
        /// day from tomorrow (its word and high), the air (wind, air word, UV). Row ids are "door.index".
        func rows(_ door: WeatherDoor, calendar: Calendar = .current) -> [LevelRow] {
            switch door {
            case .hours:
                snapshot.hours.enumerated().map { index, hour in
                    LevelRow(id: "hours.\(index)", title: WeatherWords.hour(hour.date, calendar: calendar).uppercased(),
                             value: "\(hour.temperature)", unit: "\u{00B0}", sub: Self.hourWords(hour))
                }
            case .week:
                snapshot.week.dropFirst().enumerated().map { index, day in
                    let weekday = calendar.weekdaySymbols[calendar.component(.weekday, from: day.date) - 1]
                    return LevelRow(id: "week.\(index)", title: weekday, value: "\(day.high)", unit: "\u{00B0}",
                                    sub: Self.dayWords(day))
                }
            case .outside:
                snapshot.plan.map { WeatherWords.outsideRows(snapshot, $0, calendar: calendar) } ?? []
            case .tonight:
                snapshot.extras?.night.map { WeatherWords.nightRows($0, snapshot: snapshot, calendar: calendar) } ?? []
            case .sky:
                snapshot.extras.map { WeatherWords.skyRows($0.sky, calendar: calendar) } ?? []
            case .air:
                snapshot.extras.map { WeatherWords.airRows(snapshot, $0) } ?? [
                    LevelRow(id: "air.0", title: "Wind", value: "\(snapshot.wind)",
                             unit: WeatherWords.windUnit(snapshot.fahrenheit)),
                    // The word is the value, so it stays at the largest text, where subs are left out.
                    LevelRow(
                        id: "air.1",
                        title: "Air",
                        value: snapshot.air.prefix(1).uppercased() + snapshot.air.dropFirst()
                    ),
                    LevelRow(id: "air.2", title: "UV", value: "\(snapshot.uvIndex)"),
                ]
            }
        }

        /// An item page: an hour opens the `hours` body (the hour before to two after, one advice line); any other
        /// row draws its siblings until its own page is drawn.
        func item(door: WeatherDoor, rowID: String, calendar: Calendar = .current) -> LookoutItem {
            let all = rows(door, calendar: calendar)
            let parts = rowID.split(separator: ".")
            let index = parts.count == 2 ? Int(parts[1]) : nil
            guard let index, all.indices.contains(index) else {
                return LookoutItem(
                    title: "Nothing here",
                    line: "",
                    facts: [],
                    body: .siblings(SiblingsBody.make(rows: all,
                                                      current: rowID))
                )
            }
            let row = all[index]
            guard door == .hours else {
                return LookoutItem(title: row.title, line: row.sub, facts: plainFacts(door, row: row, index: index),
                                   body: .siblings(SiblingsBody.make(rows: all, current: rowID)))
            }
            let hour = snapshot.hours[index]
            let wet = WeatherWords.isWet(hour.kind)
            // The hour before, the hour and the two after; slid to keep four where the day's ends allow.
            let first = min(max(index - 1, 0), max(snapshot.hours.count - 4, 0))
            let window = snapshot.hours.indices.filter { $0 >= first && $0 < first + 4 }
            let lines = window.map { at in
                HoursLine(id: "hours.\(at)", time: all[at].title, word: all[at].sub, temp: all[at].value,
                          unit: all[at].unit, isOpen: at == index)
            }
            let word = WeatherWords.name(hour.kind, night: hour.isNight)
            // The chance of rain is the hour's second fact; without one, the UV index stays.
            let wind = ItemFact(
                number: "\(hour.wind ?? snapshot.wind)",
                unit: WeatherWords.windUnit(snapshot.fahrenheit),
                label: "Wind"
            )
            let rest = hour.rainChance.map { [ItemFact(number: "\($0)", unit: "%", label: "Rain"), wind] }
                ?? [wind, ItemFact(number: "\(snapshot.uvIndex)", label: "UV")]
            return LookoutItem(
                title: row.title, line: "\(word), \(hour.temperature) degrees",
                facts: [ItemFact(number: "\(hour.temperature)", unit: "\u{00B0}", label: "Temp")] + rest,
                body: .hours(HoursBody(lines: lines, advice: advice(hour, wet: wet))),
                isHour: true
            )
        }

        /// An hour's word, with the chance of rain when it is worth a thought: "Rain, 90%", "Overcast, 30% rain".
        private static func hourWords(_ hour: WeatherHour) -> String {
            let word = WeatherWords.name(hour.kind, night: hour.isNight)
            guard let chance = hour.rainChance, chance >= 20 else { return word }
            return LookoutNight.falls(hour.kind) ? "\(word), \(chance)%" : "\(word), \(chance)% rain"
        }

        /// A day's word, its chance of rain when it is worth a thought, and its low: "Rain, 60%, low 48°".
        private static func dayWords(_ day: WeatherDay) -> String {
            let word = WeatherWords.name(day.kind, night: false)
            let chance = day.rainChance.flatMap { $0 >= 20 ? $0 : nil }
            let rain = chance.map { LookoutNight.falls(day.kind) ? ", \($0)%" : ", \($0)% rain" } ?? ""
            return "\(word)\(rain), low \(WeatherWords.degrees(day.low))"
        }

        private func advice(_ hour: WeatherHour, wet: Bool) -> String {
            if wet {
                return "Wet, take a coat"
            }
            return (hour.rainChance ?? 0) >= 40 ? "It may rain, take a coat" : "Dry"
        }

        /// A day's high and low; the air's own reading.
        private func plainFacts(_ door: WeatherDoor, row: LevelRow, index: Int) -> [ItemFact] {
            guard door == .week else {
                return [ItemFact(number: row.value, unit: row.unit, label: row.title)]
            }
            let day = Array(snapshot.week.dropFirst())[index]
            return [ItemFact(number: "\(day.high)", unit: "\u{00B0}", label: "High"),
                    ItemFact(number: "\(day.low)", unit: "\u{00B0}", label: "Low")]
                + (day.rainChance.map { [ItemFact(number: "\($0)", unit: "%", label: "Rain")] } ?? [])
        }

        /// What a door page row opens: one hour, one day, or the air now (`ShellRow.id` is "door.index").
        func detail(forRow id: String, calendar: Calendar = .current) -> LookoutDetail? {
            let parts = id.split(separator: ".")
            guard parts.count == 2, let door = WeatherDoor(rawValue: String(parts[0])),
                  let index = Int(parts[1]) else { return nil }
            switch door {
            case .hours:
                guard snapshot.hours.indices.contains(index) else { return nil }
                let hour = snapshot.hours[index]
                let wet = WeatherWords.isWet(hour.kind)
                return LookoutDetail(id: id, title: WeatherWords.hour(hour.date, calendar: calendar), lines: [
                    "\(WeatherWords.degrees(hour.temperature)), \(WeatherWords.name(hour.kind, night: false).lowercased())",
                    wet ? "Wet, take a coat" : "Dry",
                    "Wind \(snapshot.wind) \(WeatherWords.windUnit(snapshot.fahrenheit))",
                ])
            case .week:
                let days = Array(snapshot.week.dropFirst())
                guard days.indices.contains(index) else { return nil }
                let day = days[index]
                let weekday = calendar.weekdaySymbols[calendar.component(.weekday, from: day.date) - 1]
                return LookoutDetail(id: id, title: weekday, lines: [
                    WeatherWords.name(day.kind, night: false),
                    "High \(WeatherWords.degrees(day.high)), low \(WeatherWords.degrees(day.low))",
                    WeatherWords.isWet(day.kind) ? "Wet, plan for rain" : "Dry",
                ])
            case .air:
                return LookoutDetail(id: id, title: "Air", lines: WeatherWords.airLines(snapshot))
            case .outside, .tonight, .sky:
                let all = rows(door, calendar: calendar)
                guard all.indices.contains(index) else { return nil }
                return LookoutDetail(id: id, title: all[index].title, lines: [Self.plain(all[index])])
            }
        }

        @MainActor
        static func load(now: Date = AppClock.now) -> Self {
            Self(snapshot: LiveWeather.shared.snapshot(now: now), alertOn: WeatherRainAlert.isOn())
        }
    }

    let facts: Facts

    func screen(for route: ShellRoute, state: RoomState) -> Screen {
        let door = WeatherDoor(rawValue: route.door ?? "hours") ?? .hours
        if let missing = facts.snapshot.missing {
            return empty(missing, door: route.level == 0 ? nil : door, back: route.level == 2 ? door.name : "Doors")
        }
        return switch route.level {
        case 0: landing(state)
        case 1: self.door(door)
        default: item(door: door, id: route.item ?? "")
        }
    }

    private var accent: Color {
        WeatherAccent.room
    }

    // MARK: Without a forecast

    /// The hour's sky, one line and one word. A page already open when the forecast ran out keeps its name.
    private func empty(_ missing: WeatherSnapshot.Missing, door: WeatherDoor?, back: String) -> Screen {
        let line = WeatherWords.missingLine(missing)
        let foot = facts.steps.isEmpty ? nil : SlotContent(id: ContentID("lookout.action.\(missing)"), kind: .action,
                                                           payload: .action(facts.steps, accent: accent))
        guard let door else {
            return Screen(layout: .landing, slots: [
                .title: title,
                .navWord: SlotContent(id: "lookout.nav.bridge", kind: .text, payload: .navWord("Bridge")),
                // The line runs the whole width: nothing stands beside it.
                .switcher: line.map {
                    SlotContent(id: ContentID("lookout.missing.\(missing)"), kind: .parts, payload: .parts(
                        PartTree(nodes: [.line(id: "missing", text: $0)], accent: accent, width: 354)
                    ))
                },
                .keystone: keystone,
                .actionWord: foot,
                .tess: nil,
            ])
        }
        return Screen(layout: .door, slots: [
            .title: title,
            .navWord: SlotContent(id: ContentID("lookout.nav.\(back)"), kind: .text, payload: .navWord(back)),
            .doorTitle: SlotContent(id: ContentID("lookout.door.\(door.rawValue).missing.\(missing)"), kind: .text,
                                    payload: .pageTitle(PageTitle(name: door.name, line: line ?? ""))),
            .keystone: keystone,
            .actionWord: foot,
            .tess: nil,
        ])
    }

    // MARK: Level 0

    private func landing(_ state: RoomState) -> Screen {
        let widget = facts.widget
        let item = widget.indices.contains(state.widgetIndex) ? widget[state.widgetIndex] : widget.first
        let doors = facts.doors
        let focused = doors[((state.dialFocus % doors.count) + doors.count) % doors.count]
        let switcher = WeatherWords.switcher.indices.contains(state.switcherIndex) ? state.switcherIndex : 0
        return Screen(layout: .landing, slots: [
            .title: title,
            .navWord: SlotContent(id: "lookout.nav.bridge", kind: .text, payload: .navWord("Bridge")),
            .switcher: SlotContent(id: "lookout.switcher", kind: .switcher,
                                   payload: .switcher(across: WeatherWords.switcher, vertical: [])),
            .needs: SlotContent(id: ContentID("lookout.needs.\(switcher)"), kind: .text,
                                payload: .lines(facts.needs(switcher))),
            .keystone: keystone,
            .caption: caption,
            .widget: SlotContent(id: "lookout.widget", kind: .widget, payload: .widget(widget)),
            .glyph: item.map { SlotContent(id: ContentID("lookout.glyph.\($0.id)"), kind: .glyph,
                                           payload: .glyph($0, color: $0.bigColor ?? accent)) },
            .dial: SlotContent(id: "lookout.dial", kind: .dial, payload: .dial(doors)),
            .doorSummary: SlotContent(id: ContentID("lookout.summary.\(focused.id)"), kind: .summary,
                                      payload: .summary(focused)),
            .actionWord: action,
            .tess: nil,
        ])
    }

    // MARK: Level 1

    private func door(_ door: WeatherDoor) -> Screen {
        let all = facts.available
        let at = all.firstIndex(of: door) ?? 0
        let previous = (at + all.count - 1) % all.count
        let next = (at + 1) % all.count
        let title = PageTitle(
            name: door.name, line: facts.line(door),
            previous: .door(Self.room, all[previous].rawValue), next: .door(Self.room, all[next].rawValue),
            previousFocus: previous, nextFocus: next
        )
        return Screen(layout: .door, slots: [
            .title: self.title,
            .navWord: SlotContent(id: "lookout.nav.doors", kind: .text, payload: .navWord("Doors")),
            .doorTitle: SlotContent(id: ContentID("lookout.door.\(door.rawValue).title"), kind: .text,
                                    payload: .pageTitle(title)),
            .keystone: keystone,
            .caption: caption,
            .page: SlotContent(id: ContentID("lookout.door.\(door.rawValue).page"), kind: .rows,
                               payload: .ranked(RankedPageData(rows: facts.rows(door), accent: accent))),
            .actionWord: doorFoot(door),
            .tess: nil,
        ])
    }

    // MARK: Level 2

    private func item(door: WeatherDoor, id: String) -> Screen {
        let rows = facts.rows(door)
        let place = rows.firstIndex { $0.id == id }
        let previous = place.flatMap { rows.count > 1 ? ($0 + rows.count - 1) % rows.count : nil }
        let next = place.flatMap { rows.count > 1 ? ($0 + 1) % rows.count : nil }
        let page = facts.item(door: door, rowID: id)
        let title = PageTitle(
            name: page.title, line: page.line,
            previous: previous.map { .item(Self.room, door.rawValue, rows[$0].id) },
            next: next.map { .item(Self.room, door.rawValue, rows[$0].id) }, isItem: true
        )
        return Screen(layout: .door, slots: [
            .title: self.title,
            .navWord: SlotContent(id: ContentID("lookout.nav.door.\(door.rawValue)"), kind: .text,
                                  payload: .navWord(door.name)),
            .doorTitle: SlotContent(id: ContentID("lookout.item.\(door.rawValue).\(id).title"), kind: .text,
                                    payload: .pageTitle(title)),
            .keystone: keystone,
            .caption: caption,
            .page: SlotContent(id: ContentID("lookout.item.\(door.rawValue).\(id).page"), kind: .rows,
                               payload: .item(ItemPageData(facts: page.facts, body: page.body, accent: accent))),
            .actionWord: itemFoot(page),
            .tess: nil,
        ])
    }

    /// The foot at level 1: Alert before rain, Ask Tess about the door. (The Lookout has nothing to add to.)
    private func doorFoot(_ door: WeatherDoor) -> SlotContent {
        SlotContent(id: "lookout.action.door", kind: .action, payload: .action([
            ShellStep(id: "alert", verb: "Alert", object: "before rain"),
            ShellStep(id: "ask", verb: "Ask", object: "Tess about \(door.name)"),
        ], accent: accent))
    }

    /// The foot at level 2: an hour has its own verbs; any other row asks Tess (no Open: it has no deeper page).
    private func itemFoot(_ page: LookoutItem) -> SlotContent {
        if page.isHour {
            return SlotContent(id: "lookout.action.hour", kind: .action, payload: .action([
                ShellStep(id: "alert", verb: "Alert", object: "30 min before"),
                ShellStep(id: "walk", verb: "Walk", object: "Best time today"),
            ], accent: accent))
        }
        return SlotContent(id: "lookout.action.row", kind: .action, payload: .action([
            ShellStep(id: "ask", verb: "Ask", object: "Tess about \(page.title)"),
        ], accent: accent))
    }

    // MARK: Shared by both levels (same ids: the skypiece, title, caption and foot are not touched)

    private var title: SlotContent {
        SlotContent(id: "lookout.title", kind: .text, payload: .title("Lookout", accent: accent))
    }

    private var keystone: SlotContent {
        SlotContent(id: "lookout.sky", kind: .scene, payload: .scene("lookout.sky", label: "The sky now"))
    }

    private var caption: SlotContent {
        // The hint leaves once he has pulled the night across a few times, and never stands before news.
        SlotContent(id: "lookout.caption", kind: .text,
                    payload: WeatherWords.captionIsUrgent(facts.snapshot) ? .lines(facts.caption)
                        : .hint(RoomHint("Drag across for the night", .lookoutNight, fact: facts.caption.first)))
    }

    private var action: SlotContent {
        SlotContent(id: "lookout.action", kind: .action, payload: .action(facts.steps, accent: accent))
    }
}

extension LookoutRoomContent.Facts {
    /// The sky behind the page: one for each of the glass's hours, or only this hour's by the clock.
    func plates(dark: Bool) -> [LookoutPlate] {
        isEmpty ? [LookoutPlate.pick(kind: snapshot.kind, at: snapshot.now, dark: dark)]
            : LookoutPlate.night(night, dark: dark)
    }
}

/// An item page of the Lookout (level 2): its title and line, its facts and its body.
struct LookoutItem: Equatable {
    var title: String
    var line: String
    var facts: [ItemFact]
    var body: ItemBody
    var isHour = false
}

/// One hour, one day or the air, opened from a door page row: a title and up to three short lines. Never a city.
struct LookoutDetail: Identifiable, Equatable {
    let id: String
    let title: String
    let lines: [String]
}

/// The page a door page row opens (shell and scaffold alike): the hour, the day or the air, in the room's type.
struct LookoutDetailPage: View {
    let detail: LookoutDetail
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button("Lookout") { dismiss() }
                .font(.custom("Figtree", size: 17, relativeTo: .body))
                .foregroundStyle(Theme.Colors.inkSecondary)
                .frame(minHeight: 44)
                .buttonStyle(.plain)
            Text(detail.title)
                .font(.custom("Figtree", size: 34, relativeTo: .largeTitle).weight(.bold))
                .foregroundStyle(WeatherAccent.room)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(detail.lines.enumerated()), id: \.offset) { index, line in
                FitLine(forms: FitLine.cuts(line), size: 20, color: Theme.Colors.ink,
                        weight: index == 0 ? .semibold : .regular)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { ThemedBackground() }
    }
}

/// Lookout's foot, shared by the scaffold landing and the shell host: the phone-only rain alert with a take-back,
/// and Tess's walk line (nothing written, no place named).
@MainActor
enum LookoutActions {
    /// The foot's word when there is no forecast: "Allow" or "Try again".
    nonisolated static let allowID = "allow"

    static func allow() {
        Task { await LiveWeather.shared.allow() }
    }

    static func toggleAlert(changed: @escaping (Bool) -> Void) {
        let was = WeatherRainAlert.isOn()
        WeatherRainAlert.set(!was)
        changed(!was)
        replan(askFirst: !was)
        TessVoice.shared.say(WeatherRainAlert.receipt(on: !was), takeBack: {
            WeatherRainAlert.set(was)
            changed(was)
            replan()
        })
    }

    /// The switch moved: plans the next notice from the live forecast, or clears it.
    private static func replan(askFirst: Bool = false) {
        Task { await RainAlert.shared.plan(from: LiveWeather.shared.current(now: .now), askFirst: askFirst) }
    }

    /// Ask has no page of its own yet: Tess says how to reach her.
    static func ask(_ door: String?) {
        let name = door.flatMap(WeatherDoor.init(rawValue:))?.name ?? "the weather"
        TessVoice.shared.say("Hold me and ask about \(name.lowercased())")
    }

    static func walk(_ snapshot: WeatherSnapshot) {
        TessVoice.shared.say(WeatherWords.walkLine(snapshot))
    }
}

/// Lookout opened through the standing shell (`-shellRoom lookout` on the simulator): the sky plate is the page
/// (`shellBackdrop`), the skypiece the keystone, and the page wears the plate's ink. Drops fall from the glass on
/// arrival (none under Reduce Motion).
struct LookoutShellHost: View {
    @Environment(\.colorScheme) private var scheme
    @State private var navigator = ShellNavigator(root: .landing(LookoutRoomContent.room))
    @State private var alertOn = WeatherRainAlert.isOn()
    @State private var detail: LookoutDetail?
    @State private var glass = LookoutGlass()

    var body: some View {
        let facts = LookoutRoomContent.Facts(snapshot: LiveWeather.shared.snapshot(now: Self.minute(AppClock.now)),
                                             alertOn: alertOn)
        let snapshot = facts.snapshot
        let night = facts.night
        ShellView(room: LookoutRoomContent(facts: facts), navigator: navigator, accent: WeatherAccent.room,
                  act: { handle($0, facts) })
            .environment(\.shellScene) { _ in
                AnyView(LookoutGlassKeystone(glass: glass, night: night, focus: LookoutRouting.focus(navigator.route)))
            }
            .environment(\.keystoneLine) { glass.line }
            .environment(\.shellBackdrop, AnyView(LookoutNightSky(
                glass: glass, plates: facts.plates(dark: scheme == .dark),
                fallback: AnyView(LookoutSkyView(kind: snapshot.kind, now: snapshot.now))
            )))
            .environment(\.doorSummaryStyle, .fog)
            .environment(\.shellGlyphRoom, .lookout)
            // Every sky is graded for light ink, so the page wears the dark scheme over it.
            .environment(\.colorScheme, .dark)
            .overlay {
                if WeatherWords.isWet(snapshot.kind) {
                    LookoutDropHandover()
                }
            }
            .onAppear {
                glass.open = {
                    guard !glass.night.points.isEmpty else { return }
                    LookoutRouting.hours(navigator)
                }
            }
            .modifier(LiveWeatherLife())
            .sheet(item: $detail) { LookoutDetailPage(detail: $0) }
        #if DEBUG
            .task { await walkForStills() }
        #endif
    }

    /// The snapshot is read to the minute, so the screen holds still between minutes.
    static func minute(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }

    #if DEBUG
        /// `-shellDoor hours` (simulator only, LaunchFlags): opens that door 2 s after launch; `-shellBack` comes back.
        private func walkForStills() async {
            guard let door = LaunchFlags.value(after: "-shellDoor") else { return }
            try? await Task.sleep(for: .seconds(2))
            navigator.push(.door(LookoutRoomContent.room, door))
            guard LaunchFlags.has("-shellBack") else { return }
            try? await Task.sleep(for: .seconds(3))
            navigator.pop()
        }
    #endif

    private func handle(_ intent: ShellIntent, _ facts: LookoutRoomContent.Facts) {
        switch intent {
        case .done, .notNow:
            break
        case .back:
            navigator.pop()
        case let .openDoor(id):
            navigator.push(.door(LookoutRoomContent.room, id))
        case let .openItem(id):
            LookoutRouting.open(id, navigator: navigator, facts: facts)
        case .action("hours"):
            navigator.push(.door(LookoutRoomContent.room, "hours"))
        case .action(LookoutActions.allowID):
            LookoutActions.allow()
        case .action("walk"):
            LookoutActions.walk(facts.snapshot)
        case .action("ask"):
            LookoutActions.ask(navigator.route.door)
        case .action:
            LookoutActions.toggleAlert { alertOn = $0 }
        }
    }
}

/// What a tap on a card or row does in the Lookout: a widget card opens its door; a door page row opens its item page
/// (level 2); an item page's sibling replaces it.
@MainActor
enum LookoutRouting {
    static func open(_ id: String, navigator: ShellNavigator, facts: LookoutRoomContent.Facts) {
        let route = navigator.route
        guard id != LookoutTess.skyID else { return hours(navigator) }
        switch route.level {
        case 0: navigator.push(.door(route.room, facts.door(forItem: id).rawValue))
        case 1: navigator.push(.item(route.room, route.door ?? "hours", id))
        default: navigator.replace(.item(route.room, route.door ?? "hours", id))
        }
    }

    /// The sky opens the hours, as a tap on it does; from an hour's page that is one level up.
    static func hours(_ navigator: ShellNavigator) {
        let route = navigator.route
        guard route.level < 2 || route.door != "hours" else { return navigator.pop() }
        if route.level == 2 {
            navigator.pop()
        }
        let hours = ShellRoute.door(route.room, "hours")
        guard navigator.route != hours else { return }
        navigator.route.level == 0 ? navigator.push(hours) : navigator.replace(hours)
    }

    /// The hour whose page is open, by its place on the glass, where the first is now.
    static func focus(_ route: ShellRoute?) -> Int? {
        hour(route?.item)
    }

    /// The same for an hour's row, by its id.
    static func hour(_ id: String?) -> Int? {
        guard let parts = id?.split(separator: "."), parts.count == 2, parts[0] == "hours",
              let index = Int(parts[1]) else { return nil }
        return index + 1
    }
}
