import Foundation

// A best he typed in by hand (Deck 405): a set with a day and no workout, marked `typed`. It sits in an exercise entry
// of its own, outside any workout, so everything that reads workouts (sessions, the week, totals, trends, last time)
// never sees it. Only the records do.

/// Adds a best for a lift from before Tessera, or from a day he didn't log.
public struct AddBest: EngineAction {
    public static let descriptor = ActionDescriptor(
        name: "addBest",
        summary: "Add a best by hand, outside any workout",
        parameters: [
            .init("exercise", .classRef, "The exercise class"),
            .init("weight", .number, "Weight, in `unit`"),
            .init("reps", .integer, "Repetitions"),
            .init("day", .date, "The day it was lifted, never ahead of now"),
            .init("unit", .string, "kg or lb; the weight's unit, defaults to kg", required: false),
        ],
        isOfferedToModel: false
    )

    public var exercise: UUID
    public var weight: Double
    public var reps: Double
    public var day: Date
    /// The unit `weight` is in; stored as kilograms either way.
    public var unit: MassUnit?

    public init(exercise: UUID, weight: Double, reps: Double, day: Date, unit: MassUnit? = nil) {
        self.exercise = exercise
        self.weight = weight
        self.reps = reps
        self.day = day
        self.unit = unit
    }

    /// The set.
    public func apply(_ transaction: inout Transaction) throws -> ObjectRecord {
        let kilograms = (unit ?? .kilograms).toKilograms(weight)
        try validateSet(weight: kilograms, reps: reps, rpe: nil, action: Self.descriptor.name)
        guard day <= transaction.now else {
            throw ActionError.invalidArguments(action: Self.descriptor.name, reason: "the day is ahead of now")
        }
        let exerciseClass = try transaction.exerciseClass(exercise)
        let entry = try transaction.create(transaction.classDef(.exerciseEntry))
        try transaction.setClassLink("exercise", on: entry, to: exerciseClass)
        let set = try transaction.create(transaction.classDef(.set), parent: entry)
        try transaction.set("weight", to: .mass(kilograms), on: set)
        if let unit, unit != .kilograms {
            try transaction.set("enteredUnit", to: .choice(unit.rawValue), on: set)
        }
        try transaction.set("reps", to: .number(reps), on: set)
        try transaction.set("loggedAt", to: .date(day), on: set)
        try transaction.set("source", to: .choice(SetSource.typed.rawValue), on: set)
        return set
    }

    public func summary(in store: ObjectStore) -> String {
        let name = store.classDef(id: exercise)?.name ?? "A best"
        return "\(name) \(WorkoutProgress.format(weight)) \((unit ?? .kilograms).symbol) × "
            + "\(WorkoutProgress.format(reps)), a best added by hand"
    }
}

@MainActor
public extension TrainingLedger {
    /// A best he typed in, with its day. `id` is the entry that holds it: `DeleteObject` on it takes it out.
    struct TypedBest: Identifiable, Hashable, Sendable {
        public let id: UUID
        public let set: LoggedSet
        public let day: Date
    }

    /// The bests he typed in for a lift and its variants (or the lift alone), newest day first.
    func typedBests(of exercise: ClassDef, includingVariants: Bool = true) -> [TypedBest] {
        guard let entryClass = classes[.exerciseEntry],
              let exerciseField = store.field("exercise", of: entryClass)?.id else { return [] }
        var found: [TypedBest] = []
        for own in includingVariants ? ClassResolver.descendants(of: exercise) : [exercise] {
            for link in own.incomingLinks ?? [] where link.fieldID == exerciseField {
                // In a workout: an ordinary entry, skipped before anything of it is read.
                guard let entry = link.from, entry.parent == nil, !entry.isDeleted else { continue }
                for set in entry.children ?? [] where !set.isDeleted && store.isTypedBest(set) {
                    guard let logged = loggedSet(set) else { continue }
                    found.append(TypedBest(id: entry.id, set: logged,
                                           day: store.value("loggedAt", of: set)?.dateValue ?? set.createdAt))
                }
            }
        }
        return found.sorted { ($0.day, $0.id.uuidString) > ($1.day, $1.id.uuidString) }
    }
}

public extension ObjectStore {
    /// Whether a set, or the entry that holds it, is a best typed in by hand: outside every workout count.
    func isTypedBest(_ object: ObjectRecord) -> Bool {
        if let parent = object.parent {
            return parent.parent == nil && value("source", of: object)?.stringValue == SetSource.typed.rawValue
        }
        return (object.children ?? []).contains { value("source", of: $0)?.stringValue == SetSource.typed.rawValue }
    }
}
