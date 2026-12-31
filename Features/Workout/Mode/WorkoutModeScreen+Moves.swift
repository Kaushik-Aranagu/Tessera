import SwiftUI

/// What the screen does, whether he touched, swiped or said it.
extension WorkoutModeScreen {
    // MARK: Moves

    func verb(_ now: Date) {
        if talk.isListening {
            return talk.stop()
        }
        guard landing == nil else { return }
        if state.isDone {
            actions.close(); return
        }
        if state.isResting {
            startNow(now)
        } else {
            land(weight: nil, reps: nil, felt: nil, from: now)
        }
    }

    func startNow(_ now: Date) {
        guard state.isResting else { return }
        wipeBoard(now, direction: .leftToRight)
        talk.quiet()
        withTesseraAnimation(reduceMotion: reduceMotion) { state.endRest(at: now) }
        loadBar()
        actions.changed(state)
    }

    /// A set is logged, said or by Done. The engine has it at once; on a set, its board stays for half a second with
    /// "Logged", the tick drawn and the bar taking the weight, and then turns to the rest. The rest counts from `from`.
    func land(weight: Double?, reps: Int?, felt: WorkoutModeState.Felt?, from: Date) {
        let now = AppClock.now
        guard landing == nil, let target = state.saidTarget else { return }
        let wasOnSet = !state.isResting
        if wasOnSet {
            state.fill(weight: weight, reps: reps)
        }
        let board = state
        guard state.logSaid(weight: wasOnSet ? nil : weight, reps: wasOnSet ? nil : reps, restFrom: from, at: now),
              let done = state.lifts[target.lift].sets[target.set].done
        else { return }
        let lift = state.lifts[target.lift]
        actions.logged(lift.id, done.weight, done.reps)
        if let felt {
            // Kept with the workout's last set too, which has no rest and no sets left to change.
            state.apply(felt: felt)
            actions.felt(lift.id, felt)
        }
        undoPoint = UndoPoint(
            line: lift.isWarmUp ? "Warm up" : "\(PlateLoad.number(done.weight)) \u{00D7} \(done.reps)",
            kind: .set,
            until: now.addingTimeInterval(WorkoutModeState.undoWindow)
        )
        cue.play(state.isDone ? .done : .setLogged)
        actions.changed(state)
        if state.isDone {
            actions.finished(true)
        }
        guard wasOnSet else { return }
        landing = board
        landingTick = reduceMotion ? 1 : 0
        bar.act()
        withTesseraAnimation(.linear(duration: TickDraw.duration), reduceMotion: reduceMotion) { landingTick = 1 }
        landed?.cancel()
        landed = Task {
            try? await Task.sleep(for: .seconds(reduceMotion ? Self.landingStaysStill : Self.landingStays))
            guard !Task.isCancelled else { return }
            withTesseraAnimation(reduceMotion: reduceMotion) { landing = nil }
        }
    }

    func takeBack(_ now: Date) {
        guard let point = undoPoint, let kind = point.kind, now < point.until else { return }
        var line = "Taken back"
        landed?.cancel()
        talk.quiet()
        withTesseraAnimation(reduceMotion: reduceMotion) {
            landing = nil
            switch kind {
            case .set:
                if state.undo(at: now) {
                    actions.undone()
                }
            case .felt:
                if let lift = state.restingLift {
                    actions.felt(lift.id, nil)
                }
                state.undoFelt()
                line = "Felt taken back"
            case let .change(before, skipped):
                state.putBack(before)
                for skip in skipped {
                    actions.skipped(skip.lift, -skip.sets)
                }
            }
        }
        undoPoint = UndoPoint(line: line, kind: nil, until: now.addingTimeInterval(3))
        cue.play(.undo)
        loadBar()
        actions.changed(state)
    }

    /// Changing lift wipes the board with the eraser (a swipe left sweeps right to left, a tap on a later lift the
    /// same,
    /// an earlier one the other way). During a rest it only queues the lift: no wipe, it turns when the rest ends.
    func changeLift(to index: Int, direction: EraserBand.Direction) {
        guard state.lifts.indices.contains(index), !state.isDone, !state.lifts[index].isSkipped else { return }
        talk.drop()
        talk.quiet()
        if state.isResting {
            state.select(lift: index)
        } else {
            guard index != state.focus else { return }
            wipeBoard(AppClock.now, direction: direction)
            state.select(lift: index)
        }
        cue.play(.selection)
        actions.changed(state)
    }

    func applyFelt(_ felt: WorkoutModeState.Felt) {
        guard let lift = state.restingLift, let result = state.apply(felt: felt) else { return }
        actions.felt(lift.id, felt)
        cue.play(.selection)
        let step = "\(PlateLoad.number(state.step)) \(state.unit.symbol)"
        let line = result.setsChanged == 0 ? "\(felt.word), stays"
            : "\(felt.word), \(felt.direction > 0 ? "+" : "\u{2212}")\(step)"
        undoPoint = UndoPoint(line: line, kind: .felt,
                              until: AppClock.now.addingTimeInterval(WorkoutModeState.undoWindow))
        actions.changed(state)
    }

    func finish(_ now: Date) {
        talk.drop()
        talk.prompt = nil
        undoPoint = nil
        withTesseraAnimation(reduceMotion: reduceMotion) { state.finish(at: now) }
        cue.play(.done)
        actions.changed(state)
        actions.finished(false)
    }
}
