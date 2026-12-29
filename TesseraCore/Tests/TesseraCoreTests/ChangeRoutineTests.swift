import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// The Deck's Change and Add a best: a next weight on a slot, one Undo for a round of edits, a best typed in by hand.
@MainActor
struct ChangeRoutineTests {
    let store: ObjectStore
    let classes: [SystemCatalog.Key: ClassDef]
    let engine: ActionEngine
    let ledger: TrainingLedger
    let pushA: ObjectRecord

    init() throws {
        store = ObjectStore.open(inMemory: true)
        classes = try store.prepareCatalog()
        engine = ActionEngine(store: store, classes: classes)
        ledger = TrainingLedger(store: store, classes: classes)
        pushA = try #require(store.object(id: SystemCatalog.stableID("starter.routine.pushA")))
    }

    private var bench: ObjectRecord {
        pushA.orderedChildren[0]
    }

    private func benchClass() throws -> ClassDef {
        try #require(store.linkedClass("exercise", of: bench))
    }

    /// Push A started, its bench done at a weight, and finished.
    @discardableResult
    private func train(_ weight: Double, reps: Double = 8) throws -> ObjectRecord {
        let workout = try engine.perform(StartRoutine(routine: pushA.id), by: .user).output
        for _ in 0 ..< 3 {
            try engine.perform(LogSet(entry: workout.orderedChildren[0].id, weight: weight, reps: reps), by: .user)
        }
        try engine.perform(FinishWorkout(workout: workout.id), by: .user)
        return workout
    }

    private func look() -> [String] {
        [pushA.title] + pushA.orderedChildren.map { slot in
            let numbers = ["sets", "repMin", "repMax", "nextWeight"].map { "\(store.number($0, of: slot) ?? -1)" }
            return "\(store.linkedClass("exercise", of: slot)?.name ?? "?") \(numbers) \(slot.sortIndex)"
        }
    }

    @Test(arguments: [75.0, 80, 90]) func aNextWeightOpensTheNextWorkoutOnce(picked: Double) throws {
        try train(80)
        let plain = try ledger.nextTarget(for: benchClass(), slot: bench)
        // Undone before the workout, the rule's own weight is back.
        let first = try engine.perform(EditSlot(slot: bench.id, nextWeight: picked), by: .user)
        engine.undo(first.record)
        let back = try ledger.nextTarget(for: benchClass(), slot: bench)
        #expect(back.weight == plain.weight && back.reps == plain.reps && back.reason == plain.reason)

        let edit = try engine.perform(EditSlot(slot: bench.id, nextWeight: picked), by: .user)
        #expect(try ledger.nextTarget(for: benchClass(), slot: bench).weight == picked)

        let workout = try engine.perform(StartRoutine(routine: pushA.id), by: .user).output
        let entry = workout.orderedChildren[0]
        #expect(store.number("targetWeight", of: entry) == picked)
        #expect(ledger.prefill(for: entry).weight == picked)
        // A workout thrown away before a set keeps the pick for the next one.
        try engine.perform(DeleteObject(object: workout.id), by: .user)
        #expect(ledger.nextWeight(of: bench) == picked)

        // Lifted once, the rule decides again.
        try train(picked)
        #expect(ledger.nextWeight(of: bench) == nil)
        #expect(try ledger.nextTarget(for: benchClass(), slot: bench).reason != "The weight you picked")

        engine.undo(edit.record)
        #expect(store.number("nextWeight", of: bench) == nil)
    }

    @Test func aNextWeightGoesWithTheLiftItWasFor() throws {
        try engine.perform(EditSlot(slot: bench.id, nextWeight: 60), by: .user)
        let other = try #require(store.classDef(id: SystemCatalog.stableID("library.dbBenchPress")))
        let swap = try engine.perform(SwapSlotExercise(slot: bench.id, exercise: other.id), by: .user)
        #expect(ledger.nextWeight(of: bench) == nil)
        engine.undo(swap.record)
        #expect(ledger.nextWeight(of: bench) == 60)
        #expect(throws: ActionError.self) { try engine.perform(EditSlot(slot: bench.id, nextWeight: -5), by: .user) }
    }

    @Test func aRoundOfEditsHasOneUndo() throws {
        let before = look()
        let count = engine.history().count
        let slots = pushA.orderedChildren
        let squat = try #require(store.classDef(id: SystemCatalog.stableID("library.dbBenchPress")))
        let action = ChangeRoutine(routine: pushA.id, edits: [
            .edit(EditSlot(slot: slots[0].id, sets: 5, repMin: 5, repMax: 5, nextWeight: 84)),
            .remove(RemoveSlot(slot: slots[1].id)),
            .move(MoveSlot(slot: slots[3].id, toIndex: 0)),
            .add(AddSlot(routine: pushA.id, exercise: squat.id, sets: 3, repMin: 10, repMax: 10, nextWeight: 20),
                 toIndex: 1),
            .rename("Push A, heavy"),
        ])
        // The same action read back from the log's form.
        let data = try JSONEncoder().encode(action)
        let record = try engine.perform(named: "changeRoutine", arguments: data, by: .user)
        #expect(record.summary == "Push A, heavy, changed" && engine.history().count == count + 1)
        let after = look()
        #expect(pushA.orderedChildren.first?.id == slots[3].id && !pushA.orderedChildren.contains(slots[1]))
        #expect(store.linkedClass("exercise", of: pushA.orderedChildren[1])?.id == squat.id)
        #expect(pushA.orderedChildren.map(\.sortIndex) == Array(0 ..< pushA.orderedChildren.count))
        #expect(engine.undo(record) == .applied)
        #expect(look() == before)
        #expect(engine.redo(record) == .applied)
        #expect(look() == after)
    }

    @Test func aRoundWithOneBadEditChangesNothing() throws {
        let before = look()
        let other = try #require(store.object(id: SystemCatalog.stableID("starter.routine.pullA")))
        let bad: [ChangeRoutine.Edit] = [
            .edit(EditSlot(slot: bench.id, sets: 50)), .remove(RemoveSlot(slot: other.orderedChildren[0].id)),
            .rename("  "),
        ]
        for edit in bad {
            #expect(throws: ActionError.self) {
                try engine.perform(ChangeRoutine(routine: pushA.id, edits: [
                    .edit(EditSlot(slot: bench.id, sets: 5)), edit,
                ]), by: .user)
            }
            #expect(look() == before)
        }
        #expect(throws: ActionError.self) {
            try engine.perform(ChangeRoutine(routine: pushA.id, edits: []), by: .user)
        }
    }

    @Test func aTypedBestCountsInTheBestsOnly() throws {
        try train(80)
        let lift = try benchClass()
        let now = Date.now
        let sets = ledger.weeklySets(weekContaining: now)
        let sessions = ledger.sessions(of: lift).map(\.id)
        let trend = ledger.trend(of: lift)
        let target = ledger.nextTarget(for: lift, slot: bench)
        let volume = ledger.records(for: lift).bestSessionVolume

        let done = try engine.perform(AddBest(exercise: lift.id, weight: 225, reps: 5, day: now, unit: .pounds),
                                      by: .user)
        let kilograms = MassUnit.pounds.toKilograms(225)
        #expect(ledger.bestSet(of: lift)?.id == done.output.id)
        #expect(ledger.records(for: lift).bestWeightByReps[5] == kilograms)
        #expect(ledger.typedBests(of: lift).map(\.set.weight) == [kilograms])
        #expect(ledger.typedBests(of: lift).first?.day == now)
        #expect(store.value("source", of: done.output)?.stringValue == "typed")
        // The bar for the next record moves with it.
        #expect(ledger.recordsBeaten(weight: 90, reps: 5, for: lift).isEmpty)

        #expect(ledger.weeklySets(weekContaining: now) == sets && ledger.trend(of: lift) == trend)
        #expect(ledger.sessions(of: lift).map(\.id) == sessions)
        #expect(ledger.nextTarget(for: lift, slot: bench) == target)
        #expect(ledger.records(for: lift).bestSessionVolume == volume)
        func ask(_ kind: String, _ field: String? = nil) throws -> Double? {
            try QueryEngine.run(Query(from: ["set"], agg: .init(kind: kind, field: field)), engine: engine).value
        }
        #expect(try ask("count") == 3)
        #expect(try ask("max", "weight") == kilograms)

        engine.undo(done.record)
        #expect(ledger.typedBests(of: lift).isEmpty && ledger.bestSet(of: lift)?.weight == 80)
        engine.redo(done.record)
        #expect(ledger.typedBests(of: lift).count == 1)
        let entry = try #require(ledger.typedBests(of: lift).first?.id)
        try engine.perform(DeleteObject(object: entry), by: .user)
        #expect(ledger.typedBests(of: lift).isEmpty)
    }

    @Test func aTypedBestNeedsRealNumbersAndADayBehindHim() throws {
        let lift = try benchClass()
        for (weight, reps, day) in [(-1.0, 5.0, Date.now), (80, 0, .now), (80, 5, .now.addingTimeInterval(90000))] {
            #expect(throws: ActionError.self) {
                try engine.perform(AddBest(exercise: lift.id, weight: weight, reps: reps, day: day), by: .user)
            }
        }
        #expect(ledger.typedBests(of: lift).isEmpty)
    }
}
