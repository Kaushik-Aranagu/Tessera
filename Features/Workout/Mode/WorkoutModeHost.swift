import SwiftUI
import TesseraCore
import TesseraTess

/// The cover's content for a live workout: the whole-blackboard mode when it is on, the older live screen otherwise.
/// On with the `workoutMode.chalk` default (the phone) or the `-workoutChalk` launch flag (the simulator); Core has no
/// feature flag for it yet, so the switch is this one line.
struct WorkoutCover: View {
    @Environment(AppModel.self) private var model
    /// The keystone's slot on the Deck, so the screen grows from it (sheet 330); empty falls back to a plain open.
    var from: CGRect = ModeOpenFrames.keystone
    /// The workout this opened with: a finished one leaves the model as the cover closes, and stays drawn until then.
    @State private var opened: WorkoutSession?

    static var isChalkOn: Bool {
        // On by default; the old screen only when it is explicitly turned off (the `workoutMode.chalk` default set to
        // false, or `-workoutChalkOff` on the simulator, for tests of the old screen).
        if LaunchFlags.has("-workoutChalkOff") {
            return false
        }
        if LaunchFlags.has("-workoutChalk") {
            return true
        }
        return UserDefaults.standard.object(forKey: "workoutMode.chalk") as? Bool ?? true
    }

    var body: some View {
        Group {
            if Self.isChalkOn, let session = model.session ?? opened {
                WorkoutModeHost(session: session, comesFromDeck: !from.isEmpty)
                    .modeGrow(from: from)
                    .onAppear { opened = session }
            } else {
                WorkoutModeView()
            }
        }
        .modifier(WorkoutAwake(session: model.session))
        .task {
            // iOS's box about notifications comes as the workout opens, not over the first rest; a moment later, so it
            // doesn't cut the opening short.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let session = model.session, session.finishedAt == nil,
                  RestActivityController.shouldDrive(session), Choice.restTimerIsOn() else { return }
            RestAlerts.shared.askAhead()
        }
    }
}

extension AppModel {
    /// The workout is already finished (FinishWorkout ran on the hold or the last set); leaving drops it into today on
    /// Home.
    func leaveFinished(_ session: WorkoutSession) {
        if FinishWords.isOn, let finished = session.finishedAt {
            let label = ObjectPrivacy.shownLabel(of: session.workout, in: store, classes: classes)
            FinishMoment.shared.record(
                name: session.workout.title,
                privateLabel: label ?? (session.isPrivate ? session.shownTitle : nil),
                setCount: session.summary.sets,
                duration: finished.timeIntervalSince(session.startedAt),
                routineID: store.linkedObjects("routine", of: session.workout).first?.id
            )
        }
        isWorkoutPresented = false
        self.session = nil
        touch()
    }
}

/// Maps the screen's moves onto the live `WorkoutSession` (every write still goes through Core's ActionEngine).
struct WorkoutModeHost: View {
    let session: WorkoutSession
    var comesFromDeck = false
    @Environment(AppModel.self) private var model
    @State private var state: WorkoutModeState?
    @State private var ear = WorkoutEar.deaf
    @State private var barLifts: [String: DeckBarLift] = [:]

    var body: some View {
        // Built once, on first appearance: the screen owns its state from there.
        Group {
            if let state {
                WorkoutModeScreen(state: state, actions: actions, ear: ear, barLifts: barLifts,
                                  comesFromDeck: comesFromDeck)
            } else {
                Color.black.ignoresSafeArea()
            }
        }
        .onAppear {
            if state == nil {
                let made = WorkoutModeState.make(from: session, warmUp: CoreWarmUp())
                if let tess = model.runtime.tess as? TessCaptureEngine {
                    ear = .phone(tess, unit: made.unit)
                }
                barLifts = Self.barLifts(of: session, state: made)
                state = made
                publish(made)
            }
        }
        .onDisappear {
            ModeLiveBridge.current = nil
            RestActivityController.shared.update(for: session)
        }
    }

    private var actions: WorkoutModeActions {
        WorkoutModeActions(
            close: {
                // The title leaves a running workout running; once it is finished, closing ends it for good, so the
                // Deck
                // has nothing left to pick up.
                if session.finishedAt == nil {
                    model.isWorkoutPresented = false
                } else {
                    model.leaveFinished(session)
                }
            },
            logged: { liftID, weight, reps in log(liftID: liftID, weight: weight, reps: reps) },
            finished: { withSet in session.finish(withSet: withSet) },
            undone: {
                // The last set also finished the workout: both go back.
                if session.finishedAt == nil {
                    session.undoLastSet()
                } else {
                    session.takeBackFinish()
                }
                RestActivityController.shared.update(for: session)
            },
            felt: { liftID, felt in
                guard let entry = session.entries.first(where: { $0.id.uuidString == liftID }) else { return }
                session.sayFelt(felt.flatMap { SetFelt(rawValue: $0.rawValue) }, of: entry)
            },
            skipped: { liftID, sets in
                guard let entry = UUID(uuidString: liftID) else { return }
                if sets > 0 {
                    session.skipSets(sets, of: entry)
                } else {
                    session.takeBackSkip(-sets, of: entry)
                }
            },
            changed: { state in publish(state) },
            names: { model.spokenNames() }
        )
    }

    /// The bar's facts for each lift. The Deck leaves out what is private; here, on his own screen, that lift still has
    /// its bar, without its name.
    private static func barLifts(of session: WorkoutSession, state: WorkoutModeState) -> [String: DeckBarLift] {
        let known = Dictionary(session.ledger.tonightLifts(of: session.workout, unit: state.unit).map {
            ($0.id.uuidString, DeckBarLift($0, unit: state.unit, canChange: false))
        }) { first, _ in first }
        return Dictionary(state.lifts.compactMap { lift in
            guard !lift.isWarmUp, let id = UUID(uuidString: lift.id) else { return nil }
            let set = lift.sets.first
            return (lift.id, known[lift.id] ?? DeckBarLift(
                id: id, exercise: id, name: "", kind: lift.equipment == .barbell ? .bar : .stack,
                planned: set?.weight, sets: max(lift.sets.count, 1), reps: set?.reps ?? 0, unit: state.unit,
                canChange: false
            ))
        }) { first, _ in first }
    }

    /// Tells the lock screen what the mode says now (one activity, fed through the rest controller).
    private func publish(_ state: WorkoutModeState) {
        ModeLiveBridge.current = ModeLiveContent.workout(state, at: AppClock.now)
        if case let .rest(endsAt, total, _) = state.phase {
            session.matchRest(endsAt: endsAt, total: total)
        } else {
            session.matchRest(endsAt: nil, total: 0)
        }
        RestActivityController.shared.update(for: session)
    }

    private func log(liftID: String, weight: Double, reps: Int) {
        guard let index = session.entries.firstIndex(where: { $0.id.uuidString == liftID }) else { return }
        session.select(entryAt: index)
        session.weight = Format.unit.toKilograms(weight)
        session.reps = Double(reps)
        session.logSet()
        RestActivityController.shared.update(for: session)
    }
}
