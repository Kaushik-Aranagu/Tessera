import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// What every room tells Tess (docs/ai/harness/room-facts.md): the figures match the store, what isn't known is said,
/// and money, body and private things keep their wall.
@MainActor
struct RoomFactsTests {
    let engine: ActionEngine
    let store: ObjectStore
    let classes: [SystemCatalog.Key: ClassDef]
    let calendar: Calendar
    /// Wednesday Dec 30 2026, 3 PM in Los Angeles.
    let now: Date

    init() throws {
        store = ObjectStore.open(inMemory: true)
        classes = try store.prepareCatalog()
        engine = ActionEngine(store: store, classes: classes)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        self.calendar = calendar
        now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 15)))
    }

    func facts(_ forecast: WeatherReport? = nil, at date: Date? = nil) -> RoomFacts {
        RoomFacts(engine: engine, now: date ?? now, calendar: calendar, forecast: forecast, fahrenheit: true)
    }

    func text(_ agent: AgentSpec, _ forecast: WeatherReport? = nil) -> String {
        facts(forecast).lines(for: agent).map(\.text).joined(separator: "\n")
    }

    func at(_ hour: Int, day: Int = 30) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour)) ?? now
    }

    @discardableResult
    func make(_ key: SystemCatalog.Key, _ title: String, _ values: [String: FieldValue] = [:]) throws -> ObjectRecord {
        let object = try store.create(#require(classes[key]), title: title)
        for (field, value) in values {
            try store.set(field, to: value, on: object)
        }
        return object
    }

    func report(fetched: Date? = nil, rainAt hour: Int? = nil) -> WeatherReport {
        let hours = (0 ..< 30).map { index -> WeatherReport.Hour in
            let time = at(15).addingTimeInterval(Double(index) * 3600)
            let wet = hour.map { index >= $0 } ?? false
            return WeatherReport.Hour(time: time, condition: wet ? .heavyRain : .overcast, isDay: true,
                                      temperatureC: 10, apparentC: 10, precipitationChance: wet ? 80 : 0, windKph: 5,
                                      gustKph: 6, uvIndex: 1)
        }
        let days = (30 ... 31).map { day in
            WeatherReport.Day(date: at(0, day: day), condition: .overcast, highC: 15, lowC: 5, apparentHighC: 15,
                              precipitationChance: 20, gustKph: 6, uvIndex: 1, sunrise: at(7, day: day),
                              sunset: at(17, day: day))
        }
        let present = WeatherReport.Now(condition: .overcast, isDay: true, temperatureC: 12, apparentC: 9, windKph: 5,
                                        gustKph: 6)
        return WeatherReport(fetchedAt: fetched ?? now, now: present, hourly: hours, daily: days)
    }

    // MARK: An empty phone

    @Test func anEmptyPhoneSaysWhatIsNotKnown() {
        #expect(text(.today).contains("nothing on today's list\nnothing with a time tomorrow"))
        #expect(text(.notes) == "no list is part done\nno notes yet")
        #expect(text(.watch).contains("routines") && !text(.watch).contains("next:"), "\(text(.watch))")
        #expect(text(.lookout).contains("isn't known"))
        #expect(text(.body) == "no sleep is known")
        #expect(text(.money).contains("what is left isn't known"))
        #expect(text(.training).contains("no finished workout yet"))
        #expect(text(.kitchen).contains("nothing is planned to cook today"))
    }

    // MARK: Rooms

    @Test func todaysTasksAreNamedWithTheirTimes() throws {
        try make(.task, "Dentist", ["startsAt": .date(at(16))])
        try make(.task, "Water plants", ["startsAt": .date(at(9, day: 28))])
        try make(.task, "Mail", ["startsAt": .date(at(10)), "isDone": .bool(true), "doneAt": .date(at(11))])
        try make(.task, "Haircut", ["startsAt": .date(at(10, day: 31))])
        let said = text(.today)
        #expect(
            said.contains("2 still open today: Dentist at 4 pm, Water plants\n1 done today, 1 left from earlier days"),
            "\(said)"
        )
        #expect(said.hasSuffix("tomorrow starts with Haircut at 10 am"), "\(said)")
        // Home's own first thing leads, so Tess and Home give one answer to "what should I do now?".
        let home = OneThings.ranked(
            engine: engine, facts: MosaicFacts.make(engine: engine, now: now, calendar: calendar),
            plan: store.activePlan(classes: classes),
            routines: HomeSentence.RoutinesPart.make(engine: engine, now: now, calendar: calendar), calendar: calendar
        )
        #expect(try said.hasPrefix("first on Home: \(#require(home.first).big)"), "\(said)")
    }

    @Test func theForecastIsSaidWithItsNextRain() {
        let said = text(.lookout, report(rainAt: 5))
        #expect(said.contains("now 54°F, overcast, feels like 48°F"))
        #expect(said.contains("heavy rain from about 8 pm, 80% chance"))
        #expect(said.contains("tomorrow: high 59°F, low 41°F"))
        #expect(said.contains("sunset at 5 pm"))
        #expect(text(.lookout, report()).contains("no rain or snow in the next two days"))
    }

    @Test func anOldForecastReadsItsOwnHourNotItsOldNow() {
        #expect(text(.lookout, report(fetched: now.addingTimeInterval(-3 * 3600))).contains("now 50°F"))
    }

    @Test func aBillPastItsDayIsLateAndOneDueTodayIsNot() throws {
        try make(.bill, "Rent", ["amountTyped": .text("1450"), "day": .number(28)])
        try make(.bill, "Phone", ["amountTyped": .text("40"), "day": .number(30)])
        let said = text(.money)
        let lines = said.split(separator: "\n").map(String.init)
        #expect(lines.first == "past due and not marked paid: Rent $1,450.00 last Monday", "\(said)")
        #expect(lines.dropFirst().first?.hasPrefix("due next: Phone $40.00 today") == true, "\(said)")
    }

    @Test func theMonthIsSplitByTheWordsHeWrote() throws {
        for (typed, kind) in [("12", "lunch"), ("78", "groceries"), ("9", "lunch")] {
            try make(.spend, kind, ["typed": .text(typed), "category": .text(kind), "note": .text(kind),
                                    "currency": .text("USD"), "spentAt": .date(at(12, day: 20))])
        }
        #expect(text(.money).contains("groceries $78.00, lunch $21.00"), "\(text(.money))")
        #expect(text(.money).contains("when the next pay comes isn't known"))
    }

    @Test func todaysLiftsSayTheirNextWeightAndHowTheyAreGoing() throws {
        let gym = try TrainingProgressTests()
        for days in [30.0, 24, 18, 12, 6] {
            try gym.train(daysAgo: days, [(80, 5)])
        }
        // The day the plan opens with bench press.
        let day = try #require((0 ..< 7).map { gym.now.addingTimeInterval(Double($0) * 86400) }.first { day in
            gym.ledger.dueToday(in: gym.plan, now: day, calendar: gym.calendar)?.orderedChildren
                .contains { gym.store.linkedClass("exercise", of: $0)?.name == "Bench Press" } ?? false
        })
        let said = RoomFacts(engine: gym.engine, now: day, calendar: gym.calendar).lines(for: .training).map(\.text)
        #expect(said.first?.hasPrefix("today's workout is ") == true)
        #expect(said.dropFirst().first?.hasPrefix("with ten minutes: just the ") == true, "\(said)")
        #expect(said.contains { $0.hasPrefix("today's lifts: ") && $0.contains("(holding near its best)") }, "\(said)")
        #expect(said.contains { $0.hasPrefix("an idea, not a rule: Bench Press: try ") }, "\(said)")
        #expect(!said.joined().contains("miss"))
    }

    @Test func theKitchenSaysWhatGoesFirstAndWhatItIsGoodFor() throws {
        let home = try EatFirstTests()
        try home.buy(["spinach", "eggs"], days: 2)
        _ = try home.recipe("Omelette", ["2 eggs", "100 g spinach"])
        let said = RoomFacts(engine: home.engine, now: home.now, calendar: home.calendar).lines(for: .kitchen)
            .map(\.text)
        #expect(said.first == "nothing is planned to cook today")
        #expect(said.dropFirst().first?.lowercased().hasPrefix("goes first: spinach (bought ") == true, "\(said)")
        #expect(said.contains { $0.hasPrefix("could be cooked tonight: Omelette (uses the spinach") }, "\(said)")
    }

    @Test func aNoteToDoAndTheRainByTheQuarterHour() throws {
        try make(.note, "Call the landlord", ["body": .text("Call the landlord")])
        #expect(text(.notes).contains("notes still to do: Call the landlord"), "\(text(.notes))")
        var report = report()
        report.quarters = (0 ..< 8).map {
            WeatherReport.Quarter(start: now.addingTimeInterval(Double($0) * 900), mm: $0 >= 3 ? 1 : 0)
        }
        #expect(text(.lookout, report).contains("rain or snow from about 3:45 pm"), "\(text(.lookout, report))")
        #expect(text(.lookout, report).contains("best left today for a walk"), "\(text(.lookout, report))")
        report.alerts = [OfficialAlert(id: "1", name: "Wind advisory", severity: .moderate, starts: nil, ends: at(20))]
        #expect(facts(report).lines(for: .lookout).first?.text == "official: wind advisory until 8 pm")
        #expect(text(.lookout, self.report(fetched: now.addingTimeInterval(-3 * 3600)))
            .contains("(a forecast from 12 pm today)"))
    }

    @Test func sleepFromAnEarlierNightIsNotCalledLastNight() throws {
        try make(.sleepNight, "Night", ["date": .date(at(0, day: 29)), "asleepMinutes": .number(410)])
        #expect(text(.body) == "asleep 6 hr 50 min in the night ending yesterday; last night isn't known")
        try make(.sleepNight, "Night", ["date": .date(at(0)), "asleepMinutes": .number(450)])
        #expect(text(.body) == "asleep 7 hr 30 min last night")
    }

    // MARK: As context

    @Test func theRoomOnScreenComesWholeAndTheOthersShort() {
        let all = facts(report(rainAt: 5)).forTess(room: "lookout", policy: .lab)
        let words = all.map(\.text).joined(separator: "\n")
        let count = { (title: String) in words.components(separatedBy: "\n\(title): ").count - 1 }
        #expect(count("Lookout") == facts(report(rainAt: 5)).lines(for: .lookout).count)
        #expect(count("Lookout") > RoomFacts.elsewhere && count("Deck") == RoomFacts.elsewhere)
        let here = facts(report()).forTess(room: "Lookout", policy: .lab, onlyHere: true).map(\.text).joined()
        #expect(here.contains("Lookout: ") && !here.contains("Deck: "))
    }

    @Test func moneyAndBodyNeverPassUnderStrict() throws {
        try make(.bill, "Rent", ["amountTyped": .text("1450"), "day": .number(28)])
        let lab = facts().forTess(room: nil, policy: .lab)
        #expect(lab.filter { $0.taint == .claudeSafe }
            .allSatisfy { !$0.text.contains("Purse") && !$0.text.contains("Body") })
        #expect(lab.contains { $0.taint == .deviceOnly && $0.text.contains("Purse: ") })
        #expect(!facts().forTess(room: "Purse", policy: .strict).contains { $0.text.contains("Purse") })
        #expect(facts().fragments(for: .money).allSatisfy { $0.taint == .deviceOnly })
    }

    @Test func aReusableListNobodyStartedIsNotUnfinished() throws {
        let packing = try engine.perform(CreateList(name: "Packing"), by: .user).output
        _ = try engine.perform(AddListItem(list: packing.id, text: "Socks"), by: .user)
        _ = try engine.perform(SetListReusable(list: packing.id, reusable: true), by: .user)
        #expect(text(.notes).contains("no list is part done"), "\(text(.notes))")
        let trip = try engine.perform(CreateList(name: "Trip"), by: .user).output
        for item in ["Tent", "Stove"] {
            _ = try engine.perform(AddListItem(list: trip.id, text: item), by: .user)
        }
        #expect(text(.notes).contains("lists with something left: Trip (2)"), "\(text(.notes))")
    }

    @Test func theForecastStaysOnThePhoneUnderStrict() {
        let facts = facts(report(rainAt: 5))
        #expect(facts.lines(for: .lookout).allSatisfy { $0.taint == .deviceOnly })
    }

    /// The facts are worked out again with every ask, so years of history must not hold her answer up.
    @Test func yearsOfHistoryDoNotHoldAnAnswerUp() throws {
        let gym = try TrainingProgressTests()
        let lifts = ["Bench Press", "Overhead Press", "Barbell Row"]
        for day in 1 ... ScaleTests.workouts {
            try gym.train(
                lifts[day % 3],
                daysAgo: Double(day),
                (0 ..< 5).map { (60 + Double(day % 40), Double(5 + $0)) }
            )
        }
        let facts = RoomFacts(engine: gym.engine, now: gym.now, calendar: gym.calendar)
        let clock = ContinuousClock()
        var said: [String] = []
        for agent in RoomFacts.rooms {
            let took = clock.measure { _ = facts.lines(for: agent) }
            said.append("\(agent.title)=\(ScaleTests.milliseconds(took))ms")
        }
        let again = ScaleTests.milliseconds(clock.measure { _ = facts.forTess(room: nil, policy: .lab) })
        print("SCALE facts, \(ScaleTests.workouts) workouts: \(said.joined(separator: " ")) again=\(again)ms")
        #expect(again < 500, "\(again) ms")
    }

    @Test func longNamesAndLongListsAreCut() {
        #expect(RoomFacts.list(["a", "b", "c", "d", "e", "f"]) == "a, b, c, d and 2 more")
        #expect(RoomFacts.short(String(repeating: "word ", count: 30)).count <= RoomFacts.maxName + 1)
        #expect(RoomFacts.short("one\ntwo") == "one")
    }
}

/// The facts on their way: with Tess's ask, a room's report, and a talk with an expert.
@MainActor
struct RoomFactsAskTests {
    let direct = DirectTalkTests()

    @Test func tessGetsTheForecastWithAnAsk() async throws {
        let rig = try direct.rig([[.text("Yes")]])
        let sample = try RoomFactsTests().report(fetched: rig.clock.now)
        rig.desk.run.forecast = { sample }
        for await _ in rig.desk.run.ask("what time does it rain") {}
        let sent = try direct.words(#require(rig.brain.requestsSeen.first))
        #expect(sent.contains("Lookout: now "))
        #expect(sent.contains("Deck: "))
    }

    @Test func anExpertHearsItsFactsOnceUntilTheyChange() async throws {
        let rig = try direct.rig([[.text("One")], [.text("Two")], [.text("Three")]])
        let store = rig.desk.engine.store, classes = rig.desk.engine.classes
        for await _ in rig.desk.run.ask("how was bench", to: .training, frame: nil) {}
        rig.clock.pass(30)
        for await _ in rig.desk.run.ask("how was squat", to: .training, frame: nil) {}
        rig.clock.pass(30)
        let workout = try store.create(#require(classes[.workout]), title: "Pull day")
        try store.set("startedAt", to: .date(rig.clock.now.addingTimeInterval(-3600)), on: workout)
        try store.set("endedAt", to: .date(rig.clock.now.addingTimeInterval(-60)), on: workout)
        for await _ in rig.desk.run.ask("how was row", to: .training, frame: nil) {}
        let sent = rig.brain.requestsSeen.map(direct.lastMessage)
        #expect(sent.count == 3)
        #expect(sent[0].contains("True in your room now") && !sent[1].contains("True in your room now"))
        #expect(sent[2].contains("last workout: Pull day, today"))
    }

    @Test func theyCanBeTurnedOff() async throws {
        let rig = try direct.rig([[.text("Yes")]])
        rig.desk.run.sendsRoomFacts = false
        for await _ in rig.desk.run.ask("what time does it rain") {}
        #expect(try !direct.words(#require(rig.brain.requestsSeen.first)).contains("True in the rooms now"))
    }
}
