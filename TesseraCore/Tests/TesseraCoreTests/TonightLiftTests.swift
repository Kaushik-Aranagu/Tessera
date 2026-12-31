import Foundation
@testable import TesseraCore
import Testing

/// The Deck's bar: tonight's lifts and the weight he picks for one.
@MainActor
struct TonightLiftTests {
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

    private func train(_ weight: Double) throws {
        let workout = try engine.perform(StartRoutine(routine: pushA.id), by: .user).output
        for _ in 0 ..< 3 {
            try engine.perform(LogSet(entry: workout.orderedChildren[0].id, weight: weight, reps: 8), by: .user)
        }
        try engine.perform(FinishWorkout(workout: workout.id), by: .user)
    }

    /// A workout laid out and not started, its first lift bench, from the routine's slot or on its own.
    private func laidOut(slot: ObjectRecord?) throws -> (workout: ObjectRecord, entry: ObjectRecord) {
        let bench = try #require(store.linkedClass("exercise", of: pushA.orderedChildren[0]))
        let workout = try store.create(#require(classes[.workout]), title: "Tonight")
        let entry = try engine.perform(AddExercise(workout: workout.id, exercise: bench.id, targetSets: 3,
                                                   targetReps: 8, targetWeight: 80), by: .user).output
        if let slot {
            try store.setLinks("slot", on: entry, to: [slot])
        }
        return (workout, entry)
    }

    @Test func aRoutineGivesItsLiftsInOrder() throws {
        let first = ledger.tonightLifts(of: pushA, unit: .kilograms)
        #expect(first.map(\.id) == pushA.orderedChildren.map(\.id))
        #expect(first[0].planned == 20 && first[0].last == nil && first[0].bar == 20)
        #expect(first[0].plates == [25, 20, 15, 10, 5, 2.5, 1.25] && first[0].platesPerSide(82.5) == [25, 5, 1.25])
        try train(80)
        let bench = ledger.tonightLifts(of: pushA, unit: .kilograms)[0]
        #expect(bench.last == 80 && bench.equipment == .barbell && bench.sets > 0 && bench.reps > 0)
        for lift in first {
            #expect((lift.bar == nil) == lift.plates.isEmpty && lift.loads == lift.loads.sorted())
        }
    }

    @Test func poundsUseThePoundGym() throws {
        let first = ledger.tonightLifts(of: pushA, unit: .pounds)
        #expect(first[0].bar == 45 && first[0].planned == 45 && first[0].plates == [45, 35, 25, 10, 5, 2.5])
        #expect(first[0].platesPerSide(185) == [45, 25] && first[0].loads.contains(405))
        for lift in first {
            #expect(lift.loads.allSatisfy { $0.truncatingRemainder(dividingBy: 2.5) == 0 }, "\(lift.name)")
            #expect(zip(lift.loads.dropFirst(), lift.loads).allSatisfy { $0 - $1 >= 2.5 }, "\(lift.name)")
        }
        // A weight lifted in pounds comes back as it was lifted.
        try train(MassUnit.pounds.toKilograms(185))
        #expect(ledger.tonightLifts(of: pushA, unit: .pounds)[0].last == 185)
        #expect(ledger.tonightLifts(of: pushA, unit: .pounds)[0].lastOpening == 185)
    }

    /// Last time went 60, 80, 80: the workout opens at 60, so the bar says 60, on the routine and on the workout.
    @Test func theBarShowsWhatSetOneOpensAt() throws {
        let first = try engine.perform(StartRoutine(routine: pushA.id), by: .user).output
        for weight in [60.0, 80, 80] {
            try engine.perform(LogSet(entry: first.orderedChildren[0].id, weight: weight, reps: 5), by: .user)
        }
        try engine.perform(FinishWorkout(workout: first.id), by: .user)
        let onRoutine = ledger.tonightLifts(of: pushA, unit: .kilograms)
        #expect(onRoutine[0].planned == 60 && onRoutine[0].last == 80 && onRoutine[0].lastOpening == 60)
        let workout = try engine.perform(StartRoutine(routine: pushA.id), by: .user).output
        let onWorkout = ledger.tonightLifts(of: workout, unit: .kilograms)
        #expect(onWorkout.map(\.planned) == onRoutine.map(\.planned))
        #expect(onWorkout.map(\.lastOpening) == onRoutine.map(\.lastOpening) && onWorkout[1].lastOpening == nil)
        for (lift, entry) in zip(onWorkout, workout.orderedChildren) {
            #expect(lift.planned == ledger.prefill(for: entry).weight, "\(lift.name)")
        }
        // It is set 1's weight still, once he has logged a heavier one.
        try engine.perform(LogSet(entry: workout.orderedChildren[0].id, weight: 85, reps: 5), by: .user)
        #expect(ledger.tonightLifts(of: workout, unit: .kilograms)[0].planned == 60)
    }

    /// A plan under last time opens at last time, unless he picked it; reps with no weight open at the light start.
    @Test func aTargetUnderLastTimeOpensAtLastTime() throws {
        try train(100)
        let (workout, entry) = try laidOut(slot: nil)
        #expect(ledger.tonightLifts(of: workout, unit: .kilograms).map(\.planned) == [100])
        try engine.perform(PickTonightWeight(item: entry.id, weight: 80), by: .user)
        #expect(ledger.tonightLifts(of: workout, unit: .kilograms).map(\.planned) == [80])
        let squat = try #require(store.classDef(id: SystemCatalog.stableID("library.backSquat")))
        let added = try engine.perform(AddExercise(workout: workout.id, exercise: squat.id, targetReps: 8), by: .user)
            .output
        #expect(ledger.prefill(for: added).weight == 20 && ledger.prefill(for: added).isFirstTime)
        #expect(ledger.tonightLifts(of: workout, unit: .kilograms).last?.planned == 20)
    }

    /// The saved "next step" line has the weight that opens, and follows him set by set.
    @Test func theNextStepHasTheSameWeight() throws {
        try train(100)
        let (workout, entry) = try laidOut(slot: nil)
        try engine.perform(StartWorkout(workout: workout.id), by: .user)
        let table = ProcessTable(engine: engine)
        func line(_ set: Int, _ weight: String) -> String {
            "Bench Press, set \(set): \(weight) kg × 8"
        }
        #expect(table.running()?.nextStep == line(1, "100") && table.running()?.resumePoint?.weight == 100)
        #expect(ledger.tonightLifts(of: workout, unit: .kilograms)[0].planned == 100)
        // Set 2 opens at what he just lifted, not at the plan's 80.
        try engine.perform(LogSet(entry: entry.id, weight: 90, reps: 8), by: .user)
        #expect(table.running()?.nextStep == line(2, "90") && ledger.prefill(for: entry).weight == 90)
    }

    @Test func aPrivateRoutineGivesNone() throws {
        try engine.perform(RenameObject(object: pushA.id, title: "Lexapro dose"), by: .user)
        #expect(ledger.tonightLifts(of: pushA, unit: .kilograms).isEmpty)
    }

    @Test(arguments: [70.0, 90]) func aPickOnTheRoutineOpensTheWorkout(picked: Double) throws {
        try train(80)
        let slot = pushA.orderedChildren[0]
        let before = ledger.tonightLifts(of: pushA, unit: .kilograms)
        let pick = try engine.perform(PickTonightWeight(item: slot.id, weight: picked), by: .user)
        #expect(ledger.tonightLifts(of: pushA, unit: .kilograms)[0].planned == picked)
        engine.undo(pick.record)
        #expect(ledger.tonightLifts(of: pushA, unit: .kilograms) == before)
        try engine.perform(PickTonightWeight(item: slot.id, weight: picked), by: .user)
        let workout = try engine.perform(StartRoutine(routine: pushA.id), by: .user).output
        #expect(ledger.prefill(for: workout.orderedChildren[0]).weight == picked)
    }

    @Test(arguments: [true, false]) func aPickOnAWorkoutOpensItsFirstSet(hasSlot: Bool) throws {
        try train(80)
        let slot = pushA.orderedChildren[0]
        let (workout, entry) = try laidOut(slot: hasSlot ? slot : nil)
        let pick = try engine.perform(PickTonightWeight(item: entry.id, weight: 70), by: .user)
        #expect(ledger.prefill(for: entry).weight == 70 && store.number("nextWeight", of: slot) == (hasSlot ? 70 : nil))
        #expect(ledger.tonightLifts(of: workout, unit: .kilograms).map(\.planned) == [70])
        // One Undo takes the entry and the slot back.
        engine.undo(pick.record)
        #expect(ledger.prefill(for: entry).weight == 80 && store.number("nextWeight", of: slot) == nil)
        try engine.perform(PickTonightWeight(item: entry.id, weight: 70), by: .user)
        try engine.perform(StartWorkout(workout: workout.id), by: .user)
        #expect(ledger.prefill(for: entry).weight == 70)
        #expect(throws: ActionError.self) {
            try engine.perform(PickTonightWeight(item: entry.id, weight: 60), by: .user)
        }
        // Another exercise swapped in has its own weight.
        let other = try #require(store.linkedClass("exercise", of: pushA.orderedChildren[1]))
        try engine.perform(SwapEntryExercise(entry: entry.id, exercise: other.id, targetWeight: 30), by: .user)
        #expect(ledger.prefill(for: entry).weight == 30)
        #expect(throws: ActionError.self) {
            try engine.perform(PickTonightWeight(item: slot.id, weight: -1), by: .user)
        }
    }
}
