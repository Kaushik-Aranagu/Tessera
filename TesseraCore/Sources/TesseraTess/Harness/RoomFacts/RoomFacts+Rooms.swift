import Foundation
import TesseraCore

/// Each room's lines. The figures come from the room's own engine functions; only the words are here.
extension RoomFacts {
    // MARK: Bridge

    func today() -> [Line] {
        let items = TaskList(store: store, classes: classes).today(now, calendar: calendar)
        let open = items.filter { !$0.isDone }
        guard !items.isEmpty else { return [Line("nothing on today's list")] }
        var lines: [Line] = []
        if open.isEmpty {
            lines.append(Line("everything on today's list is done (\(items.count))"))
        } else {
            let fresh = open.filter { !$0.isCarriedOver }
            let named = (fresh + open.filter(\.isCarriedOver)).map { item -> (String, Taint) in
                let name = name(item.task)
                guard let when = item.when, !item.isCarriedOver, hasTime(when) else { return (name.text, name.taint) }
                return ("\(name.text) at \(clock(when))", name.taint)
            }
            let shown = named.prefix(Self.maxNames).contains { $0.1 == .deviceOnly }
            lines.append(Line("\(open.count) still open today: \(Self.list(named.map(\.0)))",
                              shown ? .deviceOnly : .claudeSafe))
            let done = items.count - open.count, carried = open.count(where: \.isCarriedOver)
            lines.append(Line("\(done) done today" + (carried > 0 ? ", \(carried) left from earlier days" : "")))
        }
        return lines
    }

    /// A date with no time of day is midnight.
    private func hasTime(_ date: Date) -> Bool {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return parts.hour != 0 || parts.minute != 0
    }

    // MARK: Deck

    func training() -> [Line] {
        let stats = TrainingStats(store: store, classes: classes)
        let plan = store.activePlan(classes: classes)
        var lines: [Line] = []
        if let open = ProcessTable(engine: engine).openWorkout() {
            lines.append(Line("a workout is " + (open.state == .running ? "running" : "set aside, not finished")
                    + (open.startedAt.map { ", started \(day($0)) at \(clock($0))" } ?? "")))
        }
        let facts = stats.landingFacts(plan: plan, now: now, calendar: calendar)
        let doneToday = facts.marks.indices.contains(weekday) && facts.marks[weekday] == .done
        if doneToday {
            lines.append(Line("today's workout is done"))
        } else if plan == nil {
            lines.append(Line("no training plan is set up"))
        } else if facts.isRestDay {
            lines.append(Line("today is a rest day"))
        } else if let routine = facts.routine {
            var text = "today's workout is \(Self.short(routine))"
            if let minutes = facts.minutes {
                text += ", usually \(HouseTime.minutes(minutes))"
            }
            if let opener = facts.opener {
                text += ", opening with \(opener.exercise) at \(ExpertisePack.number(opener.weightKg)) kg"
            }
            lines.append(Line(text, facts.isPrivate ? .deviceOnly : .claudeSafe))
        } else {
            lines.append(Line("no workout is planned today"))
        }
        if plan != nil {
            let done = facts.marks.count { $0 == .done }
            let left = facts.marks.dropFirst(weekday).count { $0 == .today || $0 == .open }
            lines.append(Line("this week: \(done) workout\(done == 1 ? "" : "s") done, \(left) still planned"))
        }
        if let last = lastWorkout() {
            lines.append(Line("last workout: \(last.name.text), \(day(last.at))", last.name.taint))
        } else {
            lines.append(Line("no finished workout yet"))
        }
        return lines
    }

    /// Today's place in a week that starts on Monday.
    private var weekday: Int {
        (calendar.component(.weekday, from: TesseraDay(calendar: calendar).day(of: now)) + 5) % 7
    }

    private func lastWorkout() -> (name: (text: String, taint: Taint), at: Date)? {
        guard let workoutClass = classes[.workout] else { return nil }
        let ended = store.objects(of: workoutClass).compactMap { workout -> (ObjectRecord, Date)? in
            guard !workout.isDeleted, let at = store.value("endedAt", of: workout)?.dateValue, at <= now
            else { return nil }
            return (workout, store.value("startedAt", of: workout)?.dateValue ?? at)
        }
        return ended.max { $0.1 < $1.1 }.map { (name($0.0), $0.1) }
    }

    // MARK: Galley

    func kitchen() -> [Line] {
        let landing = KitchenLanding(store: store, classes: classes)
        var lines: [Line] = []
        let planned = plannedDishes()
        if planned.isEmpty {
            lines.append(Line("nothing is planned to cook today"))
        } else {
            lines.append(Line("planned to cook today: "
                    + Self.list(planned.map { "\($0.name.text) at \(clock($0.at))" }),
                planned.contains { $0.name.taint == .deviceOnly } ? .deviceOnly : .claudeSafe))
        }
        if let leftover = Leftovers.line(store: store, now: now, calendar: calendar) {
            lines.append(Line("leftovers: \(leftover.lowercased())"))
        }
        let toGet = landing.toGetCount()
        lines.append(Line(toGet == 0 ? "nothing on the groceries list" : "\(toGet) on the groceries list"))
        let ready = landing.coveredRecipes().map { name($0) }.filter { $0.taint == .claudeSafe }.map(\.text)
        lines.append(Line(ready.isEmpty ? "no saved recipe is fully covered by what is in the kitchen"
                : "can be cooked with what is in: \(Self.list(ready))"))
        return lines
    }

    private func plannedDishes() -> [(name: (text: String, taint: Taint), at: Date)] {
        guard let taskClass = classes[.task], let recipeClass = classes[.recipe] else { return [] }
        let house = TesseraDay(calendar: calendar)
        return store.objects(of: taskClass).compactMap { task -> (name: (text: String, taint: Taint), at: Date)? in
            guard !task.isDeleted, store.value("isDone", of: task) != .bool(true),
                  let at = store.value("startsAt", of: task)?.dateValue, house.isSameDay(at, now),
                  let recipe = store.linkedObjects("about", of: task).first(where: {
                      $0.classDef.map { ClassResolver.isSubclass($0, of: recipeClass) } ?? false
                  }) else { return nil }
            return (name(recipe), at)
        }.sorted { $0.at < $1.at }
    }

    // MARK: Watch

    func routines() -> [Line] {
        let part = HomeSentence.RoutinesPart.make(engine: engine, now: now, calendar: calendar)
        guard !part.facts.lines.isEmpty else { return [Line("no routines are set up")] }
        var lines: [Line] = []
        // Running or paused: its own sentence, with the step it is on.
        if let step = part.facts.top.step {
            lines.append(Line("\(part.facts.top.sentence.text), on \(step)"))
        }
        if let next = part.nextUsualStart, let name = part.nextRoutine {
            lines.append(Line("next: \(Self.short(name)), usually at \(clock(next))"))
        }
        lines.append(Line(part.facts.subtitle.text.lowercased()))
        return lines + part.facts.lines.map { Line($0) }
    }

    // MARK: Log

    func notes() -> [Line] {
        var lines: [Line] = []
        let notes = classes[.note].map { store.objects(of: $0).filter { !$0.isDeleted } } ?? []
        if let newest = notes.max(by: { $0.updatedAt < $1.updatedAt }) {
            let name = name(newest, store.value("body", of: newest)?.stringValue ?? newest.title)
            lines.append(Line("last note touched: \(name.text), \(day(newest.updatedAt)); \(notes.count) in all",
                              name.taint))
        } else {
            lines.append(Line("no notes yet"))
        }
        let contents = ListContents(store: store, classes: classes)
        // A reusable list nobody has started on isn't unfinished, and Groceries is the Galley's.
        let open = contents.lists().filter { !$0.isDeleted && $0.id != Groceries.listID }.compactMap { list in
            let items = contents.items(of: list), left = items.filter { !$0.isDone }
            let waiting = contents.isReusable(list) && left.count == items.count
            return left.isEmpty || waiting ? nil : (name: name(list), left: left.count, at: list.updatedAt)
        }.sorted { $0.at > $1.at }
        lines.append(open.isEmpty ? Line("no list is part done") : Line(
            "lists with something left: \(Self.list(open.map { "\($0.name.text) (\($0.left))" }))",
            open.prefix(Self.maxNames).contains { $0.name.taint == .deviceOnly } ? .deviceOnly : .claudeSafe
        ))
        let landing = ListsLanding(engine: engine)
        let due = landing.dueItems(now: now, calendar: calendar)
        if !due.isEmpty {
            lines.append(Line("due this week: \(Self.list(due.map { "\(Self.short($0.text)) (\($0.day))" }))",
                              due.contains(where: \.isPrivate) ? .deviceOnly : .claudeSafe))
        }
        return lines
    }

    // MARK: Lookout

    func weather() -> [Line] {
        guard let forecast else { return [Line("no forecast on the phone right now, so the weather isn't known")] }
        let facts = forecast.lookoutFacts(at: now, calendar: calendar)
        let present = forecast.hourly.last { $0.time <= now && now.timeIntervalSince($0.time) < 3600 }
        // The report's own "now" is as old as the report; after an hour the hour's forecast is nearer the truth.
        let fresh = now.timeIntervalSince(forecast.fetchedAt) < 3600
        let kind = fresh ? forecast.now.condition : present?.condition ?? forecast.now.condition
        let warm = fresh ? forecast.now.temperatureC : present?.temperatureC ?? forecast.now.temperatureC
        let felt = fresh ? forecast.now.apparentC : present?.apparentC ?? forecast.now.apparentC
        var text = "now \(degrees(warm)), \(Self.words(kind))"
        if abs(felt - warm) >= 2 {
            text += ", feels like \(degrees(felt))"
        }
        var lines = [Line(text)]

        if kind.isPrecipitation {
            let dry = forecast.hourly.first { $0.time > now && !$0.condition.isPrecipitation }
            lines.append(Line(dry.map { "it should stop around \(hour($0.time))" } ?? "no dry hour in the forecast"))
        } else if let next = forecast.nextPrecipitation(after: now) {
            lines.append(Line("\(Self.words(next.condition)) from about \(hour(next.time)), "
                    + "\(next.precipitationChance)% chance"))
        } else {
            lines.append(Line("no rain or snow in the next two days"))
        }
        for warning in forecast.warnings.prefix(1) {
            lines.append(Line("warning: \(warning.word.lowercased())"))
        }
        let today = calendar.startOfDay(for: now)
        for ahead in forecast.daily.filter({ calendar.startOfDay(for: $0.date) >= today }).prefix(2) {
            lines.append(Line("\(calendarDay(ahead.date)): high \(degrees(ahead.highC)), low \(degrees(ahead.lowC)), "
                    + "\(Self.words(ahead.condition)), \(ahead.precipitationChance)% chance of rain or snow"))
        }
        if let sunset = facts.sunset, sunset > now {
            lines.append(Line("sunset at \(clock(sunset))"))
        }
        // The weather hints at where the person is, so strict keeps it on the phone.
        return lines.map { Line($0.text, .deviceOnly) }
    }

    private func hour(_ date: Date) -> String {
        calendar.isDate(date, inSameDayAs: now) ? clock(date) : "\(clock(date)) \(calendarDay(date))"
    }

    private func degrees(_ celsius: Double) -> String {
        fahrenheit ? "\(Int(WeatherUnits.fahrenheit(celsius).rounded()))°F" : "\(Int(celsius.rounded()))°C"
    }

    /// "heavyRain" as "heavy rain".
    static func words(_ condition: WeatherCondition) -> String {
        condition.rawValue.reduce(into: "") { $0 += $1.isUppercase ? " " + $1.lowercased() : String($1) }
    }

    // MARK: Purse

    /// Money goes to Claude (his Oct 27 rule), never under strict. Exact amounts; she rounds when she says them.
    func money() -> [Line] {
        let plan = MoneyPlan(store: store, classes: classes, now: now, calendar: calendar)
        func amount(_ value: Decimal, _ currency: String) -> String {
            PoolFormat.amount(value, currency: currency, text: true)
        }
        func due(_ item: MoneyPlan.Due) -> String {
            "\(Self.short(item.name)) \(amount(item.amount, item.currency)) \(calendarDay(item.due))"
        }
        var lines: [String] = []
        let today = TesseraDay(calendar: calendar).start(of: now)
        let late = plan.dues(monthOf: now).filter { !$0.isPaid && $0.due < today }
        if !late.isEmpty {
            lines.append("past due and not marked paid: \(Self.list(late.map(due)))")
        }
        let next = plan.nextDrops()
        if !next.isEmpty {
            lines.append("due next: \(Self.list(next.map(due)))")
        }
        if let month = plan.closing() {
            lines.append("this month: \(amount(month.spent, month.currency)) spent, "
                + "\(amount(month.stillYours, month.currency)) left, \(amount(month.billsLeft, month.currency)) of "
                + "bills still to pay; at this pace it ends at \(amount(month.closesAt, month.currency))")
        } else {
            let currency = plan.mainCurrency()
            let spent = PoolReport(store: store, classes: classes, now: now).monthSpends(calendar: calendar)[currency]
            lines.append("this month: \(spent.map { "\(amount($0, currency)) spent" } ?? "no spending logged"), and no "
                + "income logged, so what is left isn't known")
        }
        let totals = PoolReport(store: store, classes: classes, now: now).totals()
        if !totals.isEmpty {
            lines.append("in all pools: \(totals.map { amount($0.amount, $0.currency) }.joined(separator: " and "))")
        }
        if late.isEmpty, next.isEmpty {
            lines.append("no bill is waiting to be paid")
        }
        return lines.map { Line($0, .deviceOnly) }
    }

    // MARK: Body

    func body() -> [Line] {
        var lines: [String] = []
        if let night = newest(.sleepNight), let minutes = store.number("asleepMinutes", of: night.object) {
            let isLast = calendarDay(night.at) == "today"
            lines.append("asleep \(HouseTime.minutes(Int(minutes))) "
                + (isLast ? "last night" : "in the night ending \(calendarDay(night.at)); last night isn't known"))
        } else {
            lines.append("no sleep is known")
        }
        if let pulse = newest(.restingHeartRate), let rate = store.number("bpm", of: pulse.object) {
            lines.append("resting heart rate \(Int(rate.rounded())), \(calendarDay(pulse.at))")
        }
        if let steps = newest(.stepsDay), let count = store.number("count", of: steps.object) {
            lines.append("\(Int(count)) steps \(calendarDay(steps.at))")
        }
        return lines.map { Line($0, .deviceOnly) }
    }

    private func newest(_ key: SystemCatalog.Key) -> (object: ObjectRecord, at: Date)? {
        guard let classDef = classes[key] else { return nil }
        return store.objects(of: classDef).compactMap { object -> (object: ObjectRecord, at: Date)? in
            guard !object.isDeleted, let at = store.value("date", of: object)?.dateValue, at <= now else { return nil }
            return (object, at)
        }.max { $0.at < $1.at }
    }
}
