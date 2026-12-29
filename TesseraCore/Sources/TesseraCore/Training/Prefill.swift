import Foundation

/// What the next set opens at, so most sets need nothing but a hold.
public struct SetPrefill: Hashable, Sendable {
    public enum Source: String, Sendable {
        /// Last time's set at this position.
        case lastTime
        /// The previous set in this session (weight carries forward).
        case thisSession
        /// The entry's planned target (from the routine slot).
        case target
        /// Nothing to go on: the rep range's bottom and an empty weight.
        case none
    }

    public var weight: Double?
    public var reps: Int
    public var source: Source
    /// No history for this exercise: the weight, if any, is a light starting weight, not something earned.
    public var isFirstTime = false
}

@MainActor
public extension TrainingLedger {
    /// Set 1 when there is a weight he picked or a last time to go on, else nil. A pick wins whether it is more or less
    /// than last time; a plan's target only when it was raised past last time's heaviest; else last time's set 1.
    internal func openingSet(target: Double?, reps: Int?, picks: [Double], last: [LoggedSet]) -> SetPrefill? {
        let first = last.first
        if let target, picks.contains(where: { abs($0 - target) < 0.001 })
            || last.map(\.weight).max().map({ target > $0 + 0.001 }) == true
        {
            return SetPrefill(weight: target, reps: reps ?? Int(first?.reps.rounded() ?? 8), source: .target)
        }
        return first.map { SetPrefill(weight: $0.weight, reps: Int($0.reps.rounded()), source: .lastTime) }
    }

    /// What set 1 of an entry opens at, whatever has been logged since: `prefill` before its first set.
    internal func openingWeight(of entry: ObjectRecord) -> Double? {
        prefill(for: entry, logged: []).weight
    }

    /// The next set for an entry: set 1 opens at the plan's raised target when progression moved the weight up, else
    /// at last time's set 1; later sets keep this session's weight with last time's reps for that position; with no
    /// history, the entry's targets.
    func prefill(for entry: ObjectRecord) -> SetPrefill {
        prefill(for: entry, logged: entry.orderedChildren.compactMap(loggedSet))
    }

    private func prefill(for entry: ObjectRecord, logged: [LoggedSet]) -> SetPrefill {
        let index = logged.count
        let exercise = store.linkedClass("exercise", of: entry)
        let workoutID = classes[.workout].flatMap { store.ancestor(of: entry, ofClass: $0) }?.id
        let lastTime = exercise.flatMap { sessions(of: $0, excludingWorkout: workoutID).first }?.sets ?? []
        let previousTime = index < lastTime.count ? lastTime[index] : lastTime.last
        let targetReps = store.number("targetReps", of: entry).map(Int.init)
        let targetWeight = store.number("targetWeight", of: entry)

        if let previous = logged.last {
            let reps = previousTime.map { Int($0.reps.rounded()) } ?? Int(previous.reps.rounded())
            return SetPrefill(weight: previous.weight, reps: reps, source: .thisSession)
        }
        // A weight he picked for the routine's slot, or on the workout itself; an exercise swapped in since has its
        // own.
        let picks = [
            store.linkedObjects("slot", of: entry).first.flatMap { nextWeight(of: $0, excludingWorkout: workoutID) },
            store.number("pickedWeight", of: entry),
        ]
        if let opening = openingSet(
            target: targetWeight,
            reps: targetReps,
            picks: picks.compactMap(\.self),
            last: lastTime
        ) {
            return opening
        }
        if targetWeight != nil || targetReps != nil {
            return SetPrefill(
                // Reps planned and no weight: the light start, as with no plan at all.
                weight: targetWeight ?? exercise.flatMap { store.startingWeight(for: $0) },
                reps: targetReps ?? 8,
                source: .target,
                // First time only when the weight is our light starting weight; a weight the plan or a person set
                // reads "From the plan".
                isFirstTime: lastTime.isEmpty
                    && (targetWeight == nil || targetWeight == exercise.flatMap { store.startingWeight(for: $0) })
            )
        }
        let slot = store.linkedObjects("slot", of: entry).first ?? exercise.flatMap { store.planSlot(for: $0) }
        let low = slot.flatMap { store.number("repMin", of: $0) }.map(Int.init)
            ?? exercise.flatMap { store.classValue("repMin", of: $0)?.numericValue }.map(Int.init) ?? 8
        return SetPrefill(weight: exercise.flatMap { store.startingWeight(for: $0) }, reps: low, source: .none,
                          isFirstTime: true)
    }
}

/// Logs the next set exactly as prefilled: the hold in live mode, and the Lock Screen's Done.
public struct LogNextSet: EngineAction {
    public static let descriptor = ActionDescriptor(
        name: "logNextSet",
        summary: "Log the next set as prefilled",
        parameters: [
            .init("entry", .object, "The exercise entry"),
            .init("source", .string, "hold, lockScreen, tess or intent", required: false),
        ]
    )

    public var entry: UUID
    public var source: SetSource?

    public init(entry: UUID, source: SetSource? = .hold) {
        self.entry = entry
        self.source = source
    }

    public func apply(_ transaction: inout Transaction) throws -> ObjectRecord {
        let entry = try transaction.object(entry, is: .exerciseEntry)
        let prefill = TrainingLedger(store: transaction.store, classes: transaction.classes).prefill(for: entry)
        guard let weight = prefill.weight else {
            throw ActionError.invalidArguments(action: Self.descriptor.name, reason: "no weight to log yet")
        }
        return try LogSet(entry: entry.id, weight: weight, reps: Double(prefill.reps), source: source)
            .apply(&transaction)
    }

    public func summary(in store: ObjectStore) -> String {
        guard let set = store.object(id: entry)?.orderedChildren.last,
              let weight = store.number("weight", of: set), let reps = store.number("reps", of: set)
        else { return "Logged a set" }
        return "Logged \(WorkoutProgress.format(weight)) × \(WorkoutProgress.format(reps))"
    }
}
