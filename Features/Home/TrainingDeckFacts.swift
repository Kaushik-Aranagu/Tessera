import SwiftUI
import TesseraCore

// What Deck (the Training landing, sheets 258 and 283) writes on the blackboard and shows in the masthead and the
// widget. Built from the same facts as the doors; nothing here draws. Private routines read "Private workout".

/// One day of the week on the board: its letter, a chalk tick when trained, a chalk line under today.
struct BoardDay: Equatable, Identifiable {
    let id: Int
    let letter: String
    let done: Bool
    let isToday: Bool
    /// The first lift of the day's finished workout, so the day's row on the This week page opens that lift; nil on
    /// a day with nothing done or a private workout.
    var liftID: UUID?
    var liftName: String?
}

/// A best written small along the bottom of the board; tapping its number opens the lift.
struct BoardBest: Equatable, Identifiable {
    let id: UUID
    let lift: String
    let number: String
}

/// Everything the blackboard says (sheet 258 "Plan" fill).
struct TrainingBoard: Equatable {
    /// "Push A today" / "Rest today" / "Push A done": the large top line; tap opens today's workout.
    var headline: String
    /// "Bench Press opens at 80 kg.": the detail line under it.
    var detail: String
    var week: [BoardDay]
    var bests: [BoardBest]
    /// The split the headline belongs to, for a later colored chalk (241); the board stays near-white for now.
    var split: TrainingSplit?

    /// The headline cut on whole words to at most `limit` characters (the board never wraps or ellipsizes).
    static func fitted(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        for form in FitLine.cuts(text) where form.count <= limit {
            return form
        }
        return String(text.prefix(limit))
    }
}

/// Deck's masthead and widget content.
struct TrainingDeckFacts: Equatable {
    let board: TrainingBoard
    /// The vertical switcher: the plan's routines by name (private ones as "Private workout").
    let routineWords: [String]
    /// Two needs lines for each across word: Today, This week, This month.
    let needs: [[String]]
    let widget: [WidgetItem]

    static let across = ["Today", "This week", "This month"]

    /// The longest form that fits a needs line (about 20 characters at 15 pt in 150 pt); the last form otherwise.
    static func pick(_ forms: [String], limit: Int = 20) -> String {
        let usable = forms.filter { !$0.isEmpty }
        return usable.first { $0.count <= limit } ?? usable.last ?? ""
    }

    /// "2 to go" or "Week done" or "No plan days": never a counter.
    static func leftWords(done: Int, perWeek: Int) -> String {
        guard perWeek > 0 else { return done > 0 ? "Trained this week" : "No plan days" }
        let left = max(perWeek - done, 0)
        return left == 0 ? "Week done" : "\(left) to go"
    }
}

@MainActor
extension TrainingDeckFacts {
    /// The board's week: a letter per day, done or not, and (for a done day) the first lift of its first finished,
    /// non-private workout, so the day's row can open that lift.
    static func boardDays(_ week: [WeekDay], today: Date, letters: [String], store: ObjectStore,
                          calendar: Calendar) -> [BoardDay]
    {
        func shown(_ title: String) -> String {
            ObjectPrivacy.routineTitle(title, in: store)
        }
        return week.enumerated().map { index, slot in
            // The day's first finished, non-private workout names the lift its row opens.
            let lift = slot.done.lazy
                .filter { shown($0.title) != ObjectPrivacy.routineLabel }
                .compactMap { summary in
                    summary.workout.orderedChildren.lazy.filter { !$0.isDeleted }
                        .compactMap { store.linkedClass("exercise", of: $0) }
                        .first { !ObjectPrivacy.isPrivateWord($0.name, in: store) }
                }
                .first
            return BoardDay(id: index, letter: letters[calendar.component(.weekday, from: slot.day) - 1],
                            done: !slot.done.isEmpty, isToday: slot.day == today,
                            liftID: lift?.id, liftName: lift.map { TrainingWallFacts.lift($0.name) })
        }
    }

    static func load(_ model: AppModel, wall: TrainingWallFacts, now: Date = AppClock.now,
                     calendar: Calendar = .current) -> TrainingDeckFacts
    {
        let store = model.store
        func shown(_ title: String) -> String {
            ObjectPrivacy.routineTitle(title, in: store)
        }
        let plan = model.plan
        let perWeek = NowPage.sessionsPerWeek(model: model, plan: plan) ?? 0
        let week = model.ledger.week(containing: now, plan: plan, now: now,
                                     sessionsPerWeek: perWeek > 0 ? perWeek : nil, calendar: calendar)
        let today = TesseraDay(calendar: calendar).today(now)
        let letters = calendar.veryShortWeekdaySymbols
        let days = boardDays(week, today: today, letters: letters, store: store, calendar: calendar)
        let doneDays = days.filter(\.done).count

        // Bests from the lifts that have them, newest lifts first.
        var bests: [BoardBest] = []
        for exercise in ExerciseLibraryList.groups(model).flatMap(\.exercises) {
            guard !ObjectPrivacy.isPrivateWord(exercise.name, in: store),
                  let best = model.ledger.bestSet(of: exercise), best.weight > 0 else { continue }
            bests.append(BoardBest(id: exercise.id, lift: TrainingWallFacts.lift(exercise.name),
                                   number: Format.mass(best.weight)))
        }
        bests = Array(bests.prefix(3))

        let headline: String
        var split: TrainingSplit?
        switch wall.day {
        case let .ready(name, _, _):
            headline = "\(name) today"
            split = TrainingSplit(name: name)
        case let .running(name, _):
            headline = "\(name) under way"
            split = TrainingSplit(name: name)
        case let .done(name, _):
            headline = "\(name) done"
        case .rest:
            headline = "Rest today"
        case .nothing:
            headline = "No plan yet"
        }
        let detail = wall.brief?.text ?? TrainingDeckFacts.leftWords(done: doneDays, perWeek: perWeek)
        let board = TrainingBoard(headline: TrainingBoard.fitted(headline, limit: 24),
                                  detail: TrainingBoard.fitted(detail, limit: 38),
                                  week: days, bests: bests, split: split)

        var routineWords: [String] = []
        for routine in plan.map({ store.linkedObjects("routines", of: $0) })?.filter({ !$0.isDeleted }) ?? [] {
            let name = shown(routine.title)
            if !routineWords.contains(name) {
                routineWords.append(name)
            }
        }

        // The month so far, from finished workouts day by day.
        let monthStart = calendar.dateInterval(of: .month, for: now)?.start ?? now
        var monthCount = 0
        var cursor = today
        while cursor >= monthStart {
            monthCount += model.finishedWorkouts(on: cursor).count
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }

        let left = leftWords(done: doneDays, perWeek: perWeek)
        let state = wall.stateLine
        let bestLine = bests.first.map { "\($0.lift) best \($0.number)" } ?? "No bests yet"
        // Needs lines are 150 pt wide: each takes the longest of its own written forms that fits about 20
        // characters, so a sentence is never cut mid-thought ("Rest today. Next").
        let briefForms = wall.brief.map { [$0.text, $0.name] } ?? []
        let needs: [[String]] = [
            [pick(state), pick(briefForms + [left])],
            [doneDays == 0 ? "Nothing yet" : "\(doneDays) \(doneDays == 1 ? "day" : "days") trained", left],
            [monthCount == 0 ? "Nothing yet" : "\(monthCount) this month", pick([bestLine, bests.first?.lift ?? ""])],
        ]

        let widget = widget(model, lifts: wall.words, now: now, calendar: calendar)
        return TrainingDeckFacts(board: board, routineWords: routineWords, needs: needs, widget: widget)
    }

    /// The widget looks back: tonight's workout already stands on the bar and under Today, so it is never here.
    static func widget(_ model: AppModel, lifts: [WallWord], now: Date, calendar: Calendar) -> [WidgetItem] {
        let blue = Theme.Colors.Accent.training
        let back = model.ledger.lookBack(now: now, calendar: calendar)
        guard back.workouts > 0 else {
            return [WidgetItem(id: "week", header: "Try saying", big: "Bench 60 for 8", middle: "Tess writes it down",
                               small: "Any lift, weight first, then reps", bigColor: blue, strikeable: false,
                               face: .deck, smallShort: "Weight, then reps")]
        }
        // How much work it was goes last, unless the line above already says it.
        let sets = "\(back.sets) \(back.sets == 1 ? "set" : "sets")"
        var widget = [WidgetItem(
            id: "week", header: "Last four weeks", big: "\(back.workouts)", bigIsNumber: true,
            unit: back.workouts == 1 ? "workout" : "workouts", middle: backLine(back),
            small: back.more == nil ? "Tap for this week" : "\(sets) in all",
            bigColor: blue, strikeable: false, face: .deck,
            smallShort: back.more == nil ? "Tap for this week" : "\(sets) in all"
        )]
        // The lift done most lately that has a new best in its last three workouts.
        let ids = lifts.compactMap { word -> UUID? in
            if case let .exercise(id)? = TrainingWallTarget(id: word.id) {
                return id
            }
            return nil
        }
        let exercises = ids.compactMap { model.store.classDef(id: $0) }
        let going = model.ledger.progress(of: exercises, now: now)
        if let climbing = exercises.first(where: { going[$0.id]?.direction == .climbing }),
           let best = model.ledger.bestSet(of: climbing)
        {
            let date = model.ledger.sessions(of: climbing)
                .first { $0.sets.contains { $0.id == best.id } }?.date
            let ago = date.flatMap { DeckSets.ago($0, now: now, calendar: calendar) }
            let line = bestLine(weight: best.weight, reps: best.reps)
            widget.append(WidgetItem(
                id: "best:\(climbing.id.uuidString)", header: "Going up", big: climbing.name, middle: "Best is \(line)",
                small: ago.map { "Lifted \($0)" } ?? "Tap for its sets", bigColor: blue, strikeable: false,
                face: .deck, middleShort: line, smallShort: ago.map { $0.prefix(1).uppercased() + $0.dropFirst() },
                bigShort: shortName(climbing.name,
                                    aliases: model.store.classValue("aliases", of: climbing)?.stringValue ?? "",
                                    isPrivate: { ObjectPrivacy.isPrivateWord($0, in: model.store) })
            ))
        }
        return widget
    }

    /// "82.5 kg for 8", or "12 reps" with no weight added.
    static func bestLine(weight: Double, reps: Double) -> String {
        let count = DeckSets.repsText(reps)
        return weight > 0 ? "\(Format.mass(weight)) for \(count)" : "\(count) \(count == "1" ? "rep" : "reps")"
    }

    /// Another name the lift really goes by, for one too long for the line: "Close-Grip Bench", "Side Raise". Never
    /// bare letters ("CGBP"), and nil for a name that fits (17 letters, at the size the kit steps down to).
    static func shortName(_ name: String, aliases: String, isPrivate: (String) -> Bool = { _ in false }) -> String? {
        guard name.count > 17 else { return nil }
        return aliases.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.contains(" ") && $0.count <= 17 && !isPrivate($0) }
    }

    /// "Two more than the four before", else how much work it was. Fewer than before is left unsaid.
    static func backLine(_ back: LookBack) -> String {
        guard let more = back.more else {
            return "\(back.sets) \(back.sets == 1 ? "set" : "sets") in all"
        }
        let word = SpokenTime.number(more)
        return "\(word.prefix(1).uppercased())\(word.dropFirst()) more than the four before"
    }
}
