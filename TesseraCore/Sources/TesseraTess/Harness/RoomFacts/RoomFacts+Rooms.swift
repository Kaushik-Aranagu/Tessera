import Foundation
import TesseraCore

/// Each room's lines. The figures come from the room's own engine functions; only the words are here.
extension RoomFacts {
    // MARK: Bridge

    func today() -> [Line] {
        let items = TaskList(store: store, classes: classes).today(now, calendar: calendar)
        let open = items.filter { !$0.isDone }
        var lines = homeSays()
        guard !items.isEmpty else { return lines + [Line("nothing on today's list")] + tomorrow() }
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
        return lines + freeTime() + tomorrow()
    }

    /// What fits the time he has, as Home's slide shows it (sheet 429). A stretch that fits nothing new is left out.
    private func freeTime() -> [Line] {
        var last = ""
        let fits = OneThings.freeTime(engine: engine,
                                      facts: MosaicFacts.make(engine: engine, now: now, calendar: calendar),
                                      plan: store.activePlan(classes: classes), calendar: calendar)
            .compactMap { free -> String? in
                guard free.first != nil, free.names != last else { return nil }
                last = free.names
                return "\(free.minutes) min: \(free.names)"
            }
        return fits.isEmpty ? [] : [Line("what fits the time he has, by lengths he has shown: "
                + fits.joined(separator: "; "))]
    }

    /// What Home puts first, in Home's own order and words, so "what should I do now?" has one answer everywhere.
    /// `OneThings` has already masked what is private.
    private func homeSays() -> [Line] {
        let things = OneThings.ranked(
            engine: engine, facts: MosaicFacts.make(engine: engine, now: now, calendar: calendar),
            plan: store.activePlan(classes: classes),
            routines: HomeSentence.RoutinesPart.make(engine: engine, now: now, calendar: calendar),
            daysAway: daysAway, calendar: calendar
        )
        guard let first = things.first else { return [] }
        let words = [first.big, first.mid, first.small].filter { !$0.isEmpty }.joined(separator: ", ")
        var lines = [Line("first on Home: \(words)")]
        let after = things.dropFirst().prefix(3).map { [$0.big, $0.mid].filter { !$0.isEmpty }.joined(separator: ", ") }
        if !after.isEmpty {
            lines[0].text += "; then \(after.joined(separator: "; then "))"
        }
        // Three days, as Home counts being away.
        if daysAway >= 3 {
            lines.append(Line("he is back after \(daysAway) days; never say what he missed"))
        }
        return lines
    }

    private func tomorrow() -> [Line] {
        guard let next = calendar.date(byAdding: .day, value: 1, to: now) else { return [] }
        let timed = TaskList(store: store, classes: classes).today(next, calendar: calendar).compactMap { item in
            item.when.flatMap { !item.isDone && !item.isCarriedOver && hasTime($0) && $0 > now
                ? (task: item.task, at: $0) : nil
            }
        }
        guard let first = timed.min(by: { $0.at < $1.at }) else { return [Line("nothing with a time tomorrow")] }
        let name = name(first.task)
        return [Line("tomorrow starts with \(name.text) at \(clock(first.at))", name.taint)]
    }

    /// A date with no time of day is midnight.
    private func hasTime(_ date: Date) -> Bool {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return parts.hour != 0 || parts.minute != 0
    }

    // MARK: Deck

    func training() -> [Line] {
        let stats = TrainingStats(store: store, classes: classes)
        let ledger = stats.ledger
        let plan = store.activePlan(classes: classes)
        var lines: [Line] = []
        let open = ProcessTable(engine: engine).openWorkout()
        if let open {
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
                text += ", opening with \(opener.exercise), \(ExpertisePack.number(opener.weightKg)) kg planned"
            }
            lines.append(Line(text, facts.isPrivate ? .deviceOnly : .claudeSafe))
            if open == nil, let short = ledger.shortWorkout(plan: plan, now: now, calendar: calendar) {
                lines.append(Line("with ten minutes: \(short.name.lowercased()), \(short.sets) "
                        + "set\(short.sets == 1 ? "" : "s"), about \(short.minutes) min"))
            }
        } else {
            lines.append(Line("no workout is planned today"))
        }
        if plan != nil {
            let done = facts.marks.count { $0 == .done }
            let left = facts.marks.dropFirst(weekday).count { $0 == .today || $0 == .open }
            lines.append(Line("this week: \(done) workout\(done == 1 ? "" : "s") done, \(left) still planned"))
        }
        lines += lifts(plan.flatMap { ledger.dueToday(in: $0, now: now, calendar: calendar) }, ledger: ledger)
        let short = ledger.muscleWeek(plan: plan, now: now, calendar: calendar).short.prefix(3)
        if !short.isEmpty {
            // "room for", never "missed".
            lines.append(Line("muscles with room this week: " + short.map {
                "\($0.id) (\(TrainingSentences.ahead($0, now: now, calendar: calendar).lowercasedFirst))"
            }.joined(separator: ", ")))
        }
        if let last = lastWorkout() {
            let back = ledger.lookBack(now: now, calendar: calendar)
            var text = "last workout: \(last.name.text), \(day(last.at))"
            if back.workouts > 0 {
                text += "; \(back.workouts) in the last 4 weeks"
                    + (back.more.map { ", \($0) more than in the 4 before" } ?? "")
            }
            lines.append(Line(text, last.name.taint))
        } else {
            lines.append(Line("no finished workout yet"))
        }
        return lines
    }

    /// Today's lifts with their next weight and how each is going, and one thing to try on a stuck one. The evidence
    /// for it is thin, so it is given as an idea. The weights are what is planned: she once gave one as his best, since
    /// "near its best" stood beside it, so the line says what they are and no best is in it.
    private func lifts(_ routine: ObjectRecord?, ledger: TrainingLedger) -> [Line] {
        guard let routine, ObjectPrivacy.shownLabel(of: routine, in: store, classes: classes) == nil else { return [] }
        let slots = routine.orderedChildren.filter { !$0.isDeleted }.compactMap { slot in
            store.linkedClass("exercise", of: slot).flatMap {
                ObjectPrivacy.isPrivateWord($0.name, in: store) ? nil : (slot: slot, exercise: $0)
            }
        }.prefix(6)
        guard !slots.isEmpty else { return [] }
        let going = ledger.progress(of: slots.map(\.exercise), now: now)
        let each = slots.map { slot, exercise in
            let target = ledger.nextTarget(for: exercise, slot: slot)
            let weight = target.weight.map { $0 > 0 ? " \(ExpertisePack.number($0)) kg" : "" } ?? ""
            let how = going[exercise.id].map { progress in
                switch progress.direction {
                case .new: "too early to tell"
                case .steady, .stuck: "holding steady"
                default: TrainingSentences.progress(progress).lowercasedFirst
                }
            } ?? "not done yet"
            return "\(exercise.name)\(weight) × \(target.reps) (\(how))"
        }
        var lines = [Line("planned for today, not bests: \(each.joined(separator: ", "))")]
        let ideas = slots.compactMap { slot in
            going[slot.exercise.id]?.idea.map {
                "\(slot.exercise.name): \(TrainingSentences.idea($0, unit: .kilograms).lowercasedFirst)"
            }
        }
        if !ideas.isEmpty {
            lines.append(Line("an idea, not a rule: \(ideas.joined(separator: "; "))"))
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
                    + Self.list(planned.map { dish in
                        let needs = DinnerIdeas.needs(dish.id, store: store, classes: classes)
                        return "\(dish.name.text) at \(clock(dish.at))"
                            + (needs.map { " (\($0.lowercasedFirst))" } ?? "")
                    }),
                planned.contains { $0.name.taint == .deviceOnly } ? .deviceOnly : .claudeSafe))
        }
        // Only what happened to the food: nothing here says that it is safe.
        let first = EatFirst.rows(store: store, classes: classes, now: now, calendar: calendar)
        if !first.isEmpty {
            lines.append(Line("goes first: "
                    + Self.list(first.map { "\(Self.short($0.name)) (\($0.line.lowercasedFirst))" })))
        }
        let ideas = DinnerIdeas.rows(store: store, classes: classes, now: now, calendar: calendar)
        lines.append(ideas.isEmpty ? Line("no saved recipe can be cooked with what is in the kitchen")
            : Line("could be cooked tonight: " + ideas.prefix(3).map { idea in
                let minutes = idea.minutes.map { ", \($0) min" } ?? ""
                return "\(Self.short(idea.title)) (\(idea.reason.lowercasedFirst)\(minutes))"
            }.joined(separator: "; ")))
        let toGet = landing.toGetCount()
        lines.append(Line(toGet == 0 ? "nothing on the groceries list" : "\(toGet) on the groceries list"))
        let due = UsualBuys.rows(store: store, classes: classes, now: now, calendar: calendar)
        if !due.isEmpty {
            lines.append(Line("usually bought again by now: "
                    + Self.list(due.map { "\(Self.short($0.name)) (every \($0.every) days or so)" })))
        }
        return lines
    }

    private func plannedDishes() -> [(id: UUID, name: (text: String, taint: Taint), at: Date)] {
        guard let taskClass = classes[.task], let recipeClass = classes[.recipe] else { return [] }
        let house = TesseraDay(calendar: calendar)
        return store.objects(of: taskClass).compactMap { task -> (
            id: UUID,
            name: (text: String, taint: Taint),
            at: Date
        )? in
            guard !task.isDeleted, store.value("isDone", of: task) != .bool(true),
                  let at = store.value("startsAt", of: task)?.dateValue, house.isSameDay(at, now),
                  let recipe = store.linkedObjects("about", of: task).first(where: {
                      $0.classDef.map { ClassResolver.isSubclass($0, of: recipeClass) } ?? false
                  }) else { return nil }
            return (recipe.id, name(recipe), at)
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
        var lines = notesForToday()
        let notes = classes[.note].map { store.objects(of: $0).filter { !$0.isDeleted } } ?? []
        let last: Line
        if let newest = notes.max(by: { $0.updatedAt < $1.updatedAt }) {
            let name = name(newest, store.value("body", of: newest)?.stringValue ?? newest.title)
            last = Line("last note touched: \(name.text), \(day(newest.updatedAt)); \(notes.count) in all", name.taint)
        } else {
            last = Line("no notes yet")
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
        return lines + [last]
    }

    /// Notes about something that is on today: the bench press note on a bench day.
    private func notesForToday() -> [Line] {
        let training = ProcessTable(engine: engine).openWorkout()?.subject
            ?? store.activePlan(classes: classes).flatMap {
                TrainingLedger(store: store, classes: classes).dueToday(in: $0, now: now, calendar: calendar)
            }
        let back = NotesBack(store: store, classes: classes).today(training: training, now: now, calendar: calendar)
        guard !back.isEmpty else { return [] }
        let taints = back.map { row in store.object(id: row.id).map { name($0, row.words).taint } ?? .deviceOnly }
        return [Line("about something on today: " + back.map {
            "\(Self.short($0.thingName)), “\(Self.short($0.words))” (\(day($0.written)))"
        }.joined(separator: "; "), taints.contains(.deviceOnly) ? .deviceOnly : .claudeSafe)]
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
        text += "; \(rain(forecast, falling: kind.isPrecipitation))"
        let age = now.timeIntervalSince(forecast.fetchedAt)
        if age > 90 * 60 {
            text += " (a forecast from \(clock(forecast.fetchedAt)) \(calendarDay(forecast.fetchedAt)))"
        }
        var lines: [Line] = []
        if let alert = (forecast.alerts ?? []).filter({ $0.holds(at: now) }).max(by: { $0.severity < $1.severity }) {
            lines.append(Line("official: \(alert.name.lowercasedFirst)"
                    + (alert.starts.flatMap { $0 > now ? " from \(hour($0))" : nil } ?? "")
                    + (alert.ends.map { " until \(hour($0))" } ?? "")))
        }
        lines.append(Line(text))
        lines.append(Line(outside(forecast)))
        if let change = change(forecast) {
            lines.append(Line(change))
        }
        for warning in forecast.warnings.prefix(1) {
            lines.append(Line("warning: \(warning.word.lowercased())"))
        }
        let today = calendar.startOfDay(for: now)
        for ahead in forecast.daily.filter({ calendar.startOfDay(for: $0.date) >= today }).prefix(2) {
            lines.append(Line("\(calendarDay(ahead.date)): high \(degrees(ahead.highC)), low \(degrees(ahead.lowC)), "
                    + "\(Self.words(ahead.condition)), \(ahead.precipitationChance)% chance of rain or snow"))
        }
        var sky: [String] = []
        if let sunset = facts.sunset, sunset > now {
            sky.append("sunset at \(clock(sunset))")
        }
        if let sun = forecast.burningSun(on: now, calendar: calendar) {
            sky.append("the sun burns until \(clock(sun.end))")
        }
        if let air = forecast.airIndex(at: now) {
            sky.append("air quality index \(air)")
        }
        if !sky.isEmpty {
            lines.append(Line(sky.joined(separator: ", ")))
        }
        // The weather hints at where the person is, so strict keeps it on the phone.
        return lines.map { Line($0.text, .deviceOnly) }
    }

    /// To the quarter hour for the next two, then by the hour.
    private func rain(_ forecast: WeatherReport, falling: Bool) -> String {
        switch forecast.rainSoon(at: now) {
        case let .starts(at): return "\(fall(forecast, at)) from about \(hour(at))"
        case let .stops(at): return "it should stop around \(hour(at))"
        // No end within the quarter hours; the hours may show one.
        case .stays: return stops(forecast)
        case .dry, nil: break
        }
        if falling, forecast.rainSoon(at: now) == nil {
            return stops(forecast)
        }
        guard let next = forecast.nextPrecipitation(after: now) else { return "no rain or snow in the next two days" }
        return "\(Self.words(next.condition)) from about \(hour(next.time)), \(next.precipitationChance)% chance"
    }

    private func stops(_ forecast: WeatherReport) -> String {
        forecast.hourly.first { $0.time > now && !$0.condition.isPrecipitation }
            .map { "it should stop around \(hour($0.time))" } ?? "no dry hour in the forecast"
    }

    /// "light snow", from the hour a quarter falls in; "rain" when the hour doesn't say.
    private func fall(_ forecast: WeatherReport, _ date: Date) -> String {
        forecast.hourly.last { $0.time <= date && $0.condition.isPrecipitation }
            .flatMap { date.timeIntervalSince($0.time) < 3600 ? Self.words($0.condition) : nil } ?? "rain or snow"
    }

    /// The best stretch left today for a walk and for a run, or what keeps him in.
    private func outside(_ forecast: WeatherReport) -> String {
        func said(_ outing: Outing, _ name: String) -> String? {
            forecast.outside(outing, from: now, calendar: calendar).map { window in
                let flaws = window.flaws.map { "\($0)" }.joined(separator: ", ")
                return "\(name) \(clock(max(window.start, now))) to \(clock(window.end)), feels like "
                    + degrees(window.feelsC) + (flaws.isEmpty ? "" : " (not ideal: \(flaws))")
            }
        }
        let best = [said(.walk, "a walk"), said(.run, "a run")].compactMap(\.self)
        if !best.isEmpty {
            return "best left today for \(best.joined(separator: "; "))"
        }
        return forecast.whyInside(from: now, calendar: calendar).map { "no good hour outside left today: \($0)" }
            ?? "no daytime hour left today to be outside"
    }

    /// What moved since yesterday's forecast, else how today compares with yesterday.
    private func change(_ forecast: WeatherReport) -> String? {
        switch forecast.change(at: now) {
        case let .rainAdded(at): return "new since yesterday's forecast: rain around \(hour(at))"
        case .rainGone: return "yesterday's forecast had rain ahead, today's has none"
        case let .rainMoved(at, sooner):
            return "the rain moved to \(hour(at)), \(abs(sooner)) hours \(sooner > 0 ? "sooner" : "later") than "
                + "yesterday's forecast"
        case let .temperature(by):
            return "the forecast got \(gap(by)) \(by > 0 ? "warmer" : "colder") since yesterday"
        case nil: break
        }
        guard let day = forecast.againstYesterday(at: now, calendar: calendar),
              abs(day.highC) >= DayChange.noticeableC else { return nil }
        return "today's high feels \(gap(day.highC)) \(day.highC > 0 ? "warmer" : "colder") than yesterday's"
    }

    /// A difference in degrees, not a temperature.
    private func gap(_ celsius: Double) -> String {
        "\(Int((abs(celsius) * (fahrenheit ? 1.8 : 1)).rounded()))°"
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
        let late = plan.late()
        if !late.isEmpty {
            lines.append("past due and not marked paid: \(Self.list(late.map(due)))")
        }
        if let pay = untilPay(plan, amount: amount) {
            lines.append(pay)
        }
        let next = plan.bills().filter { bill in !late.contains { $0.id == bill.id } }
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
        lines += spending(plan, amount: amount)
        let totals = PoolReport(store: store, classes: classes, now: now).totals()
        if !totals.isEmpty {
            lines.append("in all pools: \(totals.map { amount($0.amount, $0.currency) }.joined(separator: " and "))")
        }
        if late.isEmpty, next.isEmpty {
            lines.append("no bill is waiting to be paid")
        }
        if plan.nextPay() == nil {
            lines.append("when the next pay comes isn't known")
        }
        return lines.map { Line($0, .deviceOnly) }
    }

    private func untilPay(_ plan: MoneyPlan, amount: (Decimal, String) -> String) -> String? {
        guard let pay = plan.nextPay() else { return nil }
        var text = "next pay: at least \(amount(pay.amount, pay.currency)) \(calendarDay(pay.day))"
        guard let until = plan.untilPay() else { return text + "; whether his money reaches it isn't known" }
        text += "; bills before it \(amount(until.billsTotal, pay.currency)), everyday spending about "
            + amount(until.everyday, pay.currency)
        return text + (until.left < 0 ? ", so it falls short by about \(amount(-until.left, pay.currency))"
            : ", which leaves about \(amount(until.left, pay.currency))")
    }

    /// Where the month's money went, and what repeats or changed its price. A kind is only the first word he wrote
    /// ("12 for lunch" is lunch), and the line says so: a broad word like "food" has to be added up from several.
    private func spending(_ plan: MoneyPlan, amount: (Decimal, String) -> String) -> [String] {
        var lines: [String] = []
        let currency = plan.mainCurrency()
        let entries = SpendLedger(store: store, classes: classes).entries(inMonthOf: now, calendar: calendar)
            .filter { ($0.currency ?? "USD") == currency && $0.spentAt <= now && !$0.category.isEmpty }
        let kinds = Dictionary(grouping: entries) { $0.category.lowercased() }
            .mapValues { $0.reduce(Decimal(0)) { $0 + $1.amount } }
            .sorted { ($1.value, $0.key) < ($0.value, $1.key) }
        if !kinds.isEmpty {
            lines.append("spent this month by the first word he wrote: "
                + kinds.prefix(8).map { "\($0.key) \(amount($0.value, currency))" }.joined(separator: ", ")
                + (kinds.count > 8 ? " and \(kinds.count - 8) smaller" : "")
                + "; for a broad word like food, say which of these were counted")
        }
        let moved = plan.priceChanges().map {
            "\(Self.short($0.name)) went from \(amount($0.before, $0.currency)) to \(amount($0.latest, $0.currency))"
        }
        let again = plan.repeating().map { "\(Self.short($0.name)) \(amount($0.amount, $0.currency))" }
        if !moved.isEmpty {
            lines.append("a bill's price moved: \(Self.list(moved))")
        }
        if !again.isEmpty {
            lines.append("comes every month and isn't a bill yet: \(Self.list(again))")
        }
        return lines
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

private extension String {
    /// A sentence of the room's own page, going on inside a line.
    var lowercasedFirst: String {
        prefix(1).lowercased() + dropFirst()
    }
}
