import Foundation
@testable import TesseraCore
import Testing

/// Something small to come back to, and the last four weeks as one number.
@MainActor
struct ShortWorkoutTests {
    let store = ObjectStore.open(inMemory: true)
    let classes: [SystemCatalog.Key: ClassDef]
    let engine: ActionEngine
    let ledger: TrainingLedger
    let plan: ObjectRecord
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.locale = Locale(identifier: "en_US")
        calendar.firstWeekday = 2
        return calendar
    }

    /// Wednesday, October 14, 2026, noon.
    let now = Date(timeIntervalSince1970: 1_791_979_200)

    init() throws {
        classes = try store.prepareCatalog()
        engine = ActionEngine(store: store, classes: classes)
        ledger = TrainingLedger(store: store, classes: classes)
        plan = try #require(store.object(id: StarterContent.planID))
    }

    func train(daysAgo: Int, title: String = "Push", sets: Int = 2) throws {
        let ended = now.addingTimeInterval(-Double(daysAgo) * 86400)
        let workout = try store.create(#require(classes[.workout]), title: title)
        try store.set("endedAt", to: .date(ended), on: workout)
        let entry = try store.create(#require(classes[.exerciseEntry]), parent: workout)
        try store.setClassLink("exercise", on: entry,
                               to: #require(store.allClasses().first { $0.name == "Bench Press" }))
        for _ in 0 ..< sets {
            _ = try ledger.logSet(weight: 80, reps: 5, in: entry)
        }
    }

    // MARK: Ten minutes

    @Test func onlyWhatFitsInTenMinutes() {
        // Three heavy sets with three minutes between them and one light one first are ten minutes.
        #expect(ShortWorkout.fit(planned: 4, rest: 180, warmsUp: true) == (3, 10))
        #expect(ShortWorkout.fit(planned: 4, rest: 90, warmsUp: false) == (4, 8))
        #expect(ShortWorkout.fit(planned: 2, rest: 60, warmsUp: false) == (2, 3))
        // One set always fits, however long he rests.
        #expect(ShortWorkout.fit(planned: 5, rest: 900, warmsUp: true) == (1, 3))
        for rest in stride(from: 0.0, through: 600, by: 30) {
            #expect(ShortWorkout.fit(planned: 8, rest: rest, warmsUp: true).minutes <= 10)
        }
    }

    @Test func namesReadAsHeWouldSayThem() {
        #expect(ShortWorkout.name(for: "Bench Press") == "Just the bench")
        #expect(ShortWorkout.name(for: "Romanian Deadlift") == "Just the Romanian deadlift")
        #expect(ShortWorkout.name(for: "DB Row") == "Just the DB row")
    }

    @Test func theFirstLiftOfTheDaysWorkout() throws {
        let short = try #require(ledger.shortWorkout(plan: plan, now: now, calendar: calendar))
        let routine = try #require(ledger.dueToday(in: plan, now: now, calendar: calendar)
            ?? ledger.nextRoutine(in: plan, now: now, calendar: calendar))
        #expect(short.routine == routine.id)
        #expect(store.linkedClass("exercise", of: routine.orderedChildren[0])?.id == short.exercise)
        #expect(short.name.hasPrefix("Just the "))
        #expect(short.minutes <= 10)
        #expect(ledger.shortWorkout(plan: nil, now: now, calendar: calendar) == nil)
    }

    @Test func nothingMoreOnceHeHasTrained() throws {
        try train(daysAgo: 0)
        #expect(ledger.shortWorkout(plan: plan, now: now, calendar: calendar) == nil)
    }

    @Test func aPrivateRoutineIsNeverNamed() throws {
        for routine in store.linkedObjects("routines", of: plan) {
            try engine.perform(RenameObject(object: routine.id, title: "Knee rehab day"), by: .user)
        }
        #expect(ledger.shortWorkout(plan: plan, now: now, calendar: calendar) == nil)
    }

    @Test func startingItMakesOneLiftAndMovesThePlanOn() throws {
        let short = try #require(ledger.shortWorkout(plan: plan, now: now, calendar: calendar))
        let workout = try engine.perform(StartShortWorkout(short, time: now), by: .user).output
        #expect(workout.orderedChildren.count == 1)
        let entry = try #require(workout.orderedChildren.first)
        #expect(store.linkedClass("exercise", of: entry)?.id == short.exercise)
        #expect(store.number("targetSets", of: entry) == Double(short.sets))
        #expect(store.linkedObjects("routine", of: workout).first?.id == short.routine)
        #expect(store.linkedObjects("slot", of: entry).count == 1)

        for minute in [0.0, 4, 8] {
            let set = try ledger.logSet(weight: 60, reps: 5, in: entry)
            try store.set("loggedAt", to: .date(now.addingTimeInterval(minute * 60)), on: set)
        }
        try store.set("endedAt", to: .date(now.addingTimeInterval(600)), on: workout)
        let next = try #require(ledger.nextRoutine(in: plan, now: now.addingTimeInterval(86400), calendar: calendar))
        #expect(next.id != short.routine)
        // Eight minutes on one lift says nothing about how long the whole workout takes.
        let routine = try #require(store.object(id: short.routine))
        #expect(TrainingStats(store: store, classes: classes).usualMinutes(of: routine) == nil)
    }

    // MARK: Four weeks

    @Test func theLookBackSaysMoreAndNeverFewer() throws {
        #expect(ledger.lookBack(now: now, calendar: calendar) == LookBack(workouts: 0, sets: 0, more: nil))
        for day in [1, 5, 12, 20] {
            try train(daysAgo: day)
        }
        try train(daysAgo: 40)
        // Nothing older than the four weeks before: too new to compare.
        #expect(ledger.lookBack(now: now, calendar: calendar) == LookBack(workouts: 4, sets: 8, more: nil))
        try train(daysAgo: 90)
        #expect(ledger.lookBack(now: now, calendar: calendar).more == 3)
        for day in [30, 33, 36, 45] {
            try train(daysAgo: day)
        }
        #expect(ledger.lookBack(now: now, calendar: calendar).more == nil)
    }

    @Test func privateWorkoutsAreNotCounted() throws {
        try train(daysAgo: 2)
        try train(daysAgo: 3, title: "Knee rehab day")
        #expect(ledger.lookBack(now: now, calendar: calendar).workouts == 1)
    }
}
