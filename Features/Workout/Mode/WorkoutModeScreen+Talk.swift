import SwiftUI
import TesseraTess

/// What he says, and what it does (sheet 413). Every one of them is done on the phone; nothing here waits for Claude.
extension WorkoutModeScreen {
    /// A touch on the number, or on Tess. A second one ends it, and what he said so far counts.
    func touchedToTalk() {
        guard !state.isDone, landing == nil else { return }
        if talk.isListening {
            return talk.stop()
        }
        if talk.refusal == .micOff || talk.refusal == .speechOff {
            return openSettings()
        }
        cue.play(.listening)
        listen()
    }

    func listen(isAnswer: Bool = false) {
        guard moment != nil else { return }
        talk.listen(names: actions.names(), isAnswer: isAnswer) { words in
            // An answer to her is never written over the numbers she asks about.
            guard let moment, moment.question == nil, !moment.isAskedYesOrNo else { return WorkoutEar.SoFar() }
            return ear.soFar(words, moment)
        } heard: { words, at in
            heard(words, at: at)
        }
    }

    /// What the board shows as he speaks.
    var moment: WorkoutEar.Moment? {
        guard let target = state.saidTarget else { return nil }
        let lift = state.lifts[target.lift]
        guard lift.isWarmUp else {
            let set = lift.sets[target.set]
            return WorkoutEar.Moment(liftID: lift.id, weight: set.weight, reps: set.reps, question: state.question,
                                     isAskedYesOrNo: talk.prompt == .finish)
        }
        // The warm-up has no set to say; the rest of what he can say needs a lift of the workout to go by.
        guard let first = state.lifts.first(where: { !$0.isWarmUp }) else { return nil }
        return WorkoutEar.Moment(liftID: first.id, isAskedYesOrNo: talk.prompt == .finish)
    }

    func heard(_ words: String, at end: Date) {
        guard let moment else { return }
        if case let .skipWhich(picks) = talk.prompt {
            return heardWhich(words, of: picks)
        }
        let result = ear.read(words, moment)
        let isAsked = state.question != nil || talk.prompt != nil
        switch result {
        case let .set(weight, reps, felt):
            guard let target = state.saidTarget, !state.lifts[target.lift].isWarmUp else { return missed() }
            talk.countSaidSet()
            land(weight: weight, reps: reps, felt: felt, from: end)
        case let .ask(options, said):
            guard let target = state.saidTarget, !state.lifts[target.lift].isWarmUp else { return missed() }
            ask(WorkoutModeState.Question(options: options, heard: said, at: end))
        case .yes:
            guard isAsked else { return missed() }
            // "Yes" to two of them says nothing yet.
            if state.question?.options.count != 2 {
                pick(0)
            }
        case .no:
            guard isAsked else { return missed() }
            declined()
        case .finish: askToFinish()
        case .undo: undoSaid()
        // What she asked waits; anything else he says in a loud gym doesn't answer it.
        default:
            if !isAsked {
                asked(for: result)
            }
        }
    }

    /// The asks that aren't a set or an answer.
    private func asked(for result: WorkoutHeard) {
        switch result {
        case let .next(weight, reps): setNext(weight: weight, reps: reps)
        case let .rest(seconds): changeRest(by: seconds)
        case let .felt(felt):
            guard state.isResting, state.unsaved == nil else { return missed() }
            applyFelt(felt)
        case .skipSet: skipSet()
        case let .skipLift(ids): skipLifts(ids)
        case .start:
            guard state.isResting else { return missed() }
            startNow(AppClock.now)
        case .lastTime: sayLastTime()
        default: missed()
        }
    }

    /// Nothing is saved from noise, and the planned set is back.
    private func missed() {
        guard !isAsked else { return }
        talk.say(WorkoutTalk.missed, for: WorkoutTalk.missStays)
        AccessibilityNotification.Announcement(WorkoutTalk.missed).post()
    }

    // MARK: "80 for 8?"

    /// He has finished a set either way, so the rest starts at once and she asks on it. She listens a little longer, so
    /// a yes from the floor works.
    private func ask(_ question: WorkoutModeState.Question) {
        withTesseraAnimation(reduceMotion: reduceMotion) { state.ask(question) }
        undoPoint = nil
        cue.play(.selection)
        actions.changed(state)
        let options = question.options.map(\.words).joined(separator: ", or ")
        AccessibilityNotification.Announcement("\(question.lead) \(options)?").post()
        listen(isAnswer: true)
    }

    /// Yes, or a touch on one of them.
    func pick(_ index: Int) {
        let prompt = talk.prompt
        talk.drop()
        talk.prompt = nil
        switch prompt {
        case .finish: finish(AppClock.now)
        case let .skipWhich(picks):
            guard picks.indices.contains(index) else { return }
            skipLifts([picks[index].id])
        case nil:
            guard let question = state.question, question.options.indices.contains(index) else { return }
            let option = question.options[index]
            talk.countSaidSet()
            land(weight: option.weight, reps: option.reps, felt: nil, from: question.at)
        }
    }

    /// No to her numbers listens again at once; no to the others just goes on.
    func declined() {
        talk.drop()
        if talk.prompt != nil {
            withTesseraAnimation(reduceMotion: reduceMotion) { talk.prompt = nil }
            return
        }
        withTesseraAnimation(reduceMotion: reduceMotion) { state.dropQuestion() }
        cue.play(.listening)
        actions.changed(state)
        listen(isAnswer: true)
        talk.isAgain = true
    }

    // MARK: The rest and the sets to come

    private func setNext(weight: Double?, reps: Int?) {
        guard let target = state.saidTarget, !state.lifts[target.lift].isWarmUp else { return missed() }
        let before = state
        guard state.setNext(weight: weight, reps: reps) else {
            // Already what he asked for: say so, and change nothing.
            guard state.unsaved == nil else { return missed() }
            return talk.say("Already that", for: WorkoutTalk.missStays)
        }
        let set = state.lifts[target.lift].sets[target.set]
        changed(from: before, line: "Next \(PlateLoad.number(set.weight)) \u{00D7} \(set.reps)")
    }

    private func changeRest(by seconds: Double) {
        guard state.isResting else { return missed() }
        let before = state
        state.rest(at: AppClock.now, extendBy: seconds)
        changed(from: before, line: "\(seconds < 0 ? "\u{2212}" : "+")\(Int(abs(seconds))) s")
    }

    private func skipSet() {
        let before = state
        guard let lift = state.skipSet() else {
            // The last set of all: leaving it out is finishing.
            guard state.unsaved == nil else { return missed() }
            return askToFinish()
        }
        actions.skipped(lift, 1)
        changed(from: before, line: "Set skipped", skipped: [(lift, 1)])
    }

    func skipLifts(_ ids: [String]) {
        let fits = state.lifts.filter { ids.contains($0.id) && !$0.isComplete }
        guard let lift = fits.first else { return missed() }
        guard fits.count == 1 else {
            talk.prompt = .skipWhich(fits.prefix(2).map { WorkoutTalk.Pick(id: $0.id, name: $0.name) })
            return listen(isAnswer: true)
        }
        if state.setsLeft(skipping: lift.setsLeft) <= 0 {
            return askToFinish()
        }
        let before = state
        let count = state.skipLift(id: lift.id)
        guard count > 0 else { return missed() }
        actions.skipped(lift.id, count)
        // A lift's whole name has no room over Undo: her line across the board says it for as long as Undo is there.
        let line = "\(lift.name) skipped"
        changed(from: before, line: "Skipped", spoken: line, skipped: [(lift.id, count)])
        talk.say(line, for: WorkoutModeState.undoWindow)
    }

    private func heardWhich(_ words: String, of picks: [WorkoutTalk.Pick]) {
        let said = words.lowercased()
        if let index = picks
            .firstIndex(where: { $0.name.lowercased().contains(said) || said.contains($0.name.lowercased()) }),
           picks.count(where: { $0.name.lowercased().contains(said) }) < 2
        {
            pick(index)
        } else if ear.read(words, WorkoutEar.Moment(liftID: "", isAskedYesOrNo: true)) == .no {
            declined()
        }
    }

    /// One thing he said about what is to come, with its one Undo.
    private func changed(from before: WorkoutModeState, line: String, spoken: String? = nil,
                         skipped: [(lift: String, sets: Int)] = [])
    {
        undoPoint = UndoPoint(line: line, kind: .change(before: before, skipped: skipped),
                              until: AppClock.now.addingTimeInterval(WorkoutModeState.undoWindow))
        cue.play(.selection)
        actions.changed(state)
        AccessibilityNotification.Announcement(spoken ?? line).post()
    }

    private func undoSaid() {
        let now = AppClock.now
        guard let undoPoint, undoPoint.kind != nil, now < undoPoint.until else {
            return talk.say("Nothing to undo", for: WorkoutTalk.missStays)
        }
        takeBack(now)
    }

    /// "80 × 8, 80 × 8, 80 × 7": last time's sets of the lift he is on, for 9 s.
    private func sayLastTime() {
        guard let target = state.saidTarget else { return missed() }
        let line = WorkoutModeState.lastTimeWords(state.lifts[target.lift].history.lastTime)
        talk.say(line, for: WorkoutTalk.answerStays)
        AccessibilityNotification.Announcement(line).post()
    }

    private func askToFinish() {
        guard talk.prompt != .finish else { return }
        withTesseraAnimation(reduceMotion: reduceMotion) { talk.prompt = .finish }
        cue.play(.selection)
        AccessibilityNotification.Announcement("Finish now?").post()
        listen(isAnswer: true)
    }
}
