import Foundation
import TesseraCore

/// The workout mode's state (sheets 321, 324, 325), a plain value with no views and no store: the lifts, the sets
/// done, the phase and the rest's end date. Every time-dependent answer takes `now`, and the rest is an end date,
/// never a ticking counter, so it survives the lock screen. Weights are in the display unit (lb or kg).
struct WorkoutModeState: Equatable {
    // MARK: Types

    /// How the lift is loaded: the bar and plates, or a stack with a pin (cable and machine lifts).
    enum Equipment: Equatable, Sendable {
        case barbell
        case stack
    }

    enum Felt: String, CaseIterable, Equatable, Sendable {
        case easy, right, hard

        var word: String {
            switch self {
            case .easy: "Easy"
            case .right: "Right"
            case .hard: "Hard"
            }
        }

        /// Easy adds a step to the sets left, Hard takes one off, Right leaves them.
        var direction: Double {
            switch self {
            case .easy: 1
            case .right: 0
            case .hard: -1
            }
        }
    }

    struct Done: Equatable, Sendable {
        var weight: Double
        var reps: Int
        var felt: Felt?
        var at: Date
    }

    struct PlannedSet: Equatable, Sendable {
        var weight: Double
        var reps: Int
        var done: Done?
    }

    /// What the ledger remembers of this lift (resolved up front through `ModeHistory`; display unit).
    struct LiftHistory: Equatable, Sendable {
        struct Set: Equatable, Sendable {
            var weight: Double
            var reps: Int
        }

        var lastTime: [Set] = []
        var best: Set?
        var bestDate: Date?
        /// The best estimated max in the ledger, if any.
        var bestEstimate: Double?
    }

    struct Lift: Identifiable, Equatable, Sendable {
        let id: String
        var name: String
        var equipment: Equipment = .barbell
        var restSeconds: Int
        var sets: [PlannedSet]
        var history = LiftHistory()
        var isWarmUp = false
        /// The timed warm-up this lift stands for: minutes, no weight or reps.
        var warmUp: WarmUpPlan?
        /// Planned sets he left out today. They are no longer in `sets`.
        var skippedSets = 0

        /// Left out whole: it has nothing to tick.
        var isSkipped: Bool {
            skippedSets > 0 && sets.isEmpty
        }

        var setsLeft: Int {
            sets.count { $0.done == nil }
        }

        var isComplete: Bool {
            setsLeft == 0
        }

        var nextIndex: Int? {
            sets.firstIndex { $0.done == nil }
        }
    }

    enum Phase: Equatable {
        /// On a set; dragging changes its weight.
        case set
        /// Resting after a logged set of `lift`; `endsAt` is the end date.
        case rest(endsAt: Date, total: TimeInterval, lift: Int)
        /// Every lift is done.
        case done
    }

    /// What the Felt control or Lighter did, for the receipt line.
    struct Receipt: Equatable {
        var text: String
        var setsChanged: Int
    }

    /// "80 for 8?": a set she isn't sure she heard (sheet 413). Nothing is saved until he answers.
    struct Question: Equatable, Sendable {
        struct Option: Equatable, Sendable {
            var weight: Double
            var reps: Int

            /// "80 for 8"
            var words: String {
                "\(PlateLoad.number(weight)) for \(reps)"
            }
        }

        /// One or two, the likelier first.
        var options: [Option]
        /// "848", as it came off the microphone.
        var heard: String
        /// When he stopped talking: the rest after the set counts from here.
        var at: Date

        /// "I heard 848, was it", over the numbers.
        var lead: String {
            "I heard \(heard), \(options.count > 1 ? "which was it" : "was it")"
        }
    }

    /// The set a rest follows that isn't saved, because she wasn't sure of it.
    struct Unsaved: Equatable, Sendable {
        var lift: Int
        var set: Int
    }

    /// The next set as it was before he said another: the board strikes it and writes the new one beside it.
    struct NextWas: Equatable, Sendable {
        var lift: String
        var weight: Double
        var reps: Int
    }

    // MARK: Values

    var title: String
    /// A private workout: the title is "Private workout" and nothing about the lifts leaves the app.
    var isPrivate = false
    var unit: MassUnit
    var inventory: PlateInventory
    var startedAt: Date
    var lifts: [Lift]
    /// The lift on screen and the one the dial picked.
    var focus = 0
    var phase: Phase = .set {
        didSet { trackRestBaseline(from: oldValue) }
    }

    /// The weights of the resting lift's sets as the rest began, so Felt is always measured from them (sheet 345):
    /// Easy then Hard then Right gives +5, then -5, then 0 against the start of the rest, never a running total.
    /// Cleared when the rest ends.
    private(set) var restBaseline: [Double]?
    private(set) var finishedAt: Date?
    /// The last logged set, takeable back for ten seconds.
    private(set) var undoable: (lift: Int, set: Int, at: Date)?
    /// What she asks on the rest board, until he answers or the rest is over.
    private(set) var question: Question?
    private(set) var unsaved: Unsaved?
    private(set) var nextWas: NextWas?
    /// "Heard 80 for 8, not saved yet": the rest ended before he answered, so the numbers wait on the set.
    private(set) var unsavedNote: String?
    /// Typical seconds a set takes (the clock's estimate until real sets say otherwise).
    var setSeconds: Double = 40

    static let undoWindow: TimeInterval = 10
    static let lighterSteps = 2

    init(title: String, unit: MassUnit, startedAt: Date, lifts: [Lift], inventory: PlateInventory? = nil) {
        self.title = title
        self.unit = unit
        self.inventory = inventory ?? .standard(for: unit)
        self.startedAt = startedAt
        self.lifts = lifts
        focus = lifts.firstIndex { !$0.isComplete } ?? 0
        if lifts.allSatisfy(\.isComplete) {
            phase = .done
        }
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.title == rhs.title && lhs.unit == rhs.unit && lhs.lifts == rhs.lifts && lhs.focus == rhs.focus
            && lhs.phase == rhs.phase && lhs.startedAt == rhs.startedAt && lhs.finishedAt == rhs.finishedAt
            && lhs.question == rhs.question && lhs.unsaved == rhs.unsaved && lhs.nextWas == rhs.nextWas
            && lhs.unsavedNote == rhs.unsavedNote
    }

    var step: Double {
        inventory.step
    }

    var current: Lift {
        lifts[focus]
    }

    /// The set the focused lift is on, if it has one left.
    var currentSet: PlannedSet? {
        current.nextIndex.map { current.sets[$0] }
    }

    var setsDone: Int {
        lifts.reduce(0) { $0 + $1.sets.count { $0.done != nil } }
    }

    var liftsLeft: Int {
        lifts.count { !$0.isComplete }
    }

    var isDone: Bool {
        phase == .done
    }

    /// Weight lifted so far, in the display unit.
    var volume: Double {
        lifts.flatMap(\.sets).compactMap(\.done).reduce(0) { $0 + $1.weight * Double($1.reps) }
    }

    // MARK: Moves

    /// The dial picks the lift to do next.
    /// During a rest it only queues the lift (it takes effect when the rest ends, through the auto-turn).
    mutating func select(lift index: Int) {
        guard lifts.indices.contains(index), !isDone else { return }
        if case .rest = phase {
            queuedFocus = index
        } else {
            focus = index
            unsavedNote = nil
        }
    }

    /// The lift picked during a rest, to turn to when the rest ends.
    private(set) var queuedFocus: Int?

    /// Dragging the weight: `steps` of 5 lb (2.5 kg) on the sets left of the focused lift, never under zero.
    /// Returns whether anything changed (the light tick fires on a change).
    @discardableResult
    mutating func drag(steps: Int) -> Bool {
        guard case .set = phase, steps != 0, let from = current.nextIndex else { return false }
        let before = lifts[focus].sets
        unsavedNote = nil
        shift(lift: focus, from: from, by: Double(steps) * step)
        return before != lifts[focus].sets
    }

    /// Sets an exact weight on the set you are on and the sets after it.
    mutating func set(weight: Double) {
        guard case .set = phase, let from = current.nextIndex else { return }
        let delta = max(weight, 0) - lifts[focus].sets[from].weight
        shift(lift: focus, from: from, by: delta)
    }

    private mutating func shift(lift: Int, from: Int, by delta: Double) {
        for index in lifts[lift].sets.indices where index >= from && lifts[lift].sets[index].done == nil {
            lifts[lift].sets[index].weight = max(lifts[lift].sets[index].weight + delta, 0)
        }
    }

    /// Done: logs the set you are on, starts the lift's rest. The last set of the last lift ends the workout.
    /// The rest counts from `restFrom`, when he stopped talking, if he said the set.
    @discardableResult
    mutating func logSet(at now: Date, restFrom: Date? = nil) -> Bool {
        guard case .set = phase, let index = current.nextIndex else { return false }
        save(lift: focus, set: index, at: now)
        if liftsLeft == 0 {
            phase = .done
            finishedAt = now
        } else {
            startRest(from: restFrom ?? now)
        }
        return true
    }

    private mutating func save(lift: Int, set: Int, at now: Date) {
        let planned = lifts[lift].sets[set]
        lifts[lift].sets[set].done = Done(weight: planned.weight, reps: planned.reps, felt: nil, at: now)
        undoable = (lift, set, now)
        question = nil
        unsaved = nil
        unsavedNote = nil
        nextWas = nil
    }

    private mutating func startRest(from: Date) {
        let seconds = Double(current.restSeconds)
        phase = .rest(endsAt: from.addingTimeInterval(seconds), total: seconds, lift: focus)
    }

    func canUndo(at now: Date) -> Bool {
        guard let undoable else { return false }
        return now.timeIntervalSince(undoable.at) <= Self.undoWindow
    }

    /// Takes the last logged set back (10 s), back on that set with no rest.
    @discardableResult
    mutating func undo(at now: Date) -> Bool {
        guard canUndo(at: now), let target = undoable else { return false }
        // How it felt, said with the set, goes with it.
        if lifts[target.lift].sets[target.set].done?.felt != nil {
            undoFelt()
        }
        lifts[target.lift].sets[target.set].done = nil
        queuedFocus = nil
        focus = target.lift
        phase = .set
        finishedAt = nil
        undoable = nil
        question = nil
        unsaved = nil
        nextWas = nil
        return true
    }

    private mutating func trackRestBaseline(from old: Phase) {
        switch (old, phase) {
        case (.rest, .rest):
            break
        case let (_, .rest(_, _, lift)):
            restBaseline = lifts[lift].sets.map(\.weight)
        default:
            restBaseline = nil
        }
    }

    /// The next weight Felt changed during this rest, old to new (the screen strikes the old number and writes the new
    /// one after it); nil when nothing changed.
    var restNextChange: (old: Double, new: Double)? {
        if let nextWas, let target = saidTarget, lifts[target.lift].id == nextWas.lift {
            let new = lifts[target.lift].sets[target.set].weight
            return abs(new - nextWas.weight) < 0.001 ? nil : (nextWas.weight, new)
        }
        guard case let .rest(_, _, lift) = phase, let baseline = restBaseline, let next = lifts[lift].nextIndex,
              baseline.indices.contains(next) else { return nil }
        let new = lifts[lift].sets[next].weight
        return abs(new - baseline[next]) < 0.001 ? nil : (baseline[next], new)
    }

    /// The lift the rest follows.
    var restingLift: Lift? {
        guard case let .rest(_, _, lift) = phase else { return nil }
        return lifts[lift]
    }

    /// Felt, asked during the rest: the word goes beside the set you just logged; Easy puts the sets left a step above
    /// their weight at the start of the rest, Hard a step below, Right back at it. Never cumulative.
    @discardableResult
    mutating func apply(felt: Felt) -> Receipt? {
        // How a set felt is about one that is saved.
        guard case let .rest(_, _, liftIndex) = phase, unsaved == nil,
              let lastDone = lifts[liftIndex].sets.lastIndex(where: { $0.done != nil }) else { return nil }
        lifts[liftIndex].sets[lastDone].done?.felt = felt
        let from = lifts[liftIndex].nextIndex ?? lifts[liftIndex].sets.count
        let left = lifts[liftIndex].sets.count - from
        // Measured from the weights at the start of the rest, so a second answer replaces the first.
        if let baseline = restBaseline {
            for index in lifts[liftIndex].sets.indices where index >= from && baseline.indices.contains(index) {
                lifts[liftIndex].sets[index].weight = max(baseline[index] + felt.direction * step, 0)
            }
        }
        guard felt.direction != 0, left > 0 else {
            return Receipt(text: "\(felt.word), weight stays", setsChanged: 0)
        }
        let amount = PlateLoad.number(step)
        let sign = felt.direction > 0 ? "+" : "-"
        let noun = left == 1 ? "set" : "sets"
        return Receipt(
            text: "\(felt.word), \(sign)\(amount) \(unit.symbol) on the \(left) \(noun) left",
            setsChanged: left
        )
    }

    /// Takes a Felt answer back: the sets left return to their weights at the start of the rest, and the word comes off
    /// the set you logged.
    @discardableResult
    mutating func undoFelt() -> Bool {
        guard case let .rest(_, _, lift) = phase, let baseline = restBaseline else { return false }
        for index in lifts[lift].sets.indices
            where lifts[lift].sets[index].done == nil && baseline.indices.contains(index)
        {
            lifts[lift].sets[index].weight = baseline[index]
        }
        if let last = lifts[lift].sets.lastIndex(where: { $0.done != nil }) {
            lifts[lift].sets[last].done?.felt = nil
        }
        return true
    }

    /// Lighter: two steps (10 lb, 5 kg) off the sets left of the focused lift.
    @discardableResult
    mutating func lighter() -> Receipt? {
        guard !isDone, let from = current.nextIndex else { return nil }
        let amount = step * Double(Self.lighterSteps)
        shift(lift: focus, from: from, by: -amount)
        let left = current.setsLeft
        return Receipt(
            text: "Lighter, -\(PlateLoad.number(amount)) \(unit.symbol) on the \(left) \(left == 1 ? "set" : "sets") left",
            setsChanged: left
        )
    }

    /// Rest: a rest now (the lift's own length) from a set, or `seconds` more during one.
    mutating func rest(at now: Date, extendBy seconds: TimeInterval = 30) {
        switch phase {
        case let .rest(endsAt, total, lift):
            let end = endsAt.addingTimeInterval(seconds)
            guard end > now else { return endRest(at: now) }
            phase = .rest(endsAt: end, total: max(total + seconds, end.timeIntervalSince(now)), lift: lift)
        case .set:
            let length = Double(current.restSeconds)
            phase = .rest(endsAt: now.addingTimeInterval(length), total: length, lift: focus)
        case .done:
            break
        }
    }

    /// The rest that was running when he left the screen.
    mutating func resumeRest(endsAt: Date, total: TimeInterval, liftID: String, at now: Date) {
        guard endsAt > now, !isDone, let index = lifts.firstIndex(where: { $0.id == liftID }),
              lifts[index].sets.contains(where: { $0.done != nil }) else { return }
        focus = index
        phase = .rest(endsAt: endsAt, total: total, lift: index)
    }

    /// Tap to start now.
    mutating func endRest(at _: Date) {
        guard case let .rest(_, _, lift) = phase else { return }
        leaveRest(of: lift)
    }

    private mutating func leaveRest(of lift: Int) {
        phase = .set
        nextWas = nil
        guard let open = question else {
            unsaved = nil
            return turnAfterRest(from: lift)
        }
        // Not answered: what she heard waits on its set, and Done saves it.
        let target = saidTarget(of: lift)
        question = nil
        unsaved = nil
        queuedFocus = nil
        guard let target, let first = open.options.first else { return turnAfterRest(from: lift) }
        focus = target
        fill(weight: first.weight, reps: first.reps)
        unsavedNote = "Heard \(first.words), not saved yet"
    }

    private func saidTarget(of lift: Int) -> Int? {
        if let unsaved {
            return unsaved.lift
        }
        return nextUp(after: lift).flatMap { next in lifts.firstIndex { $0.id == next.lift.id } }
    }

    /// Called as time passes: a rest whose end date has gone is over, and a finished lift turns the dial to the next
    /// lift with sets left.
    mutating func tick(at now: Date) {
        if case let .rest(endsAt, _, lift) = phase, endsAt <= now {
            leaveRest(of: lift)
        }
    }

    private mutating func turnAfterRest(from lift: Int) {
        if let queued = queuedFocus {
            queuedFocus = nil
            if lifts.indices.contains(queued), !lifts[queued].isComplete {
                focus = queued
                return
            }
        }
        guard lifts[lift].isComplete else { focus = lift; return }
        let order = Array(lifts.indices)
        focus = (order.drop { $0 <= lift } + order.prefix { $0 <= lift }).first { !lifts[$0].isComplete } ?? lift
    }

    /// Finish (hold) ends it early with the sets done.
    mutating func finish(at now: Date) {
        phase = .done
        finishedAt = now
        undoable = nil
        queuedFocus = nil
        question = nil
        unsaved = nil
        unsavedNote = nil
    }

    /// Undo of something he said about the sets to come: the lifts, and the rest's length, are as they were in
    /// `before`. A rest that is over stays over, and a lift that was left out while he stood on it is his again.
    mutating func putBack(_ before: Self) {
        let wasLeftOut = lifts[before.focus].isComplete && !before.lifts[before.focus].isComplete
        lifts = before.lifts
        nextWas = before.nextWas
        queuedFocus = before.queuedFocus
        if case .rest = phase, case .rest = before.phase {
            phase = before.phase
            restBaseline = before.restBaseline
        } else if wasLeftOut || lifts[focus].isComplete, !lifts[before.focus].isComplete {
            focus = before.focus
        }
        if case .set = phase, focus == before.focus {
            unsavedNote = before.unsavedNote
        }
    }

    // MARK: Time

    func elapsed(at now: Date) -> TimeInterval {
        max((finishedAt ?? now).timeIntervalSince(startedAt), 0)
    }

    func restRemaining(at now: Date) -> TimeInterval? {
        guard case let .rest(endsAt, _, _) = phase else { return nil }
        return max(endsAt.timeIntervalSince(now), 0)
    }

    /// When the workout will likely end: the rest left, then each set left at `setSeconds` and its lift's rest, with
    /// no rest after the very last set.
    func doneAbout(at now: Date) -> Date? {
        guard !isDone else { return finishedAt }
        var seconds = restRemaining(at: now) ?? 0
        var remaining = lifts.reduce(0) { $0 + $1.setsLeft }
        for lift in lifts where lift.setsLeft > 0 {
            for _ in 0 ..< lift.setsLeft {
                seconds += lift.warmUp.map { Double($0.minutes * 60) } ?? setSeconds
                remaining -= 1
                if remaining > 0 {
                    seconds += Double(lift.restSeconds)
                }
            }
        }
        // The rest already running counted the lift's rest after the set just done; the set loop above adds the rest
        // between sets still to come, so a rest in progress is not double counted when it is the only thing left.
        return now.addingTimeInterval(seconds)
    }
}

extension WorkoutModeState {
    /// The rest's length, for the chalk strokes.
    var restTotal: TimeInterval {
        if case let .rest(_, total, _) = phase {
            total
        } else {
            0
        }
    }

    var isResting: Bool {
        if case .rest = phase {
            true
        } else {
            false
        }
    }
}

extension WorkoutModeState {
    // MARK: What he says (sheet 413)

    /// The set his words are about: the one he is on, the one he just did and isn't saved, or the next one in a rest.
    var saidTarget: (lift: Int, set: Int)? {
        if let unsaved {
            return (unsaved.lift, unsaved.set)
        }
        guard case let .rest(_, _, lift) = phase else {
            return isDone ? nil : current.nextIndex.map { (focus, $0) }
        }
        guard let next = nextUp(after: lift), let index = lifts.firstIndex(where: { $0.id == next.lift.id }) else {
            return nil
        }
        return next.lift.nextIndex.map { (index, $0) }
    }

    /// Writes what he said on a set. A part he left out stays as planned, and the sets after it follow the weight, as
    /// they do when he drags it.
    private mutating func put(weight: Double?, reps: Int?, lift: Int, set: Int) {
        if let weight {
            shift(lift: lift, from: set, by: max(weight, 0) - lifts[lift].sets[set].weight)
        }
        if let reps {
            lifts[lift].sets[set].reps = reps
        }
    }

    /// His numbers on the set he is on, before it is logged.
    mutating func fill(weight: Double?, reps: Int?) {
        guard case .set = phase, let set = current.nextIndex else { return }
        put(weight: weight, reps: reps, lift: focus, set: set)
    }

    /// A set he said is saved. On a set, or in the rest before one, it starts that lift's rest from when he stopped
    /// talking; the set this rest already follows is saved in its place and the time doesn't move.
    @discardableResult
    mutating func logSaid(weight: Double?, reps: Int?, restFrom: Date, at now: Date) -> Bool {
        guard let target = saidTarget else { return false }
        if unsaved != nil, case .rest = phase {
            put(weight: weight, reps: reps, lift: target.lift, set: target.set)
            save(lift: target.lift, set: target.set, at: now)
            restBaseline = lifts[target.lift].sets.map(\.weight)
            if liftsLeft == 0 {
                phase = .done
                finishedAt = now
            }
            return true
        }
        if case .rest = phase {
            question = nil
            phase = .set
            queuedFocus = nil
            focus = target.lift
        }
        fill(weight: weight, reps: reps)
        return logSet(at: now, restFrom: restFrom)
    }

    /// She isn't sure what she heard. He has finished a set either way, so the rest starts at once, from when he
    /// stopped
    /// talking; in a rest the time stays as it is.
    mutating func ask(_ next: Question) {
        guard !isDone, !next.options.isEmpty else { return }
        if case .set = phase, let set = current.nextIndex {
            unsaved = Unsaved(lift: focus, set: set)
            unsavedNote = nil
            undoable = nil
            startRest(from: next.at)
        }
        question = next
    }

    /// Yes, or a tap on one of two.
    @discardableResult
    mutating func answer(_ option: Question.Option, at now: Date) -> Bool {
        guard let question else { return false }
        return logSaid(weight: option.weight, reps: option.reps, restFrom: question.at, at: now)
    }

    /// No: nothing is saved, and the rest goes on.
    mutating func dropQuestion() {
        question = nil
    }

    /// "Next one 85": the next set, in a rest; the one he is on otherwise.
    @discardableResult
    mutating func setNext(weight: Double?, reps: Int?) -> Bool {
        guard unsaved == nil, let target = saidTarget else { return false }
        let old = lifts[target.lift].sets[target.set]
        put(weight: weight, reps: reps, lift: target.lift, set: target.set)
        let new = lifts[target.lift].sets[target.set]
        guard new != old else { return false }
        if case let .rest(_, _, lift) = phase {
            nextWas = NextWas(lift: lifts[target.lift].id, weight: old.weight, reps: old.reps)
            if lift == target.lift {
                // How it felt is measured from what he has now asked for.
                restBaseline = lifts[lift].sets.map(\.weight)
            }
        }
        return true
    }

    /// The sets a skip would leave. None: the workout would be over, and that is asked first.
    func setsLeft(skipping count: Int) -> Int {
        lifts.reduce(0) { $0 + $1.setsLeft } - count
    }

    /// Leaves out the set he is on, or the next one in a rest. Returns its lift.
    @discardableResult
    mutating func skipSet() -> String? {
        guard unsaved == nil, let target = saidTarget, setsLeft(skipping: 1) > 0 else { return nil }
        let id = lifts[target.lift].id
        lifts[target.lift].sets.remove(at: target.set)
        lifts[target.lift].skippedSets += 1
        settle(after: target.lift)
        return id
    }

    /// Leaves out what is left of a lift. Returns how many sets that was.
    @discardableResult
    mutating func skipLift(id: String) -> Int {
        guard let index = lifts.firstIndex(where: { $0.id == id }), unsaved?.lift != index else { return 0 }
        let count = lifts[index].setsLeft
        guard count > 0, setsLeft(skipping: count) > 0 else { return 0 }
        lifts[index].sets.removeAll { $0.done == nil }
        lifts[index].skippedSets += count
        settle(after: index)
        return count
    }

    /// The dial never rests on a lift with nothing left, and a picked one that is gone isn't next any more.
    private mutating func settle(after lift: Int) {
        nextWas = nil
        unsavedNote = nil
        if let queued = queuedFocus, lifts[queued].isComplete {
            queuedFocus = nil
        }
        if case .set = phase, lifts[focus].isComplete {
            turnAfterRest(from: lift)
        }
    }
}
