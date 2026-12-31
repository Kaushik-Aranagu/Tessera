import Foundation

/// Today's workout cut to its first lift, in ten minutes or less: something small to come back to after days away.
/// A name and a first exercise ("Just the bench"), never a count of what was missed.
public struct ShortWorkout: Equatable, Sendable {
    public let routine: UUID
    public let exercise: UUID
    /// "Just the bench".
    public let name: String
    public let sets: Int
    public let minutes: Int

    static let limit = 600.0
    /// One set, with getting under the bar and out again.
    static let setSeconds = 45.0
    /// One light set before the first, with the walk back.
    static let warmUpSeconds = 105.0

    /// How many of the planned sets fit, and the minutes they take. Pure.
    static func fit(planned: Int, rest: Double, warmsUp: Bool) -> (sets: Int, minutes: Int) {
        func seconds(_ sets: Int) -> Double {
            (warmsUp ? warmUpSeconds : 0) + Double(sets) * setSeconds + Double(max(sets - 1, 0)) * max(rest, 0)
        }
        var sets = max(planned, 1)
        while sets > 1, seconds(sets) > limit {
            sets -= 1
        }
        return (sets, min(max(Int((seconds(sets) / 60).rounded(.up)), 1), 10))
    }

    private static let keptCapital: Set = ["romanian", "bulgarian", "nordic", "russian", "turkish", "arnold", "smith"]

    /// "Just the bench", "Just the Romanian deadlift". A name's own capitals ("DB", "T-bar") stay.
    static func name(for exercise: String) -> String {
        if exercise.lowercased() == "bench press" {
            return "Just the bench"
        }
        let words = exercise.split(separator: " ").map { word -> String in
            let lower = word.lowercased()
            let isShouted = word.count > 1 && word == word.uppercased()
            return isShouted || word.hasPrefix("T-") || keptCapital.contains(lower) ? String(word) : lower
        }
        return "Just the " + words.joined(separator: " ")
    }
}

@MainActor
public extension TrainingLedger {
    /// A ten-minute version of the plan's workout for today, or of the next one on a rest day. Nil once he has trained
    /// today, with no plan, and for a private routine or lift.
    func shortWorkout(plan: ObjectRecord?, now: Date = .now, calendar: Calendar = .current) -> ShortWorkout? {
        guard let plan, finishedWorkouts(on: now, calendar: calendar).isEmpty,
              let routine = dueToday(in: plan, now: now, calendar: calendar)
              ?? nextRoutine(in: plan, now: now, calendar: calendar),
              ObjectPrivacy.shownLabel(of: routine, in: store, classes: classes) == nil else { return nil }
        for slot in routine.orderedChildren where !slot.isDeleted {
            guard let exercise = store.linkedClass("exercise", of: slot),
                  !ObjectPrivacy.isPrivateWord(exercise.name, in: store) else { continue }
            let rest = store.number("restSeconds", of: slot)
                ?? store.classValue("restSeconds", of: exercise)?.numericValue ?? 120
            let fit = ShortWorkout.fit(planned: Int(store.number("sets", of: slot) ?? 3), rest: rest,
                                       warmsUp: (nextTarget(for: exercise, slot: slot).weight ?? 0) > 0)
            return ShortWorkout(routine: routine.id, exercise: exercise.id,
                                name: ShortWorkout.name(for: exercise.name), sets: fit.sets, minutes: fit.minutes)
        }
        return nil
    }
}

/// Starts one lift of a routine. It counts as that routine's workout, so the plan moves on, and nothing is left owing.
public struct StartShortWorkout: EngineAction {
    public static let descriptor = ActionDescriptor(
        name: "startShortWorkout", summary: "Start one lift of a routine",
        parameters: [
            .init("routine", .object, "The routine"),
            .init("exercise", .object, "The one lift to do"),
            .init("sets", .number, "How many sets"),
            .init("time", .date, "Defaults to now", required: false),
        ], isOfferedToModel: false
    )

    public var routine: UUID
    public var exercise: UUID
    public var sets: Int
    public var time: Date?

    public init(_ short: ShortWorkout, time: Date? = nil) {
        routine = short.routine
        exercise = short.exercise
        sets = short.sets
        self.time = time
    }

    public func apply(_ transaction: inout Transaction) throws -> ObjectRecord {
        let routine = try transaction.object(routine, is: .routine)
        let slot = routine.orderedChildren.first {
            !$0.isDeleted && transaction.store.linkedClass("exercise", of: $0)?.id == exercise
        }
        guard let slot else {
            throw ActionError.invalidArguments(action: Self.descriptor.name, reason: "the routine has no such lift")
        }
        let workout = try transaction.create(transaction.classDef(.workout), title: routine.title)
        try transaction.setLinks("routine", on: workout, to: [routine])
        try StartRoutine.addEntry(for: slot, sets: Double(max(sets, 1)), to: workout, &transaction)
        try StartWorkout(workout: workout.id, time: time).apply(&transaction)
        return workout
    }

    public func summary(in store: ObjectStore) -> String {
        "Started \(store.classDef(id: exercise).map { ShortWorkout.name(for: $0.name).lowercasedFirst } ?? "one lift")"
    }
}

private extension String {
    var lowercasedFirst: String {
        prefix(1).lowercased() + dropFirst()
    }
}
