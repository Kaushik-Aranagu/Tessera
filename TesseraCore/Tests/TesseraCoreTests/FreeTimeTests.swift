import Foundation
@testable import TesseraCore
import Testing

/// Sheet 429: what fits the time he has, only from lengths he has shown three times. And sheet 430: what he finished
/// today, for its star.
@MainActor
struct FreeTimeTests {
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

    /// The task done on each day with these minutes, through a process.
    private func did(_ title: String, minutes: [Int], from hour: Int = 9) throws {
        for (index, length) in minutes.enumerated() {
            let task = try engine.perform(CreateTask(title: title), by: .user).output
            let start = at(hour, day: 10 + index)
            let process = try engine.perform(StartProcess(subject: task.id, ownerApp: "Tasks", time: start),
                                             by: .user).output
            try engine.perform(EndProcess(process: process.id, reason: .done, time: start + Double(length) * 60),
                               by: .user)
            try base.store.set("isDone", to: .bool(true), on: task)
        }
    }

    private func routine(_ name: String, step minutes: Int?, days: Int) throws -> ObjectRecord {
        let routine = try engine.perform(PlantRoutine(name: name), by: .user).output
        if let minutes {
            try engine.perform(AddRoutineStep(parent: routine.id, title: name, minutes: minutes), by: .user)
        }
        for back in 0 ..< days {
            try engine.perform(TendRoutine(routine: routine.id, at: at(9, day: 21 - back)), by: .user)
        }
        return routine
    }

    private func free(_ minutes: Int, plan: ObjectRecord? = nil, now: Date? = nil) throws -> FreeTime {
        let all = OneThings.freeTime(engine: engine, facts: base.facts(now ?? at(12)), plan: plan,
                                     calendar: base.calendar)
        #expect(all.map(\.minutes) == FreeTime.steps)
        return try #require(all.first { $0.minutes == minutes })
    }

    @Test func twiceIsNotALengthAndThreeTimesIs() throws {
        try did("Water the plants", minutes: [4, 5])
        let open = try engine.perform(CreateTask(title: "Water the plants"), by: .user).output
        #expect(try free(5).first == nil && free(5).mid == "Nothing timed yet")
        try did("Water the  Plants", minutes: [4], from: 15)
        let five = try free(5)
        #expect(five.big == "Water the plants" && five.small == "You take about 4 min")
        #expect(five.first?.done == .task(open.id) && five.header == "In 5 min" && five.mid.isEmpty)
    }

    @Test func aRunHeLeftOrThatIsTooLongIsNotALength() throws {
        try did("Sort the mail", minutes: [6, 7])
        let task = try engine.perform(CreateTask(title: "Sort the mail"), by: .user).output
        let first = try engine.perform(StartProcess(subject: task.id, ownerApp: "Tasks", time: at(9, day: 14)),
                                       by: .user).output
        try engine.perform(SuspendProcess(process: first.id, time: at(9, 5, day: 14)), by: .user)
        try engine.perform(ResumeProcess(process: first.id, time: at(9, 50, day: 14)), by: .user)
        try engine.perform(EndProcess(process: first.id, reason: .done, time: at(9, 55, day: 14)), by: .user)
        try did("Sort the mail", minutes: [400], from: 12)
        #expect(try free(60).first == nil)
    }

    @Test func theLongestThatFitsLeadsAndTheRestFollows() throws {
        let plan = try base.trainingPlan()
        _ = try routine("Stretch", step: 10, days: 3)
        _ = try routine("Tidy", step: 5, days: 4)
        #expect(try free(5, plan: plan).big == "Tidy" && free(5, plan: plan).small == "About 5 min, as you set it")
        let ten = try free(10, plan: plan)
        #expect(ten.big == "Stretch" && ten.names == "Stretch" && ten.first?.kind == .routine)
        let fifteen = try free(15, plan: plan)
        #expect(fifteen.big == "Stretch" && fifteen.mid == "Then Tidy" && fifteen.small == "About 15 min for both")
        #expect(fifteen.names == "Stretch, then Tidy")
        // The workout is 45 min, from its first set to its last.
        let most = try free(45, plan: plan)
        #expect(most.big == "Push A" && most.mid == "Bench Press first" && most.small == "You take about 45 min")
        let hour = try free(60, plan: plan)
        #expect(hour.big == "Push A" && hour.mid == "Then Stretch, then Tidy" && hour.header == "In an hour")
        #expect(hour.small == "About 1 hr for all three" && hour.names == "Push A and two more")
    }

    @Test func whatIsDoneTodayOrUnsetIsLeftOut() throws {
        _ = try routine("Journal", step: nil, days: 6)
        let stretch = try routine("Stretch", step: 10, days: 6)
        #expect(try free(30).big == "Stretch")
        try engine.perform(TendRoutine(routine: stretch.id, at: at(10)), by: .user)
        #expect(try free(30).first == nil && free(30).big == "Rest")
    }

    @Test func nothingPrivateOrAboutMoneyFits() throws {
        for title in ["Pay rent", "Lexapro refill"] {
            try did(title, minutes: [5, 5, 5])
            _ = try engine.perform(CreateTask(title: title), by: .user)
        }
        #expect(try free(60).first == nil)
    }

    @Test func aTimeAheadWaitsAndTheShopKnowsItsLength() throws {
        try did("Call Sam", minutes: [5, 6, 7])
        _ = try engine.perform(CreateTask(title: "Call Sam", startsAt: at(18)), by: .user)
        #expect(try free(10).first == nil)
        for day in 10 ... 12 {
            try engine.perform(AddGroceries(lines: ["milk"]), by: .user)
            try engine.perform(StartShop(time: at(16, day: day)), by: .user)
            try engine.perform(FinishShop(time: at(16, 25, day: day)), by: .user)
        }
        try engine.perform(AddGroceries(lines: ["eggs", "rice"]), by: .user)
        let thirty = try free(30)
        #expect(thirty.big == "Groceries" && thirty.small == "You take about 25 min" && thirty.first?
            .kind == .groceries)
        #expect(try free(15).mid == "Nothing that short is waiting")
    }

    @Test func aTimeHeSaysLandsOnTheStepUnderIt() {
        #expect([3, 5, 12, 20, 59, 90].map { FreeTime.steps[FreeTime.step(for: $0)] } == [5, 5, 10, 15, 45, 60])
    }

    // MARK: Stars

    private func stars(_ now: Date = .now) -> [DoneThing] {
        DoneToday.things(engine: engine, now: now)
    }

    @Test func aFinishIsOneStarAndUndoTakesItBack() throws {
        let task = try engine.perform(CreateTask(title: "Call the landlord"), by: .user).output
        #expect(stars().isEmpty)
        let done = try engine.perform(SetTaskDone(task: task.id), by: .user)
        #expect(stars().map(\.name) == ["Call the landlord"] && stars().first?.id == task.id)
        #expect(stars().first?.accent == .ink)
        engine.undo(done.record)
        #expect(stars().isEmpty)
    }

    @Test func moneyHealthAndPrivateThingsMakeNoStar() throws {
        for title in ["Pay rent", "Lexapro refill", "Weigh in"] {
            let task = try engine.perform(CreateTask(title: title), by: .user).output
            try engine.perform(SetTaskDone(task: task.id), by: .user)
        }
        #expect(stars().isEmpty)
    }

    @Test func aRoutineAShopAndADishEachMakeOneAndTheyLeaveAtFour() throws {
        let stretch = try engine.perform(PlantRoutine(name: "Stretch"), by: .user).output
        try engine.perform(TendRoutine(routine: stretch.id), by: .user)
        try engine.perform(AddGroceries(lines: ["milk"]), by: .user)
        try engine.perform(StartShop(), by: .user)
        try engine.perform(FinishShop(), by: .user)
        let tacos = try engine.perform(CreateRecipe(text: "Tacos\nIngredients\n1 onion\nMethod\n1. Fry it."),
                                       by: .user).output
        _ = try engine.perform(CreateTask(title: "Cook tacos", startsAt: .now, about: [tacos.id]), by: .user)
        let cook = try engine.perform(StartCooking(recipe: tacos.id), by: .user).output
        try engine.perform(FinishCooking(cook: cook.id), by: .user)
        #expect(stars().map(\.name) == ["Stretch", "Groceries", "Tacos"], "\(stars().map(\.name))")
        #expect(stars().map(\.id) == [stretch.id, Groceries.listID, tacos.id])
        #expect(stars(.now.addingTimeInterval(86400)).isEmpty)
    }
}
