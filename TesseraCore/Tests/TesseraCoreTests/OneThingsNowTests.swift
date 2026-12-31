import Foundation
@testable import TesseraCore
import Testing

/// What Home could not say before: what is under way or set aside, tonight's dinner, food that goes out today and the
/// end of the day; and the board not repeating what stands under it.
@MainActor
struct OneThingsNowTests {
    let base: OneThingsTests
    var engine: ActionEngine {
        base.engine
    }

    init() throws {
        base = try OneThingsTests()
    }

    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 22) -> Date {
        base.at(hour, minute, day: day)
    }

    private func task(_ title: String, at start: Date? = nil, minutes: Double? = nil, due: Date? = nil,
                      about: ObjectRecord? = nil) throws -> ObjectRecord
    {
        try engine.perform(CreateTask(title: title, startsAt: start, minutes: minutes, due: due,
                                      about: about.map { [$0.id] }), by: .user).output
    }

    private func recipe(_ title: String = "Tacos") throws -> ObjectRecord {
        try engine.perform(CreateRecipe(text: "\(title)\nIngredients\n1 onion\nMethod\n1. Fry it."), by: .user).output
    }

    private func workout(_ title: String = "Push A") throws -> ObjectRecord {
        let workout = try base.store.create(#require(engine.classes[.workout]), title: title)
        _ = try engine.perform(AddExercise(workout: workout.id, exercise: #require(engine.classes[.benchPress]).id,
                                           targetSets: 2, targetReps: 8, targetWeight: 80), by: .user)
        return workout
    }

    private func words(_ things: [OneThing]) -> String {
        things.map { [$0.big, $0.mid, $0.small].joined(separator: " ") }.joined(separator: " ").lowercased()
    }

    private func notices(_ now: Date, rain: (word: String, from: Date)? = nil, beside: OneThing? = nil)
        -> [HomeNotice]
    {
        HomeNotices.ranked(engine: engine, facts: base.facts(now), plan: nil, rain: rain, beside: beside,
                           calendar: base.calendar)
    }

    // MARK: Under way and set aside

    @Test func aWorkoutUnderWayLeadsAndItsPlanDoesNotSayItAgain() throws {
        let plan = try base.trainingPlan()
        _ = try task("Call the bank", at: at(18, 20))
        let workout = try workout()
        try engine.perform(StartWorkout(workout: workout.id, time: at(18, 10)), by: .user)
        let all = base.things(at(18, 15), plan: plan)
        #expect(all.first?.id.hasPrefix("going-") == true && all.first?.big == "Push A")
        #expect(all.first?.mid == "Bench Press, set 1: 80 kg × 8" && all.first?.small == "Since 6:10 pm")
        #expect(all.count { $0.kind == .training } == 1)
    }

    @Test func whatHeSetAsideTodayComesBackWithWhereItStood() throws {
        let workout = try workout()
        try engine.perform(StartWorkout(workout: workout.id, time: at(12, 10)), by: .user)
        let process = try #require(ProcessTable(engine: engine).running())
        try engine.perform(SuspendProcess(process: process.id, time: at(12, 40)), by: .user)
        let thing = try #require(base.things(at(14)).first)
        #expect(thing.id.hasPrefix("aside-") && thing.big == "Push A" && thing.kind == .training)
        #expect(thing.small.hasPrefix("Set aside at 12:40 pm"), "\(thing.small)")
        #expect(base.things(at(14, day: 23)).allSatisfy { !$0.id.hasPrefix("aside-") }, "yesterday's is not today's")
    }

    @Test func aPrivateWorkoutUnderWayShowsNoWordOfItself() throws {
        let workout = try workout("Knee rehab day")
        try engine.perform(StartWorkout(workout: workout.id, time: at(18, 10)), by: .user)
        let thing = try #require(base.things(at(18, 15)).first)
        #expect(thing.big == "Private" && thing.isPrivate && thing.mid == "Since 6:10 pm" && thing.small.isEmpty)
    }

    // MARK: Food

    @Test func tonightsDinnerSaysWhenToStartAndWhatIsMissing() throws {
        let tacos = try recipe()
        let cook = try task("Cook tacos", at: at(18), about: tacos)
        try engine.perform(AddRecipeToGroceries(recipe: tacos.id), by: .user)
        let thing = try #require(base.things(at(16, 30)).first { $0.kind == .meal })
        #expect(thing.id == "task-\(cook.id)" && thing.big == "Tacos" && thing.mid == "Start at 6 pm")
        #expect(thing.small == "In 1 hr 30 min, 1 still to get" && thing.target == .object(tacos.id))
        #expect(base.things(at(21, 30)).allSatisfy { $0.kind != .meal }, "three hours on, he has eaten")
        try engine.perform(SetTaskDone(task: cook.id), by: .user)
        #expect(base.things(at(16, 30)).allSatisfy { $0.kind != .meal })
    }

    @Test func aDinnerWithNoTimeHasNoClock() throws {
        _ = try task("Cook tacos", due: at(0), about: recipe())
        let thing = try #require(base.things(at(16)).first { $0.kind == .meal })
        #expect(thing.big == "Tacos" && thing.mid == "Planned for today" && thing.startsAt == nil)
        #expect(base.things(at(16, day: 21)).allSatisfy { $0.kind != .meal })
    }

    @Test func foodGoesOutOnItsDayOnlyAndAPrivateOneNever() throws {
        try engine.perform(AddLeftover(what: "Rice", cookedOn: at(18, day: 19), goesOutOn: at(0)), by: .user)
        let thing = try #require(base.things(at(12)).first { $0.kind == .meal })
        #expect(thing.big == "Rice" && thing.mid == "Goes out today" && thing.small == "Cooked Monday")
        #expect(notices(at(12)).contains { $0.text == "Rice goes out today" && $0.target == .room(.kitchen) })
        #expect(base.things(at(12, day: 23)).allSatisfy { $0.kind != .meal })
        try engine.perform(AddLeftover(what: "Lexapro cake", goesOutOn: at(0, day: 24)), by: .user)
        #expect(base.things(at(12, day: 24)).allSatisfy { $0.kind != .meal })
        #expect(!notices(at(12, day: 24)).contains { $0.text.contains("Lexapro") })
    }

    @Test func freshFoodOnItsLastDaySaysWhenHeBoughtIt() throws {
        // Spinach keeps three days: bought Monday, last good Thursday.
        try engine.perform(AddGroceries(lines: ["spinach"]), by: .user)
        let store = engine.store
        for item in Groceries(store: store, classes: engine.classes).shoppingOrder() {
            try engine.perform(CheckListItem(item: item.id, time: at(12, day: 19)), by: .user)
        }
        try engine.perform(FinishShop(time: at(12, day: 19)), by: .user)
        let thing = try #require(base.things(at(12)).first { $0.kind == .meal })
        #expect(thing.big.lowercased() == "spinach" && thing.mid == "Use it today" && thing.small == "Bought Monday")
        #expect(notices(at(12)).contains { $0.text.lowercased() == "spinach, use it today" })
    }

    // MARK: Back after days away

    @Test func afterDaysAwayOneSmallThingLeads() throws {
        _ = try task("Sort the garage", minutes: 120, due: at(0, day: 15))
        _ = try task("Water the plants", minutes: 5, due: at(0, day: 18))
        #expect(base.things(at(12), daysAway: 2).first?.mid != "One thing is enough")
        let all = base.things(at(12), daysAway: 5)
        #expect(all.first?.big == "Water the plants" && all.first?.mid == "One thing is enough")
        #expect(all.first?.small == "About 5 min", "\(all.first?.small ?? "")")
        #expect(all.count { $0.big == "Water the plants" } == 1)
        // What starts within the hour goes first.
        _ = try task("Meet Sam", at: at(12, 40))
        #expect(base.things(at(12), daysAway: 5).first?.big == "Meet Sam")
    }

    @Test func afterDaysAwayWithNoSmallTaskOneLiftWillDo() throws {
        let plan = try base.trainingPlan()
        let all = base.things(at(12), plan: plan, daysAway: 4)
        #expect(all.first?.big == "Just the bench" && all.first?.target == .room(.training))
        #expect(all.count { $0.kind == .training } == 1)
    }

    @Test func afterDaysAwayWithNothingSmallItIsAFirstStepAndNeverAPrivateOne() throws {
        _ = try task("Pay rent", minutes: 5, due: at(0, day: 18))
        #expect(base.things(at(12), daysAway: 5).allSatisfy { $0.mid != "One thing is enough" })
        _ = try task("Sort the garage", minutes: 120, due: at(0, day: 15))
        let first = try #require(base.things(at(12), daysAway: 5).first)
        #expect(first.big == "Sort the garage" && first.mid == "One thing is enough" && !first.small.isEmpty)
    }

    @Test func aWorkoutPastItsTimeOffersTheShortOne() throws {
        let plan = try base.trainingPlan()
        let late = try #require(base.things(at(21), plan: plan).first { $0.kind == .training })
        #expect(late.small.hasPrefix("Or just the bench, about "), "\(late.small)")
    }

    // MARK: Notes

    @Test func aNoteOnTodaysThingOpensFromTheBoardWithoutItsWords() throws {
        let landlord = try engine.store.create(#require(engine.classes[.thing]), title: "Landlord")
        let note = try engine.perform(CreateNote(body: "@Landlord wants photos of the leak", on: at(12, day: 12)),
                                      by: .user).output
        _ = try task("Call him", at: at(18), about: landlord)
        let line = try #require(notices(at(12)).first { $0.target == .note(note.id) })
        #expect(line.text == "Your note on Landlord")
    }

    // MARK: Tasks

    @Test func oneLeftFromBeforeWaitsForWhatStartsSoonAndOffersAFirstStep() throws {
        _ = try task("Book the hotel", due: at(15, day: 18))
        _ = try task("Walk", at: at(12, 20), minutes: 25)
        let all = base.things(at(12)).filter { $0.kind == .task }
        #expect(all.map(\.big) == ["Walk", "Book the hotel"])
        #expect(all[0].small == "In 20 min, about 25 min")
        #expect(all[1].mid == "Since Sunday" && all[1].small == "Open the calendar for the hotel")
        #expect(base.things(at(9)).first { $0.kind == .task }?.big == "Book the hotel", "nothing else is near")
    }

    @Test func aWholeDayDueIsTodaysAndHasNoClock() throws {
        _ = try task("Return the book", due: at(0))
        #expect(base.things(at(12)).first { $0.kind == .task }?.mid == "Due today")
        #expect(base.things(at(12, day: 21)).allSatisfy { $0.kind != .task }, "not the day before")
        #expect(base.things(at(12, day: 23)).first { $0.kind == .task }?.mid == "Since Thursday")
    }

    @Test func atMostThreeTasksTakeATurn() throws {
        for hour in 13 ... 17 {
            _ = try task("T\(hour)", at: at(hour))
        }
        #expect(base.things(at(12)).filter { $0.kind == .task }.map(\.big) == ["T13", "T14", "T15"])
    }

    // MARK: The end of the day

    @Test func theEveningNamesTomorrowsFirstThingOnceTonightIsOver() throws {
        _ = try task("Walk", at: at(7, day: 23))
        let late = try task("Stretch", at: at(21))
        #expect(base.things(at(20)).allSatisfy { $0.kind != .tomorrow }, "tonight still has a thing")
        try engine.perform(SetTaskDone(task: late.id), by: .user)
        let thing = try #require(base.things(at(20, 30)).first { $0.kind == .tomorrow })
        #expect(thing.big == "Tomorrow" && thing.mid == "Walk at 7 am" && thing.target == .today)
        #expect(base.things(at(15)).allSatisfy { $0.kind != .tomorrow }, "not in the afternoon")
        #expect(OneThings.ahead(engine: engine, ranked: base.things(at(20, 30)), now: at(20, 30),
                                until: at(9, day: 23), calendar: base.calendar).count == 1, "one lit window")
    }

    @Test func theEveningIsSilentWithNothingToSayAndPrivateStaysPrivate() throws {
        #expect(base.things(at(21)).allSatisfy { $0.kind != .tomorrow })
        _ = try task("Therapy at the clinic", at: at(8, day: 23))
        let thing = try #require(base.things(at(21)).first { $0.kind == .tomorrow })
        #expect(thing.isPrivate && thing.mid == "Private at 8 am")
    }

    @Test func thePlansWorkoutIsOneThingThoughItIsARoutineToo() throws {
        let plan = try base.trainingPlan()
        let runs = (1 ... 8).map { RoutineRun(start: at(18, 15, day: 22 - $0), end: at(19, day: 22 - $0)) }
        let part = HomeSentence.RoutinesPart(
            facts: RoutinesLanding.facts(items: [.init(name: "Push A", count: 4, runs: runs)], running: nil,
                                         now: at(12), calendar: base.calendar),
            nextUsualStart: at(18, 15), nextRoutine: "Push A"
        )
        #expect(base.things(at(12), routines: part).contains { $0.kind == .routine })
        let all = base.things(at(12), plan: plan, routines: part)
        #expect(all.count { ($0.big + $0.mid).contains("Push A") } == 1 && all.contains { $0.kind == .training })
    }

    @Test func aListWithNothingLeftAsksNothing() throws {
        let list = try base.store.create(#require(engine.classes[.list]), title: "Packing")
        let item = try engine.perform(AddListItem(list: list.id, text: "socks"), by: .user).output
        #expect(base.things(at(12)).contains { $0.kind == .list })
        try engine.perform(CheckListItem(item: item.id, time: at(12, day: 19)), by: .user)
        #expect(base.things(at(12)).allSatisfy { $0.kind != .list })
    }

    // MARK: Walls

    @Test func noMoneyBodyHealthOrPrivateWordReachesHome() throws {
        let cake = try recipe("Lexapro cake")
        _ = try task("Bake", at: at(18), about: cake)
        _ = try task("Pay rent", at: at(19))
        _ = try task("Weigh in", at: at(19, 30))
        _ = try task("Pick up meds", due: at(0))
        try engine.perform(AddLeftover(what: "Lexapro cake", goesOutOn: at(0)), by: .user)
        for hour in [9, 17, 21] {
            let said = words(base.things(at(hour))) + notices(at(hour)).map(\.text).joined(separator: " ").lowercased()
            let mosaic = base.facts(at(hour)).nextTimed.map { $0.title.lowercased() } ?? ""
            #expect(!mosaic.contains("rent") && !mosaic.contains("bake"), "the mosaic's next: \(mosaic)")
            for word in ["lexapro", "rent", "weigh", "meds", "cake"] {
                #expect(!said.contains(word), "\(word) at \(hour): \(said)")
            }
        }
    }

    // MARK: The board

    @Test func rainIsSaidWhenItIsAheadAndNear() {
        let near = notices(at(12), rain: ("Rain", at(16)))
        #expect(near.contains { $0.text == "Rain from 4 pm" && $0.target == .weather })
        for hour in [11, 22] {
            #expect(!notices(at(12), rain: ("Rain", at(hour))).contains { $0.text.hasPrefix("Rain") })
        }
    }

    @Test func theBoardDropsWhatIsNoLongerNews() throws {
        _ = try engine.perform(CreateNote(body: "Weekend ideas"), by: .user)
        #expect(notices(at(20)).map(\.text).contains { $0.contains("edited at") }, "better than an empty board")
        _ = try task("Mail forms", at: at(21))
        #expect(!notices(at(20)).map(\.text).contains { $0.contains("edited at") })
    }

    @Test func theBoardLeavesOutWhatStandsUnderItUnlessItWouldRunShort() throws {
        try engine.perform(AddGroceries(lines: ["milk", "eggs"]), by: .user)
        let list = try base.store.create(#require(engine.classes[.list]), title: "Packing")
        _ = try engine.perform(AddListItem(list: list.id, text: "socks"), by: .user)
        let groceries = try #require(base.things(at(12)).first { $0.kind == .groceries })
        #expect(notices(at(12)).contains { $0.text.hasPrefix("Groceries") })
        #expect(notices(at(12), beside: groceries).contains { $0.text.hasPrefix("Groceries") }, "two rows to fill")
        _ = try task("Mail forms", at: at(15))
        let full = notices(at(12), beside: groceries)
        #expect(!full.contains { $0.text.hasPrefix("Groceries") } && full.contains { $0.text.hasPrefix("Packing") })
    }
}
