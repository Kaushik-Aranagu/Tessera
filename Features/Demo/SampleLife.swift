import Foundation
import TesseraCore

/// Sample data for the Deck, the Watch and the Purse: eight weeks of the starter plan, a few weeks of tended routines,
/// and four months of money with bills,
/// saving goals, debts and two indices. Only ever called on `SampleData`'s in-memory store, never his; every name and
/// amount is made up. The actions' own rules apply, but in one go and with no log: nobody undoes a sample.
@MainActor
final class SampleLife {
    private let model: AppModel
    private let now: Date
    private let calendar: Calendar
    private var transaction: Transaction

    init(model: AppModel, now: Date, calendar: Calendar = .current) {
        self.model = model
        self.now = now
        self.calendar = calendar
        transaction = Transaction(store: model.store, classes: model.classes, now: now, calendar: calendar)
    }

    func seed() {
        seedRoutines()
        seedMoney()
    }

    private func run<A: EngineAction>(_ action: A) -> A.Output? {
        try? action.apply(&transaction)
    }

    /// `hour`:`minute` on the Tessera day `back` days ago.
    private func moment(daysAgo back: Int, _ hour: Int, _ minute: Int) -> Date {
        let today = TesseraDay(calendar: calendar).today(now)
        let day = calendar.date(byAdding: .day, value: -back, to: today) ?? today
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    // MARK: Training

    /// Eight weeks of the starter plan's own six routines, six workouts a week, ending yesterday on the
    /// sixth so the first is next. Each was done in the last week but the fifth, which has waited a month: one that needs care among
    /// five that don't.
    func seedTraining() {
        nameDays()
        let week: [(key: String, back: Int)] = [("pushA", 7), ("pullA", 5), ("legsA", 4), ("pushB", 3), ("pullB", 2),
                                                ("legsB", 1)]
        for weeksAgo in (0 ..< 8).reversed() {
            for (key, back) in week where key != "pullB" || weeksAgo >= 4 {
                train(key, daysAgo: back + weeksAgo * 7, weeksAgo: weeksAgo)
            }
        }
    }

    /// The six days' names, as Tess would give them. The sample is made again at every launch, so without these the
    /// phone's model named the days again each time, and "Push A" changed under his eyes a few seconds in.
    static let dayNames = [
        "pushA": "Chest and arms", "pullA": "Back and biceps", "legsA": "Heavy legs",
        "pushB": "Press day", "pullB": "Upper back", "legsB": "Deadlifts and legs",
    ]

    /// Marked as a model's names, which are never improved; a day whose exercises he changes is still named again.
    private func nameDays() {
        for (key, name) in Self.dayNames.sorted(by: { $0.key < $1.key }) {
            _ = run(ApplyDayName(routine: SystemCatalog.stableID("starter.routine.\(key)"), name: name,
                                 source: DayNames.byModel))
        }
    }

    /// Kilograms for each lift's last week; every week before is a little lighter.
    private static let loads: [String: [Double]] = [
        "pushA": [82.5, 47.5, 26, 10, 25], "pullA": [67.5, 55, 50, 20, 14], "legsA": [97.5, 82.5, 140, 40, 60],
        "pushB": [50, 28, 0, 7.5, 20], "pullB": [0, 30, 26, 35, 16], "legsB": [120, 70, 18, 45, 40],
    ]

    /// One finished workout from a starter routine, each slot's sets inside its own rep range.
    private func train(_ key: String, daysAgo back: Int, weeksAgo: Int) {
        let store = model.store
        guard let routine = store.object(id: SystemCatalog.stableID("starter.routine.\(key)")),
              let loads = Self.loads[key], let workoutClass = model.classDef(.workout),
              let entryClass = model.classDef(.exerciseEntry), let setClass = model.classDef(.set) else { return }
        let start = moment(daysAgo: back, 18, 5 + back * 7 % 25)
        let workout = store.create(workoutClass, title: routine.title)
        workout.createdAt = start
        try? store.set("startedAt", to: .date(start), on: workout)
        try? store.set("endedAt", to: .date(start.addingTimeInterval(Double(52 + back % 9) * 60)), on: workout)
        try? store.setLinks("routine", on: workout, to: [routine])
        for (index, slot) in routine.orderedChildren.enumerated() where loads.indices.contains(index) {
            guard let exercise = store.linkedClass("exercise", of: slot) else { continue }
            let entry = store.create(entryClass, parent: workout)
            entry.sortIndex = index
            try? store.setClassLink("exercise", on: entry, to: exercise)
            try? store.setLinks("slot", on: entry, to: [slot])
            let low = store.number("repMin", of: slot) ?? 8, high = store.number("repMax", of: slot) ?? 12
            let step = loads[index] >= 40 ? 2.5 : loads[index] >= 14 ? 1 : 0
            for number in 0 ..< Int(store.number("sets", of: slot) ?? 3) {
                let set = store.create(setClass, parent: entry)
                set.sortIndex = number
                try? store.set("weight", to: .mass(loads[index] - step * Double(weeksAgo)), on: set)
                try? store.set("reps", to: .number(max(low, high - Double(number + weeksAgo % 2))), on: set)
                try? store.set("loggedAt", to: .date(start.addingTimeInterval(Double(index * 10 + number * 3) * 60)),
                               on: set)
            }
        }
    }

    // MARK: Routines

    /// Four small routines over four weeks, each a little uneven, as real ones are. Nothing is tended ahead of now.
    private func seedRoutines() {
        plant("Journal", grove: "mind", at: (21, 30), quiet: [3, 9, 16, 17, 24])
        plant("Read", grove: "mind", at: (22, 0), quiet: [2, 5, 11, 12, 18, 22, 25], minutes: 20)
        plant("Stretch", grove: "body", at: (7, 10), quiet: [6, 13, 20], minutes: 10)
        plant("Tidy", grove: "home", at: (18, 30), quiet: [], weekday: 7)
    }

    /// `quiet` days have no run; with a weekday, only that day has one.
    private func plant(_ name: String, grove: String, at time: (hour: Int, minute: Int), quiet: Set<Int>,
                       weekday: Int? = nil, minutes: Int? = nil)
    {
        guard let routine = run(PlantRoutine(name: name, weekdays: weekday.map(String.init), grove: grove)) else {
            return
        }
        if let minutes {
            _ = run(AddRoutineStep(parent: routine.id, title: name, minutes: minutes))
        }
        for back in (0 ... (weekday == nil ? 27 : 55)).reversed() where !quiet.contains(back) {
            let when = moment(daysAgo: back, time.hour, (time.minute + back * 7 % 20) % 60)
            guard when <= now, weekday.map({ calendar.component(.weekday, from: when) == $0 }) ?? true else { continue }
            _ = run(TendRoutine(routine: routine.id, at: when))
        }
    }

    // MARK: Money

    private func seedMoney() {
        guard let checking = run(CreatePool(name: "Checking", currency: "USD", source: "Paycheck", kind: "account",
                                            opening: "2400")),
            let japan = run(CreatePool(name: "Japan", currency: "USD", kind: "saving", opening: "1600")),
            let rainy = run(CreatePool(name: "Rainy day", currency: "USD", kind: "saving", opening: "1400"))
        else { return }
        let start = moment(daysAgo: 126, 9, 0)
        // Rent is a few days off and the phone comes sooner, so both sit ahead on any day the switch goes on.
        let rent = run(AddBill(name: "Rent", amount: "1450", day: day(ahead: 5), pool: checking.id, from: start))
        let phone = run(AddBill(name: "Phone", amount: "45", day: day(ahead: 2), pool: checking.id, from: start))
        let car = run(AddDebt(name: "Car loan", balance: "7480", monthly: "320", day: day(ahead: 9),
                              endsOn: calendar.date(byAdding: .month, value: 26, to: now), from: start))
        let india = run(AddDebt(name: "India loan", balance: "3680", monthly: "280", day: day(ahead: 12),
                                endsOn: calendar.date(byAdding: .month, value: 14, to: now), from: start))
        _ = run(AddDebt(name: "Card", balance: "0", paidInFull: true, from: start))

        // Money in on the 1st and the 15th, and a share of it put away the day after the 1st.
        for back in (0 ... 4).reversed() {
            for (date, amount) in [(1, "2150"), (15, "2150")] {
                guard let when = monthDay(back, date), when >= start, when <= now else { continue }
                _ = run(LogInflow(amount: amount, pool: checking.id, source: "paycheck", at: when))
            }
            guard let when = monthDay(back, 2), when >= start, when <= now else { continue }
            _ = run(LogMove(from: checking.id, to: japan.id, sent: "300", arrived: "300", at: when))
            _ = run(LogMove(from: checking.id, to: rainy.id, sent: "150", arrived: "150", at: when))
        }
        _ = run(SetSavingGoal(pool: japan.id, target: "4200", by: calendar.date(byAdding: .month, value: 5, to: now),
                              monthly: "300", day: 2, from: start))

        // What came due before today is paid on its day.
        let plan = MoneyPlan(store: model.store, classes: model.classes, now: now, calendar: calendar)
        for back in (0 ... 4).reversed() {
            guard let month = monthDay(back, 15) else { continue }
            for due in plan.dues(monthOf: month) where due.due < TesseraDay(calendar: calendar).start(of: now) {
                let when = due.due.addingTimeInterval(5 * 3600)
                if due.id == rent?.id || due.id == phone?.id {
                    _ = run(PayBill(bill: due.id, at: when, due: due.due))
                } else if due.id == car?.id || due.id == india?.id {
                    _ = run(PayDebt(debt: due.id, pool: checking.id, at: when))
                }
            }
        }
        seedSpends(from: checking)
        _ = run(MakeIndex(name: "India", rule: MoneyRule(words: ["family"], debts: india.map { [$0.id] })))
        _ = run(MakeIndex(name: "Badminton", rule: MoneyRule(words: ["badminton"])))
    }

    /// Everyday spends from a week ago back four months, so three full ones stand behind this one: the last week is the
    /// sample's own five.
    private func seedSpends(from pool: ObjectRecord) {
        let weekly: [(note: String, amounts: [String], every: Int, offset: Int)] = [
            ("groceries", ["78.40", "64.15", "91.20", "70.05"], 7, 9),
            ("coffee", ["5.25", "4.75", "6.10"], 5, 8),
            ("lunch", ["13.80", "11.50", "15.25"], 6, 10),
            ("dinner with friends", ["48.60", "36.20", "54.00"], 13, 11),
            ("gas", ["38.40", "41.10"], 14, 12),
            ("badminton courts", ["15", "15", "12"], 11, 9),
            ("family in India", ["400"], 30, 14),
        ]
        for (note, amounts, every, offset) in weekly {
            for (index, back) in stride(from: offset, through: 124, by: every).enumerated() {
                let typed = amounts[index % amounts.count]
                _ = run(LogSpend(amount: Double(typed) ?? 0, typed: "$\(typed)", currency: "USD", note: note,
                                 spentAt: moment(daysAgo: back, 12 + index % 7, index * 11 % 60), pool: pool.id))
            }
        }
    }

    /// The day of the month `days` from now, kept to 28 so every month has it.
    private func day(ahead days: Int) -> Int {
        min(calendar.component(.day, from: moment(daysAgo: -days, 12, 0)), 28)
    }

    /// Nine in the morning on a day of the month `back` months ago.
    private func monthDay(_ back: Int, _ day: Int) -> Date? {
        guard let middle = calendar.dateInterval(of: .month, for: now)?.start.addingTimeInterval(14 * 86400),
              let month = calendar.date(byAdding: .month, value: -back, to: middle) else { return nil }
        var parts = calendar.dateComponents([.year, .month], from: month)
        parts.day = day
        parts.hour = 9
        return calendar.date(from: parts)
    }
}
