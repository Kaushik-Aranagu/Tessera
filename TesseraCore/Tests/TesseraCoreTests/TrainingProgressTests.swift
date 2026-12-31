import Foundation
@testable import TesseraCore
import Testing

/// What a lifter wants to know between workouts: how a lift is going, which muscles the week leaves out, and what to
/// aim for next when there is no weight to add or when the last time felt easy.
@MainActor
struct TrainingProgressTests {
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
    var now: Date {
        Date(timeIntervalSince1970: 1_791_979_200)
    }

    init() throws {
        classes = try store.prepareCatalog()
        engine = ActionEngine(store: store, classes: classes)
        ledger = TrainingLedger(store: store, classes: classes)
        plan = try #require(store.object(id: StarterContent.planID))
    }

    func exercise(_ name: String) throws -> ClassDef {
        try #require(store.allClasses().first { $0.name == name })
    }

    @discardableResult
    func train(_ name: String = "Bench Press", daysAgo: Double, _ sets: [(Double, Double)], isPrivate: Bool = false,
               felt: [SetFelt?] = []) throws -> ObjectRecord
    {
        let ended = now.addingTimeInterval(-daysAgo * 86400)
        let workout = try store.create(#require(classes[.workout]), title: isPrivate ? "Knee rehab day" : "Push")
        try store.set("endedAt", to: .date(ended), on: workout)
        let entry = try store.create(#require(classes[.exerciseEntry]), parent: workout)
        try store.setClassLink("exercise", on: entry, to: exercise(name))
        for (index, set) in sets.enumerated() {
            let made = try ledger.logSet(weight: set.0, reps: set.1, in: entry)
            if felt.indices.contains(index), let answer = felt[index] {
                try engine.perform(SayHowSetFelt(set: made.id, felt: answer), by: .user)
            }
        }
        return workout
    }

    // MARK: Progress

    @Test func twoSessionsAreTooEarlyToSay() throws {
        #expect(try ledger.progress(of: exercise("Bench Press"), now: now) == nil)
        try train(daysAgo: 7, [(80, 5)])
        try train(daysAgo: 3, [(85, 5)])
        let progress = try #require(try ledger.progress(of: exercise("Bench Press"), now: now))
        #expect(progress.direction == .new && progress.sessions == 2 && progress.idea == nil)
    }

    @Test func aNewBestInTheLastThreeIsClimbing() throws {
        for (days, weight) in [(20.0, 75.0), (15, 77.5), (10, 80), (5, 77.5)] {
            try train(daysAgo: days, [(weight, 5)])
        }
        let progress = try #require(try ledger.progress(of: exercise("Bench Press"), now: now))
        #expect(progress.direction == .climbing && progress.sinceBest == 1 && progress.measure == .estimate)
        #expect(progress.points.map(\.date) == progress.points.map(\.date).sorted())
    }

    @Test func fourSessionsOverTwoWeeksWithoutABestIsStuckAndOffersALoadableWeight() throws {
        for days in [22.0, 18, 14, 10, 6, 2] {
            try train(daysAgo: days, [(80, days == 22 ? 6 : 5), (80, 5)])
        }
        let progress = try #require(try ledger.progress(of: exercise("Bench Press"), now: now))
        #expect(progress.direction == .stuck && progress.sinceBest == 5)
        guard case let .lighter(weight, reps)? = progress.idea else {
            Issue.record("no lighter weight offered")
            return
        }
        #expect(weight == 72.5 && reps > 0)
        #expect(TrainingSentences.progress(progress) == "Holding near its best")
        #expect(TrainingSentences.idea(.lighter(weight: 72.5, reps: 8), unit: .kilograms)
            == "Try 72.5 kg for 8, then build back")
    }

    @Test func fourSessionsInOneWeekAreNotStuckYet() throws {
        for days in [6.0, 5, 4, 3, 2] {
            try train(daysAgo: days, [(80, 5)])
        }
        #expect(try ledger.progress(of: exercise("Bench Press"), now: now)?.direction == .steady)
    }

    @Test func aLongGapSaysSoAndNothingElse() throws {
        for days in [80.0, 70, 60, 50, 40, 35] {
            try train(daysAgo: days, [(80, 5)])
        }
        let progress = try #require(try ledger.progress(of: exercise("Bench Press"), now: now))
        #expect(progress.direction == .away(days: 35) && progress.idea == nil)
        #expect(TrainingSentences.progress(progress) == "Not for 5 weeks")
    }

    @Test func aPrivateWorkoutIsNeverRead() throws {
        try train(daysAgo: 3, [(80, 5)])
        try train(daysAgo: 2, [(200, 5)], isPrivate: true)
        let progress = try #require(try ledger.progress(of: exercise("Bench Press"), now: now))
        #expect(progress.sessions == 1 && progress.best.value < 100)
    }

    @Test func everyLiftAtOnceReadsTheSameAndStaysQuick() throws {
        let names = ["Bench Press", "Pull-Up", "Back Squat", "Deadlift", "Overhead Press", "Barbell Row"]
        for week in 0 ..< 150 {
            for (index, name) in names.enumerated() {
                try train(name, daysAgo: Double(week * 7 + index) + 0.5, [(name == "Pull-Up" ? 0 : 80, 5)])
            }
        }
        let lifts = try names.map(exercise)
        _ = ledger.progress(of: lifts, now: now)
        let start = ContinuousClock.now
        let all = ledger.progress(of: lifts, now: now)
        #expect(ContinuousClock.now - start < .milliseconds(Int(100 * LoadFactor.current())))
        #expect(all.count == 6)
        for lift in lifts {
            #expect(all[lift.id] == ledger.progress(of: lift, now: now))
        }
    }

    // MARK: Without added weight

    @Test func pullUpsAreReadByTheirReps() throws {
        for (days, reps) in [(20.0, 5.0), (15, 6), (10, 8), (5, 7)] {
            try train("Pull-Up", daysAgo: days, [(0, reps), (0, 4)])
        }
        let pullUp = try exercise("Pull-Up")
        let progress = try #require(ledger.progress(of: pullUp, now: now))
        #expect(progress.measure == .reps && progress.best.value == 8 && progress.direction == .climbing)
        // The next aim is one more than the shortest set, not "Same as last time".
        let target = ledger.nextTarget(for: pullUp)
        #expect(target.reps == 5 && target.reason == "One more rep than last time")
    }

    @Test func repsStopAtThePlansNumber() throws {
        let pullUp = try exercise("Pull-Up")
        try train("Pull-Up", daysAgo: 3, [(0, 30), (0, 30)])
        let target = ledger.nextTarget(for: pullUp)
        let slot = try #require(store.planSlot(for: pullUp))
        let high = store.number("repMax", of: slot) ?? store.classValue("repMax", of: pullUp)?.numericValue
        #expect(try Double(target.reps) == #require(high) && target.reason == "The plan's number")
    }

        @Test func addedWeightMakesItAWeightedLift() throws {
        try train("Pull-Up", daysAgo: 10, [(0, 10)])
        try train("Pull-Up", daysAgo: 5, [(10, 5)])
        let pullUp = try exercise("Pull-Up")
        #expect(ledger.progress(of: pullUp, now: now)?.measure == .estimate)
    }

    // MARK: Felt

    @Test func aFeltAnswerStaysAndMovesNoEstimate() throws {
        let workout = try train(daysAgo: 2, [(80, 5)], felt: [.easy])
        let set = try #require(ledger.sessions(of: exercise("Bench Press")).first?.sets.first)
        #expect(ledger.felt(set) == .easy && set.rpe == nil)
        #expect(abs(set.e1RM - 80 * (1 + 5.0 / 30)) < 0.01)
        let record = try #require(workout.orderedChildren.first?.orderedChildren.first)
        let undone = try engine.perform(SayHowSetFelt(set: record.id, felt: nil), by: .user)
        #expect(ledger.felt(set) == nil)
        try engine.undo(undone.record)
        #expect(ledger.felt(set) == .easy)
    }

    @Test func anEasyDayGoesUpEarlyAndAHardOneDoesNot() throws {
        let bench = try exercise("Bench Press")
        let low = try Double(#require(store.planSlot(for: bench).flatMap { store.number("repMin", of: $0) }))
        try train(daysAgo: 6, [(80, low), (80, low)])
        #expect(ledger.nextTarget(for: bench).weight == 80)
        try train(daysAgo: 4, [(80, low), (80, low)], felt: [.easy, nil])
        let up = ledger.nextTarget(for: bench)
        #expect(up.weight == 82.5 && up.reason == "Up 2.5 kg from last time, it felt easy")
        try train(daysAgo: 2, [(80, low), (80, low), (80, low)], felt: [.easy, .hard])
        #expect(ledger.nextTarget(for: bench).weight == 80)
        try train(daysAgo: 1, [(80, low), (80, low - 1)], felt: [.easy])
        #expect(ledger.nextTarget(for: bench).weight == 80)
    }

    // MARK: The week by muscle

    @Test func theWeekCountsWhatIsDoneAndWhatThePlanStillBrings() throws {
        try train(daysAgo: 1, [(80, 5), (80, 5), (80, 5)])
        let week = ledger.muscleWeek(plan: plan, now: now, calendar: calendar)
        let chest = try #require(week.rows.first { $0.id == "chest" })
        #expect(chest.done == 3 && chest.coming > 0 && chest.next != nil)
        let triceps = try #require(week.rows.first { $0.id == "triceps" })
        #expect(triceps.done == 1.5)
        // Nothing ahead: the plan's muscles are still listed, and short.
        let rest = ledger.muscleWeek(plan: plan, now: now, sessionsPerWeek: 1, calendar: calendar)
        #expect(rest.rows.allSatisfy { $0.coming == 0 } && rest.short.contains { $0.id == "back" })
        #expect(rest.rows.first?.isShort == true)
    }

    @Test func aMuscleThatOnlyHelpsIsNeverCalledShort() throws {
        let week = ledger.muscleWeek(plan: plan, now: now, sessionsPerWeek: 1, calendar: calendar)
        let thighs = try #require(week.rows.first { $0.id == "inner thighs" })
        #expect(!thighs.isMain && !thighs.isShort)
        #expect(week.short.contains { $0.id == "chest" })
    }

    @Test func twoBackMusclesInOneSetAreOneSetOfBack() throws {
        try train("Pull-Up", daysAgo: 1, [(0, 8), (0, 8)])
        let week = ledger.muscleWeek(plan: nil, now: now, calendar: calendar)
        let back = try #require(week.rows.first { $0.id == "back" })
        #expect(back.done == 2)
    }

    @Test func aWorkoutUnderWayIsNotCountedTwice() throws {
        let before = ledger.muscleWeek(plan: plan, now: now, calendar: calendar)
        let routine = try #require(store.linkedObjects("routines", of: plan).first)
        let workout = try engine.perform(StartRoutine(routine: routine.id, time: now), by: .user).output
        try engine.perform(LogSet(entry: workout.orderedChildren[0].id, weight: 60, reps: 8, time: now), by: .user)
        let during = ledger.muscleWeek(plan: plan, now: now, calendar: calendar)
        let was = try #require(before.rows.first { $0.id == "chest" })
        let chest = try #require(during.rows.first { $0.id == "chest" })
        #expect(chest.done == 1 && chest.total == was.total)
    }

    @Test func privateTrainingStaysOutOfTheWeek() throws {
        try train(daysAgo: 1, [(80, 5)], isPrivate: true)
        #expect(ledger.muscleWeek(plan: nil, now: now, calendar: calendar).rows.isEmpty)
    }

    @Test func theWeekReadsInPlainWords() {
        let thursday = now.addingTimeInterval(86400 / 2)
        func row(_ done: Double, _ coming: Double, next: Date?) -> MuscleWeek.Row {
            .init(id: "back", done: done, coming: coming, low: 10, high: 20, isMain: true, next: next)
        }
        #expect(TrainingSentences.ahead(row(8, 6, next: thursday), now: now, calendar: calendar)
            == "6 more from Thursday")
        #expect(TrainingSentences.ahead(row(4, 0, next: nil), now: now, calendar: calendar)
            == "Room for 6 more")
        #expect(TrainingSentences.ahead(row(2, 3, next: thursday), now: now, calendar: calendar)
            == "3 more from Thursday, room for 5")
        #expect(TrainingSentences.ahead(row(12, 0, next: nil), now: now, calendar: calendar) == "")
    }
}
