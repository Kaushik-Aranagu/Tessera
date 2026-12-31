import Foundation
@testable import Tessera
import TesseraCore
import Testing

@MainActor
struct WorkoutSessionTests {
    let container = TesseraSchema.makeContainer(inMemory: true)
    /// Held for the whole test: sessions keep an unowned reference to their model.
    let model: AppModel

    init() {
        model = AppModel(context: container.mainContext, launchDefaults: .testSuite())
    }

    private func startedSession() throws -> (AppModel, WorkoutSession) {
        DemoData.prepare(model)
        let workout = try #require(model.tonightWorkout())
        model.startWorkout(workout)
        return try (model, #require(model.session))
    }

    /// QA on #856: a private routine's title never reaches the Lock Screen, the UNDO line or the context line.
    @Test func aPrivateTitleIsMaskedInTheLiveActivityAndTheSessionsTitle() throws {
        let routine = try #require(model.todaysRoutine())
        try model.engine.perform(RenameObject(object: routine.id, title: "Knee rehab day"), by: .user)
        model.startRoutine(routine)
        let session = try #require(model.session)
        #expect(session.shownTitle == "Private workout")
        #expect(RestActivityController.attributes(for: session).workoutTitle == "Private workout")
        #expect(!WorkoutLines.context(session, phase: session.phase()).lowercased().contains("rehab"))
        model.endWorkout()

        try model.engine.perform(RenameObject(object: routine.id, title: "Push Day A"), by: .user)
        model.startRoutine(routine)
        let plain = try #require(model.session)
        #expect(RestActivityController.attributes(for: plain).workoutTitle == "Push Day A")
    }

    /// Closing a finished workout leaves the Deck nothing to pick up, on either workout screen.
    @Test func leavingAFinishedWorkoutEndsIt() throws {
        let (model, session) = try startedSession()
        session.logSet()
        session.finish()
        #expect(session.finishedAt != nil && model.session != nil, "the Done page still shows it")
        model.leaveFinished(session)
        #expect(model.session == nil && !model.isWorkoutPresented)
    }

    /// A board in pounds saves what it shows: 80 lb was turned into kilograms twice and saved as 36.
    @Test(arguments: [MassUnit.pounds, .kilograms])
    func aSetIsSavedAsTheBoardShowsIt(unit: MassUnit) throws {
        let (model, session) = try startedSession()
        let entry = try #require(session.currentEntry)
        let kilograms = unit.toKilograms(80)
        let set = try model.engine.perform(
            WorkoutSession.set(entry: entry.id, kilograms: kilograms, reps: 8, rpe: nil, source: .hold, unit: unit),
            by: .user
        )
        #expect(try abs(#require(model.store.number("weight", of: set.output)) - kilograms) < 0.001)
        #expect(set.record.summary.contains("80 \(unit.symbol) "))
    }

    /// Gym day: after every set hit the top of the range, the live dial opens at the raised weight, not last week's.
    @Test func aRaisedTargetOpensTheLiveDial() throws {
        let routine = try #require(model.todaysRoutine())
        model.startRoutine(routine)
        var session = try #require(model.session)
        let entry = try #require(session.currentEntry)
        let slot = try #require(model.store.linkedObjects("slot", of: entry).first)
        let top = try #require(model.store.number("repMax", of: slot))
        for _ in 0 ..< 3 {
            try model.engine.perform(LogSet(entry: entry.id, weight: 60, reps: top), by: .user)
        }
        model.endWorkout()

        model.startRoutine(routine)
        session = try #require(model.session)
        #expect(session.weight > 60)
        #expect(session.targetReason == "From the plan")
    }

    @Test func setsOpenPrefilledSoOneHoldLogsThem() throws {
        let (_, session) = try startedSession()
        #expect(session.phase() == .set)
        #expect(session.currentSetNumber == 1)
        // Core's prefill: set 1 opens at last time's set 1 (82.5 × 7, three days ago).
        #expect(session.weight == 82.5 && session.reps == 7)
        #expect(session.targetReason == nil)
        #expect(session.isAtPrefill)
        // Bench is plate-loaded: detents and plates come from Core's weight dial.
        #expect(session.detents.first == 20)
        #expect(session.detents.contains(82.5))
        #expect(session.platesPerSide == [25, 5, 1.25])
    }

    @Test func oneHoldOnThePrefillLogsItThroughLogNextSet() throws {
        let (model, session) = try startedSession()
        session.logSet()
        #expect(model.engine.history(limit: 1).first?.action == "logNextSet")
        // Set 2 keeps today's weight with last time's set-2 reps (82.5 × 6).
        #expect(session.weight == 82.5 && session.reps == 6)
        session.skipRest()
        session.reps = 8
        session.logSet()
        #expect(model.engine.history(limit: 1).first?.action == "logSet")
    }

    @Test func aFirstEverSessionOpensAtTheSlotTarget() throws {
        // No demo: his plan, no history.
        let routine = try #require(model.todaysRoutine())
        model.startRoutine(routine)
        let session = try #require(model.session)
        #expect(session.currentExercise?.name == "Bench Press")
        #expect(session.reps == 5) // the bottom of 4 × 5–8
        #expect(session.weight == 20) // nothing to go on: the empty bar
        #expect(session.targetReason == "First time. Start light, 5 reps")
        session.logSet()
        let entry = try #require(session.currentEntry)
        #expect(session.setRows(of: entry).count == 1)
        #expect(session.weight == 20 && session.reps == 5) // set 2 carries today's numbers
    }

    @Test func loggingSeatsTheSetAndTurnsTheDialIntoRest() throws {
        let (_, session) = try startedSession()
        session.rpe = 8
        session.logSet()
        let seated = try #require(session.lastSeated)
        #expect(seated.number == 1)
        #expect(seated.records.contains(.e1RM)) // 82.5 × 7 at RPE 8 is a 9-rep effort: beats 82.5 × 7
        guard case .rest = session.phase() else {
            Issue.record("expected rest")
            return
        }
        let fraction = try #require(session.restFraction())
        #expect(fraction > 0.95 && fraction <= 1)
        session.extendRest(by: 15)
        #expect(session.restTotal == 195)
        session.skipRest()
        #expect(session.phase() == .set)
        #expect(session.currentSetNumber == 2)
        let entry = try #require(session.currentEntry)
        #expect(session.setRows(of: entry).first?.rpe == 8)
    }

    @Test func recordHintComesFromCoreAndCelebratesOncePerExercise() throws {
        let (_, session) = try startedSession()
        #expect(session.recordHint == nil) // 82.5 × 7 is level with the best
        session.rpe = 7 // 7 reps with 3 in the tank is a 10-rep effort
        #expect(session.recordHint?.text == "best e1RM")
        session.rpe = nil
        session.weight = 85
        let hint = try #require(session.recordHint)
        #expect(hint.text == "beats 7RM" && hint.previous == "was 82.5 × 7")
        #expect(WorkoutLines.subline(session, phase: .set).0 == "set 1: beats 7RM, was 82.5 × 7")

        session.logSet()
        #expect(session.lastSeated?.records.isEmpty == false) // the one celebration
        #expect(WorkoutLines.tess(session, phase: session.phase(), summary: nil).hasPrefix("New best: 85 × 7"))
        session.skipRest()
        session.weight = 87.5
        session.reps = 7
        session.logSet()
        #expect(session.lastSeated?.records.isEmpty == true) // a second record this session stays quiet
    }

    @Test func aLoggedSetCanBeChangedOnTheDialAndTheChangeUndone() throws {
        let (model, session) = try startedSession()
        session.logSet() // 82.5 × 7
        session.skipRest()
        let entry = try #require(session.currentEntry)
        let first = try #require(session.setRows(of: entry).first)
        let next = (session.weight, session.reps)

        session.beginEditing(setID: first.id)
        #expect(session.isEditing && session.weight == 82.5 && session.reps == 7)
        session.weight = 85
        session.reps = 6
        session.saveEdit()
        #expect(model.engine.history(limit: 1).first?.action == "editSet")
        #expect(session.setRows(of: entry).first?.weight == 85)
        #expect(session.setRows(of: entry).first?.reps == 6)
        #expect(!session.isEditing && session.weight == next.0 && session.reps == next.1) // the next set is back
        #expect(session.editNote == "Set 1 is 85 × 6 now")

        // Undo takes the latest action first: the edit, then the set.
        #expect(session.canUndoLast)
        session.undoLast()
        #expect(session.setRows(of: entry).first?.weight == 82.5)
        session.undoLast()
        #expect(session.setRows(of: entry).isEmpty)
    }

    @Test func aLoggedSetCanBeRemovedInEditAndTheRemovalUndone() throws {
        let (_, session) = try startedSession()
        session.logSet()
        session.skipRest()
        let entry = try #require(session.currentEntry)
        let first = try #require(session.setRows(of: entry).first)

        session.beginEditing(setID: first.id)
        session.removeEditing()
        #expect(session.setRows(of: entry).isEmpty)
        #expect(!session.isEditing)
        #expect(session.editNote == "Set 1 removed")

        #expect(session.canUndoLast)
        session.undoLast()
        #expect(session.setRows(of: entry).count == 1)
    }

    @Test func removingTheSetYouAreRestingAfterEndsTheRest() throws {
        let (model, session) = try startedSession()
        session.logSet()
        #expect(session.restEndsAt != nil)
        let entry = try #require(session.currentEntry)
        let first = try #require(session.setRows(of: entry).first)
        session.beginEditing(setID: first.id)
        session.removeEditing()
        #expect(session.restEndsAt == nil)
        #expect(WorkoutSession(workout: session.workout, model: model).restEndsAt == nil)
    }

    @Test func aSecondRecordHasToBeatTheFirst() throws {
        let (_, session) = try startedSession()
        session.logSet() // 82.5 × 7, level with the best
        session.skipRest()
        #expect(!session.isPersonalRecord) // the same set again is not a new best
        session.reps = 9
        #expect(session.isPersonalRecord)
    }

    @Test func finishingAnExercisePagesToTheNextUnfinishedOne() throws {
        let (_, session) = try startedSession()
        let entry = try #require(session.currentEntry)
        for _ in 0 ..< session.targetSets(of: entry) {
            session.logSet()
            session.skipRest()
        }
        #expect(session.phase() == .exerciseDone)
        #expect(session.nextUnfinishedIndex == 1)
        session.select(entryAt: 1)
        #expect(session.currentExercise?.name == "Overhead Press")
        #expect(session.weight == 47.5)
    }

    @Test func undoRemovesTheLastSet() throws {
        let (_, session) = try startedSession()
        session.logSet()
        session.weight = 85
        session.undoLastSet()
        let entry = try #require(session.currentEntry)
        #expect(session.setRows(of: entry).isEmpty)
        #expect(session.restEndsAt == nil)
        #expect(session.weight == 82.5) // back to the target
    }

    @Test func ledgerRepsToBeatAndRecordKinds() throws {
        let (model, session) = try startedSession()
        let bench = try #require(model.classDef(.benchPress))
        let ledger = try #require(model.ledger)
        // Best is 82.5 × 7 → e1RM 101.75; at 82.5 kg that needs 8 reps.
        #expect(ledger.repsToBeatBestE1RM(weight: 82.5, for: bench, excludingWorkout: session.workout.id) == 8)
        #expect(ledger.recordsBeaten(weight: 85, reps: 7, for: bench).contains(.repMax(7)))
        #expect(ledger.recordsBeaten(weight: 60, reps: 5, for: bench).isEmpty)
    }

    // MARK: Round 9

    @Test func undoWorksUntilTheNextSetIsLogged() throws {
        let (_, session) = try startedSession()
        session.logSet()
        let first = try #require(session.undoable)
        session.skipRest()
        session.logSet()
        #expect(session.undoable?.setID != first.setID)
        #expect(first.record.state == .committed) // the earlier set is no longer the undoable one
        session.weight = 60
        session.undoLastSet()
        let entry = try #require(session.currentEntry)
        #expect(session.setRows(of: entry).count == 1)
        #expect(!session.canUndo)
        #expect(session.weight == 82.5) // the undone set's numbers come back to fix and re-log
        #expect(session.phase() == .set)
    }

    @Test func effortIsHiddenUntilWantedAndFeedsTheHonestE1RM() throws {
        let (_, session) = try startedSession()
        #expect(!session.isEffortShown)
        #expect(session.rpe == nil)
        let plain = try #require(session.previewE1RM)
        session.rpe = 8
        let honest = try #require(session.previewE1RM)
        #expect(honest > plain) // 8 @ RPE 8 is a 10-rep effort
        session.logSet()
        #expect(session.rpe == nil) // each set starts without effort
    }

    @Test func restTakesFifteenMoreOrSkips() throws {
        let (_, session) = try startedSession()
        session.logSet()
        let before = try #require(session.restEndsAt)
        session.extendRest(by: 15)
        #expect(session.restEndsAt == before.addingTimeInterval(15))
        #expect(session.restNote == "+15. Drag again for more")
        session.skipRest()
        #expect(session.phase() == .set)
        #expect(session.restNote == "Rest skipped. Set 2 is up")
    }

    @Test func aHeavyFirstSetOffersADropForTheRest() throws {
        let (_, session) = try startedSession()
        session.rpe = 10 // two above the default target of 8
        session.logSet()
        let check = try #require(session.topSetCheck)
        #expect(check.suggested == 77.5)
        #expect(check.fromSet == 2 && check.toSet == 4)
        session.acceptTopSetCheck()
        #expect(session.weight == 77.5)
        session.skipRest()
        session.logSet()
        #expect(session.topSetCheck == nil) // it leaves when the next set is logged
        session.skipRest()
        #expect(session.weight == 77.5) // the remaining sets stay re-preset
    }

    @Test func aFirstSetAtTargetIsNotChecked() throws {
        let (_, session) = try startedSession()
        session.rpe = 9
        session.logSet()
        #expect(session.topSetCheck == nil)
    }

    @Test func reorderingIsForTodayAndKeepsTheCurrentExercise() throws {
        let (_, session) = try startedSession()
        let bench = try #require(session.currentEntry)
        let last = try #require(session.entries.last)
        session.move(entryID: last.id, to: 0)
        #expect(session.entries.first?.id == last.id)
        #expect(session.currentEntry?.id == bench.id)
        #expect(session.currentIndex == 1)
        // The plan's own order is untouched.
        #expect(session.workout.orderedChildren.last?.id == last.id)
    }

    @Test func swapsRankTheFamilyFirstThenTheMovement() throws {
        let (_, session) = try startedSession()
        let options = session.swapOptions()
        let names = options.map(\.exercise.name)
        #expect(names.contains("Dumbbell Bench Press"))
        #expect(names.contains("Cable Fly")) // the best of the wider movement keeps one row
        #expect(!names.contains("Overhead Press"))
        #expect(options.count == 4)
        let groups = options.map(\.group)
        #expect(groups == [.family, .family, .family, .movement])
        let dumbbell = try #require(options.first { $0.exercise.name == "Dumbbell Bench Press" })
        #expect(dumbbell.isEstimate && dumbbell.isPerHand)
        #expect(dumbbell.load == 32) // 82.5 × 0.4 = 33, on his rack (2 kg steps) the nearest dumbbell
    }

    @Test func swappingBeforeAnySetRelinksTheEntryThroughTheEngine() throws {
        let (model, session) = try startedSession()
        let entry = try #require(session.currentEntry)
        let dumbbell = try #require(session.swapOptions().first { $0.exercise.name == "Dumbbell Bench Press" })
        session.swap(to: dumbbell)
        #expect(session.currentEntry?.id == entry.id)
        #expect(session.currentExercise?.name == "Dumbbell Bench Press")
        #expect(session.swappedFrom == "Bench Press")
        #expect(session.isEstimatedLoad)
        #expect(session.weight == 32)
        #expect(model.engine.history(limit: 1).first?.action == "swapExercise")
    }

    @Test func swappingMidExerciseKeepsTheLoggedSetsWithTheOldOne() throws {
        let (_, session) = try startedSession()
        session.logSet()
        session.skipRest()
        let bench = try #require(session.currentEntry)
        let fly = try #require(session.swapOptions().first { $0.exercise.name == "Cable Fly" })
        session.swap(to: fly)
        #expect(session.currentEntry?.id != bench.id)
        #expect(session.currentExercise?.name == "Cable Fly")
        #expect(session.targetSets(of: bench) == 1)
        let swapped = try #require(session.currentEntry)
        #expect(session.targetSets(of: swapped) == 3)
        #expect(session.entries.firstIndex { $0.id == swapped.id } == 1) // right after bench, today only
    }

    @Test func finishingSummarisesInOneLine() throws {
        let (_, session) = try startedSession()
        session.reps = 8 // 82.5 × 8 beats 82.5 × 7
        session.logSet()
        session.skipRest()
        session.finish()
        #expect(session.finishedAt != nil)
        #expect(!session.canUndo)
        let summary = session.summary
        #expect(summary.sets == 1 && summary.exercises == 1)
        #expect(summary.line == "1 exercise, 1 set. New best: 82.5 × 8")
        #expect(session.workout.title == "Push Day A")
    }

    // MARK: QA W1 / W2

    @Test func aSetTypedToTessIsTheLatestActionForUndo() throws {
        let (_, session) = try startedSession()
        session.logSet()
        #expect(session.canUndo)
        let entry = try #require(session.currentEntry)
        let held = try #require(session.setRows(of: entry).last)
        session.seatCaptured(setIDs: [held.id])
        #expect(!session.canUndo) // the live Undo no longer reaches back to the earlier held set
        #expect(session.lastEdit == nil && session.editNote == nil)
    }

    @Test func undoingTheSetBeingEditedLeavesAKeyOnScreen() throws {
        let (_, session) = try startedSession()
        session.logSet()
        let entry = try #require(session.currentEntry)
        let row = try #require(session.setRows(of: entry).last)
        session.beginEditing(setID: row.id)
        #expect(session.isEditing)
        session.undoLastSet()
        #expect(!session.isEditing)
    }
}

/// QA D4: the rest countdown survives the app being killed and relaunched mid-rest.
@MainActor
struct WorkoutRestRelaunchTests {
    let container = TesseraSchema.makeContainer(inMemory: true)
    /// Held for the whole test: sessions keep an unowned reference to their model.
    let model: AppModel

    init() {
        model = AppModel(context: container.mainContext, launchDefaults: .testSuite())
    }

    private func startedSession() throws -> (AppModel, WorkoutSession) {
        DemoData.prepare(model)
        let workout = try #require(model.tonightWorkout())
        model.startWorkout(workout)
        return try (model, #require(model.session))
    }

    @Test func aRelaunchMidRestKeepsTheCountdown() throws {
        let (model, session) = try startedSession()
        session.logSet()
        session.extendRest(by: 15)
        let endsAt = try #require(session.restEndsAt)
        // The latest op is still the set (the rest is bookkeeping, not an action).
        #expect(model.engine.history(limit: 1).first?.action == "logNextSet")
        // Killed and relaunched: the session is rebuilt from the same workout.
        let relaunched = WorkoutSession(workout: session.workout, model: model)
        #expect(relaunched.restEndsAt == endsAt)
        #expect(relaunched.restTotal == session.restTotal)
        #expect(relaunched.phase() == .rest(endsAt: endsAt))
        // Skipped rest stays skipped across a relaunch.
        session.skipRest()
        #expect(WorkoutSession(workout: session.workout, model: model).restEndsAt == nil)
    }

    @Test func aRestSurvivesASwapAndARelaunch() throws {
        let (model, session) = try startedSession()
        session.logSet()
        let endsAt = try #require(session.restEndsAt)
        let option = try #require(session.swapOptions().first)
        session.swap(to: option)
        #expect(session.restEndsAt == endsAt)
        #expect(WorkoutSession(workout: session.workout, model: model).restEndsAt == endsAt)
    }

    /// Research's op-log check: undoing a set must leave no rest countdown behind, not even after a relaunch.
    @Test func anUndoneSetLeavesNoRestAfterARelaunch() throws {
        let (model, session) = try startedSession()
        session.logSet()
        #expect(session.restEndsAt != nil)
        session.undoLastSet()
        let process = try #require(ProcessTable(engine: model.engine).process(for: session.workout))
        #expect(process.resumePoint?.extras[WorkoutSession.RestKey.endsAt] == nil)
        #expect(WorkoutSession(workout: session.workout, model: model).restEndsAt == nil)
    }

    /// Siri's "Undo Last Set" takes the set back from outside; the open workout drops the rest, Undo and best.
    @Test func aSetTakenBackBySiriTakesItsRestAndUndo() throws {
        let (model, session) = try startedSession()
        session.logSet()
        #expect(session.restEndsAt != nil)
        let taken = try #require(model.engine.takeBackLatestSet(by: .intent))
        #expect(taken.number == 1)
        session.refreshAfterExternalWrite()
        #expect(session.restEndsAt == nil)
        #expect(!session.canUndo)
        #expect(WorkoutSession(workout: session.workout, model: model).restEndsAt == nil)
    }

    /// QA U1: Siri takes the set back while the app is closed (no live session to tidy up). The next open must not
    /// restore a countdown for a set that's gone.
    @Test func aRestForASetTakenBackWhileClosedIsNotRestored() throws {
        let (model, session) = try startedSession()
        session.logSet()
        #expect(session.restEndsAt != nil)
        model.session = nil
        #expect(model.engine.takeBackLatestSet(by: .intent) != nil)
        #expect(WorkoutSession(workout: session.workout, model: model).restEndsAt == nil)
    }

    /// QA's #190 residual: a relaunch, then a rest drag, re-saves the rest still tied to its set.
    @Test func aRestDraggedAfterARelaunchKeepsItsSet() throws {
        let (model, session) = try startedSession()
        session.logSet()
        let relaunched = WorkoutSession(workout: session.workout, model: model)
        relaunched.extendRest(by: 15)
        #expect(model.engine.takeBackLatestSet(by: .intent) != nil)
        #expect(WorkoutSession(workout: session.workout, model: model).restEndsAt == nil)
    }

    @Test func aRestThatEndedWhileTheAppWasGoneIsOver() throws {
        let (model, session) = try startedSession()
        session.logSet()
        let endsAt = try #require(session.restEndsAt)
        let point = ProcessTable(engine: model.engine).process(for: session.workout)?.resumePoint
        #expect(WorkoutSession.savedRest(in: point, at: endsAt.addingTimeInterval(-1))?.endsAt == endsAt)
        // Relaunched after the rest ran out: no rest, and it doesn't restart.
        #expect(WorkoutSession.savedRest(in: point, at: endsAt.addingTimeInterval(1)) == nil)
        var stale = try #require(point)
        stale.extras[WorkoutSession.RestKey.endsAt] = String(Date.now.addingTimeInterval(-30)
            .timeIntervalSinceReferenceDate)
        let process = try #require(ProcessTable(engine: model.engine).process(for: session.workout))
        let text = try #require(String(bytes: JSONEncoder().encode(stale), encoding: .utf8))
        try model.store.set("resumePoint", to: .text(text), on: process.object)
        let relaunched = WorkoutSession(workout: session.workout, model: model)
        #expect(relaunched.restEndsAt == nil)
        #expect(relaunched.phase() == .set)
    }

    // MARK: Said in the workout (sheet 413)

    /// A lift left out by saying so is done with, and Undo brings exactly those sets back.
    @Test func aLiftLeftOutComesBackWithUndo() throws {
        let (model, session) = try startedSession()
        let entry = try #require(session.entries.last)
        let target = session.targetSets(of: entry)
        #expect(target > 0 && !session.isFinished(entry))
        let before = model.engine.history(limit: 200).count
        #expect(session.skipSets(of: entry.id) == target)
        #expect(session.isFinished(entry))
        #expect(session.skipSets(of: entry.id) == 0, "nothing is left to leave out")
        session.takeBackSkip(target, of: entry.id)
        #expect(!session.isFinished(entry))
        #expect(session.skipSets(1, of: entry.id) == 1)
        #expect(model.engine.history(limit: 200).count == before, "leaving out writes no set")
    }

    /// The rest he sees is the rest the lock screen counts.
    @Test func theRestFollowsTheScreen() throws {
        let (_, session) = try startedSession()
        session.logSet()
        let end = AppClock.now.addingTimeInterval(200)
        session.matchRest(endsAt: end, total: 210)
        #expect(session.restEndsAt == end && session.restTotal == 210)
        session.matchRest(endsAt: nil, total: 0)
        #expect(session.restEndsAt == nil)
    }

    /// Undo of the set that also finished the workout takes both back.
    @Test func undoOfTheLastSetOpensTheWorkoutAgain() throws {
        let (_, session) = try startedSession()
        let entry = try #require(session.currentEntry)
        session.logSet()
        #expect(session.setRows(of: entry).count == 1)
        session.finish(withSet: true)
        #expect(session.finishedAt != nil && session.canTakeBackFinish())
        session.takeBackFinish()
        #expect(session.finishedAt == nil)
        #expect(session.setRows(of: entry).isEmpty)
    }

    /// The phone doesn't lock in the middle of a workout; one left open, or finished, lets it.
    @Test func theScreenStaysAwakeWhileHeTrains() throws {
        let (_, session) = try startedSession()
        session.logSet()
        let now = session.lastTouchedAt
        #expect(session.keepsAwake(at: now.addingTimeInterval(44 * 60)))
        #expect(!session.keepsAwake(at: now.addingTimeInterval(45 * 60)))
        session.finish()
        #expect(!session.keepsAwake(at: now))
    }
}
