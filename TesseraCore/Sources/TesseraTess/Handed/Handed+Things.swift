import Foundation
import TesseraCore

/// Each kind of thing: its questions in the order they matter, and what he could say. The facts are the rooms' own; a
/// question whose fact is missing is left out.
extension HandedThings {
    // MARK: Galley

    func ingredient(_ object: ObjectRecord) -> Handed {
        let name = object.title
        let fact = PantryFacts(store: store, classes: classes).fact(of: object)
        let first = EatFirst.rows(store: store, classes: classes, now: now, calendar: calendar)
            .first { $0.id == object.id }
        let isOut = fact?.level == .out
        let say: [Handed.Saying?] = isOut
            ? [.init(words: "Got \(Self.small(name))", action: GotIngredient(item: object.id, time: now)),
               phrase("Buy \(Self.small(name))")]
            : [.init(words: "\(name): all gone", action: SetIngredientStock(item: object.id, level: .out, time: now)),
               .init(words: "Running low", action: SetIngredientStock(item: object.id, level: .low, time: now))]
        return handed(name, [first.flatMap(whyFirst), first == nil ? isIt(fact) : nil, cookWith(object),
                             often(object)], say: say)
    }

    /// Only how long produce stays good, never that anything is safe to eat, and no days for meat.
    private func whyFirst(_ row: EatFirst.Row) -> Handed.Question? {
        guard let rule = FoodKeeping.rule(for: row.name) else { return nil }
        let lines = rule.kind == .produce ? ["It stays at its best", "for about \(rule.days) days"]
            : ["Fresh meat and fish", "go before the rest"]
        return .init("Why first", lines, small: row.line)
    }

    private func isIt(_ fact: PantryFacts.Fact?) -> Handed.Question? {
        guard let fact else { return nil }
        guard fact.level != .out, let since = fact.since else { return .init("Is there any", ["No, it’s out"]) }
        let from = fact.isBought ? "Bought \(self.since(since))" : "Here since \(self.since(since))"
        if fact.level == .low {
            return .init("Is there any", ["A little"], small: from)
        }
        // Weeks without a word: a guess, and it says so.
        guard days(from: since, to: now) > 21 else { return .init("Is there any", ["Yes, some"], small: from) }
        return .init("Is there any", ["Probably some", "Nobody has said it’s gone"], small: from)
    }

    /// A dish planned with it, else the best one he could make with it, else one that uses it.
    private func cookWith(_ object: ObjectRecord) -> Handed.Question? {
        let using = RecipeBook(store: store, classes: classes).recipes(using: object).filter {
            !$0.isDeleted && !isPrivate($0)
        }
        guard !using.isEmpty else { return nil }
        let ids = Set(using.map(\.id))
        if let plan = plannedDish(ids), let dish = store.object(id: plan.recipe) {
            return .init("What for", [dish.title, "\(Self.capital(facts.day(plan.at))) at \(facts.clock(plan.at))"])
        }
        let ideas = DinnerIdeas.rows(store: store, classes: classes, now: now, calendar: calendar)
        if let idea = ideas.first(where: { ids.contains($0.id) }) {
            return .init(
                "Cook it",
                [idea.title],
                small: DinnerIdeas.needs(idea.id, store: store, classes: classes) ?? ""
            )
        }
        let log = CookLog(store: store, classes: classes)
        let known = using.max { log.lastCooked($0) ?? .distantPast < log.lastCooked($1) ?? .distantPast }
        return known.map {
            Handed.Question(
                "Cook it",
                [$0.title],
                small: DinnerIdeas.needs($0.id, store: store, classes: classes) ?? ""
            )
        }
    }

    private func plannedDish(_ recipes: Set<UUID>) -> (recipe: UUID, at: Date)? {
        TaskList(store: store, classes: classes).all().compactMap { item -> (recipe: UUID, at: Date)? in
            guard !item.isDone, let start = item.when, days(from: now, to: start) >= 0,
                  let recipe = store.linkedObjects("about", of: item.task).first(where: { recipes.contains($0.id) })
            else { return nil }
            return (recipe.id, start)
        }.min { $0.at < $1.at }
    }

    private func often(_ ingredient: ObjectRecord) -> Handed.Question? {
        let buys = BuyCadence(of: ingredient, engine: engine, calendar: calendar)
        return buys.everyDays.map {
            .init("How often", ["You buy it about", $0 == 1 ? "every day" : "every \($0) days"],
                  small: "From \(buys.days.count) times you bought it")
        }
    }

    func recipe(_ object: ObjectRecord) -> Handed {
        let name = Self.small(object.title)
        return handed(object.title, [needs(object), length(object), lastTime(object)],
                      say: [phrase("Cook \(name) tonight"), phrase("Cook \(name) tomorrow")])
    }

    private func needs(_ recipe: ObjectRecord) -> Handed.Question? {
        DinnerIdeas.needs(recipe.id, store: store, classes: classes).map { .init("Is it all here", [$0]) }
    }

    private func length(_ recipe: ObjectRecord) -> Handed.Question? {
        RecipeBook(store: store, classes: classes).totalMinutes(recipe).flatMap {
            $0 >= 1 ? .init("How long", ["About \(HouseTime.minutes(Int($0)))"], small: "From the recipe") : nil
        }
    }

    private func lastTime(_ recipe: ObjectRecord) -> Handed.Question? {
        let cooks = CookLog(store: store, classes: classes).cooks(of: recipe).filter { $0.at <= now }
        return cooks.first.map {
            .init("Last time", [Self.capital(since($0.at))],
                  small: cooks.count == 1 ? "Made once" : cooks.count == 2 ? "Made twice" : "Made \(cooks.count) times")
        }
    }

    func leftover(_ object: ObjectRecord) -> Handed? {
        guard let kept = Leftovers.rows(store: store, now: now, calendar: calendar).first(where: { $0.id == object.id })
        else { return nil }
        let source = kept.source.flatMap { store.object(id: $0) }.flatMap { found -> ObjectRecord? in
            let recipe = store.linkedObjects("recipe", of: found).first ?? found
            return recipe.isDeleted || recipe.classDef?.id != classes[.recipe]?.id
                || isPrivate(recipe) ? nil : recipe
        }
        let why: Handed.Question? = kept.cookedOn.map { cooked in
            let last = kept.goesOutOn ?? Leftovers.usualDay(cookedOn: cooked, calendar: calendar)
            let word = facts.calendarDay(last)
            return .init("Why first", ["Cooked \(since(cooked))"], small: calendar.startOfDay(for: last)
                < calendar.startOfDay(for: now) ? "Its day was \(since(last))" : "Kept until \(word)")
        }
        return handed(kept.what, [why, source.flatMap(length), source.flatMap(lastTime)],
                      say: [.init(words: "It’s finished", action: FinishLeftover(leftover: object.id, at: now)),
                            source.flatMap { phrase("Cook \(Self.small($0.title)) tomorrow") }])
    }

    /// One list item, or a few held as one.
    func items(_ held: [ObjectRecord]) -> Handed {
        let names = held.map(\.title)
        let title = names.count == 1 ? names[0]
            : Self.capital((names.dropLast().map(Self.small)).joined(separator: ", ") + " and "
                + Self.small(names[names.count - 1]))
        let groceries = Groceries(store: store, classes: classes)
        let onGroceries = held.allSatisfy { $0.parent?.id == Groceries.listID }
        let recipes = held.map { item in
            groceries.recipes(for: item).filter { !$0.isDeleted && !isPrivate($0) }
        }
        // A dish that needs every one of them.
        let dish = recipes.first?.first { one in recipes.allSatisfy { $0.contains { $0.id == one.id } } }
        let ingredients = held.compactMap { groceries.ingredient(of: $0) }
        let stock = PantryFacts(store: store, classes: classes)
        let isNone = ingredients.count == held.count && ingredients.allSatisfy(stock.isOut)
        let many = held.count > 1
        let why = dish.map {
            Handed.Question(many ? "Why these" : "Why this", ["For \(Self.small($0.title))"],
                            small: isNone ? (many ? "None of them is at home" : "There’s none at home") : "")
        }
        let words = many ? (held.count == 2 ? "Got both" : "Got them all") : "Got it"
        return handed(title, [why, many ? nil : ingredients.first.flatMap(often), dish.flatMap(planned),
                              many ? nil : noted(NoteList(store: store, classes: classes).notes(about: held[0]))],
                      say: [onGroceries || !many
                          ? .init(words: words, action: many ? CheckListItems(items: held.map(\.id), time: now)
                              : CheckListItem(item: held[0].id, time: now)) : nil])
    }

    private func planned(_ recipe: ObjectRecord) -> Handed.Question? {
        plannedDish([recipe.id]).map {
            .init("By when", [Self.capital(facts.day($0.at)), "Cooking at \(facts.clock($0.at))"])
        }
    }

    // MARK: Bridge

    func task(_ object: ObjectRecord) -> Handed {
        let item = TaskList(store: store, classes: classes).all().first { $0.id == object.id }
        let isDone = item?.isDone ?? false
        let when = item?.when.flatMap { hasTime($0) && days(from: now, to: $0) >= 0 ? $0 : nil }
        let recipe = store.linkedObjects("about", of: object).first {
            $0.classDef?.id == classes[.recipe]?.id && !$0.isDeleted && !isPrivate($0)
        }
        let made = Handed.Question("Since when", ["You wrote it down", since(object.createdAt)])
        let questions = [
            when.flatMap { start in recipe.flatMap { eat($0, from: start) } }, recipe.flatMap(needs),
            item?.minutes.flatMap { $0 >= 1 ? .init("How long", ["About \(HouseTime.minutes(Int($0)))"]) : nil },
            isDone ? nil : when.flatMap { after(object, at: $0) },
            noted(NoteList(store: store, classes: classes).notes(about: object)), made,
        ]
        guard !isDone else {
            return handed(object.title, questions,
                          say: [.init(words: "Not done yet",
                                      action: SetTaskDone(task: object.id, done: false, time: now))])
        }
        return handed(object.title, questions, say: [later(object, from: when), tomorrow(object, from: when)],
                      moves: object.id)
    }

    private func eat(_ recipe: ObjectRecord, from start: Date) -> Handed.Question? {
        guard let minutes = RecipeBook(store: store, classes: classes).totalMinutes(recipe), minutes >= 1
        else { return nil }
        // To five minutes: the recipe's length is a guess.
        let end = Date(timeIntervalSince1970: (start.addingTimeInterval(minutes * 60).timeIntervalSince1970 / 300)
            .rounded(.up) * 300)
        return .init("When do I eat", ["About \(facts.clock(end))"],
                     small: "Start at \(facts.clock(start)), \(HouseTime.minutes(Int(minutes))) to cook")
    }

    /// What comes next on the same day.
    private func after(_ task: ObjectRecord, at start: Date) -> Handed.Question? {
        let next = TaskList(store: store, classes: classes).all().compactMap { item -> (name: String, at: Date)? in
            guard item.id != task.id, !item.isDone, let time = item.when, hasTime(time), time > start,
                  days(from: start, to: time) == 0, !isPrivate(item.task) else { return nil }
            return (item.title, time)
        }.min { $0.at < $1.at }
        return next.map { .init("What’s after it", [$0.name, "At \(facts.clock($0.at))"]) }
    }

    /// A date with no time of day is midnight.
    private func hasTime(_ date: Date) -> Bool {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return parts.hour != 0 || parts.minute != 0
    }

    /// The next whole hour after its time, today only and not into the night.
    private func later(_ task: ObjectRecord, from when: Date?) -> Handed.Saying? {
        guard let when, let hour = calendar.dateInterval(of: .hour, for: max(when, now))?.end,
              days(from: now, to: when) == 0, days(from: now, to: hour) == 0, calendar.component(.hour, from: hour) < 22
        else { return nil }
        return .init(words: "Make it \(facts.clock(hour))",
                     action: MoveTask(task: task.id, to: hour, time: now, calendar: calendar))
    }

    private func tomorrow(_ task: ObjectRecord, from when: Date?) -> Handed.Saying? {
        // Already tomorrow or later: the day after that.
        let day = TesseraDay(calendar: calendar)
        let base = when ?? calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day.day(of: now)) ?? now
        let target = day.adding(days: 1, to: base)
        return .init(words: "Move it to \(facts.day(target))",
                     action: MoveTask(task: task.id, to: target, time: now, calendar: calendar))
    }

    /// "Make it 8 pm", "move tacos to Friday". Only when nothing but the time, the thing and a word for moving was
    /// said, so "call Sam at 8" is never taken for a move. A day keeps the task's time, a time keeps its day.
    func move(_ task: UUID, said phrase: String) -> (any EngineAction)? {
        guard let object = store.object(id: task), !object.isDeleted else { return nil }
        // "To 8" is "at 8".
        let words = TessGrammar.normalize(TessGrammar.withoutWakeWord(phrase))
            .replacing(/\b(?:to|it|until|for)\s+(\d)/) { "at \($0.1)" }
            .split(separator: " ").map(String.init)
        let found = TessDates.find(in: words, now: now, calendar: calendar)
        guard let date = found.date else { return nil }
        let own: Set = ["make", "move", "push", "put", "change", "do", "to", "at", "on", "for", "until"]
        let left = Self.key(found.remaining.joined(separator: " "), name: object.title).split(separator: " ")
        guard left.allSatisfy({ own.contains(String($0)) }) else { return nil }
        let current = store.value("startsAt", of: object)?.dateValue
        var target = date
        if let current, hasTime(current) {
            let day = found.saidDay ? date : max(current, now), time = found.saidTime ? date : current
            let parts = calendar.dateComponents([.hour, .minute], from: time)
            target = calendar
                .date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day) ?? date
        }
        guard target > now else { return nil }
        return MoveTask(task: task, to: target, time: now, calendar: calendar)
    }

    // MARK: Log

    func note(_ object: ObjectRecord) -> Handed {
        let body = store.value("body", of: object)?.stringValue ?? ""
        let line = RoomFacts.short(body.isEmpty ? object.title : body)
        let title = object.title.isEmpty ? line : object.title
        // Things it names with an @, and notes it is linked with from either side.
        let list = NoteList(store: store, classes: classes)
        var seen: Set<UUID> = [object.id]
        let about = (list.mentions(in: body) + list.joined(to: object)).filter {
            !$0.title.isEmpty && seen.insert($0.id).inserted && !isPrivate($0)
        }
        let names = Array(about.prefix(2).map(\.title))
        return handed(title, [
            names.isEmpty ? nil : .init("What goes with it", names,
                                        small: about.count > 2 ? "And \(about.count - 2) more" : ""),
            .init("When was it", ["You wrote it", since(object.createdAt)],
                  small: days(from: object.createdAt, to: object.updatedAt) > 0
                      ? "Changed \(since(object.updatedAt))" : ""),
        ], say: [])
    }

    // MARK: Watch

    /// One with lifts in it is done by training, not by saying so.
    func isTraining(_ routine: ObjectRecord) -> Bool {
        routine.orderedChildren.contains { !$0.isDeleted && store.linkedClass("exercise", of: $0) != nil }
    }

    func routine(_ object: ObjectRecord) -> Handed {
        let history = RoutineHistories(store: store, classes: classes).all(now: now, calendar: calendar)[object.id]
            ?? .none
        let usual = history.usual(now: now, calendar: calendar)
        let minutes = usual?.lengthMinutes ?? history.stepMinutes
        return handed(object.title, [
            usual.map { .init("When do I do it", ["Around \(HouseTime.clock(minuteOfDay: $0.minuteOfDay))"],
                              small: "From the days you did it") },
            minutes.flatMap { $0 >= 1 ? .init("How long", ["About \(HouseTime.minutes($0))"]) : nil },
            history.lastDone.map { .init("Last time", [Self.capital(since($0))]) },
            noted(NoteList(store: store, classes: classes).notes(about: object)),
        ], say: [isTraining(object) || history.doneToday != nil ? nil
            : .init(words: "Done for today", action: TendRoutine(routine: object.id, at: now))])
    }

    // MARK: Deck

    func lift(_ exercise: ClassDef) -> Handed? {
        guard let exerciseClass = classes[.exercise], ClassResolver.isSubclass(exercise, of: exerciseClass),
              !ObjectPrivacy.isPrivateWord(exercise.name, in: store) else { return nil }
        let ledger = TrainingLedger(store: store, classes: classes)
        let progress = ledger.progress(of: exercise, now: now)
        let last = ledger.sessions(of: exercise).first { $0.date <= now && !isPrivate($0.workout) }
        let top = last?.sets.max { ($0.weight, $0.reps) < ($1.weight, $1.reps) }
        func text(_ weight: Double, _ reps: Double) -> String {
            let count = "\(Int(reps)) reps"
            return weight > 0 ? "\(StatsMass.text(kg: weight, unit: unit)) for \(Int(reps))" : count
        }
        let target = ledger.nextTarget(for: exercise, unit: unit)
        let next: Handed.Question? = last == nil ? nil : target.weight.flatMap { weight in
            weight > 0 ? .init("What weight", [StatsMass.text(kg: weight, unit: unit)],
                               small: top.map { "Last time \(text($0.weight, $0.reps))" } ?? "") : nil
        }
        let going: Handed.Question? = progress.map { found in
            .init("How is it going", [TrainingSentences.progress(found)],
                  small: found.idea.map { TrainingSentences.idea($0, unit: unit) } ?? "")
        }
        let words = last.flatMap { _ in top }.flatMap { set in
            set.weight > 0 ? phrase("\(exercise.name) \(text(set.weight, set.reps))") : nil
        }
        return handed(exercise.name, [
            next, going, last.map { .init("Last time", [Self.capital(since($0.date))]) },
            noted(NoteList(store: store, classes: classes).notes(about: exercise)),
        ], say: [words])
    }

    // MARK: Purse

    /// A bill, or a loan's or a card's payment. For the Purse only: its name and price are private everywhere else.
    func owed(_ object: ObjectRecord) -> Handed? {
        let plan = MoneyPlan(store: store, classes: classes, now: now, calendar: calendar)
        guard let due = plan.bills().first(where: { $0.id == object.id }), !due.isPrivate else { return nil }
        func about(_ amount: Decimal) -> String {
            PoolFormat.amount(amount, currency: due.currency, text: true)
        }
        let isPast = due.due < TesseraDay(calendar: calendar).day(of: now)
        let change = plan.priceChanges().first { $0.id == object.id }
        let paid = plan.payments(toward: object.id).first
        let said = "It’s paid"
        let again: Handed.Done? = switch payment(of: due.id) {
        case let .says(line)?: .init(words: said, line: line)
        default: nil
        }
        return handed(due.name, [
            change.map { .init("Did it change", ["It was \(about($0.before))", "Now \(about($0.latest))"]) },
            paid.map { .init("Last time", ["You paid \(about($0.amount))"], small: Self.capital(since($0.at))) },
            .init("When is it", [isPast ? "It was due \(since(due.due))" : "Due \(facts.calendarDay(due.due))"]),
        ], say: [again == nil ? .init(words: said, action: pay(due)) : early(due.due, pay(due))], done: again)
    }

    /// What "it's paid" does to a bill or a debt: pays its next day once. By Money's own rule one paid a moment ago is
    /// that
    /// payment said twice, and the next month has its own words. Nil when nothing is owed.
    func payment(of id: UUID) -> Heard? {
        let plan = MoneyPlan(store: store, classes: classes, now: now, calendar: calendar)
        guard let due = plan.bills().first(where: { $0.id == id }) else { return undated(id, plan) }
        guard plan.wasJustPaid(due), let last = plan.payments(toward: id).first else { return .does(pay(due)) }
        // The Purse's own line for it, so it reads the same however he said it.
        return .says("Already paid \(since(last.at)), the next one is \(monthDay(due.due)). "
            + "To pay that too, say pay \(monthDay(due.due)) early")
    }

    /// A debt with no day to pay it by: once a day, by its monthly payment. With no payment set, how much is his to
    /// say.
    private func undated(_ id: UUID, _ plan: MoneyPlan) -> Heard? {
        guard let debt = plan.undated(id) else { return nil }
        if plan.wasPaidToday(id), let last = plan.payments(toward: id).first {
            return .says("Already paid \(since(last.at)). To pay more, say how much too")
        }
        return debt.monthly == nil ? .says("How much was it? Say paid and the amount, with its name")
            : .does(PayDebt(debt: id, at: now))
    }

    private func pay(_ due: MoneyPlan.Due) -> any EngineAction {
        switch due.kind {
        case .bill: PayBill(bill: due.id, at: now, due: due.due)
        case .debt: PayDebt(debt: due.id, at: now, due: due.due)
        }
    }

    /// "Pay Jan 31 early", the Purse's own words for it, and the ways he may say them.
    private func early(_ due: Date, _ pay: any EngineAction) -> Handed.Saying {
        let day = calendar.component(.day, from: due), month = monthDay(due, "MMMM d")
        let ending = (11 ... 13).contains(day) ? "th" : [1: "st", 2: "nd", 3: "rd"][day % 10] ?? "th"
        return .init(words: "Pay \(monthDay(due)) early", action: pay,
                     also: ["Pay early", "Pay \(monthDay(due))\(ending) early", "Pay \(month) early",
                            "Pay \(month)\(ending) early"])
    }

    /// "Jan 31": which month it is always shows, however near the day.
    private func monthDay(_ date: Date, _ pattern: String = "MMM d") -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}
