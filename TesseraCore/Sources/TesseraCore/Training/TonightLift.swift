import Foundation

/// One of tonight's lifts for the Deck's bar, every weight in the unit asked for.
public struct TonightLift: Identifiable, Equatable, Sendable {
    /// The routine slot or workout entry it came from: `PickTonightWeight`'s item.
    public let id: UUID
    public let exercise: UUID
    public let name: String
    public let equipment: EquipmentKind?
    /// What set 1 opens at, on a weight that can be loaded; nil when there is nothing to load.
    public let planned: Double?
    /// The heaviest weight last time; nil the first time.
    public let last: Double?
    /// Set 1 last time, on a weight that can be loaded, to set beside `planned`; nil the first time.
    public let lastOpening: Double?
    public let sets: Int
    public let reps: Int
    /// Every weight that can be loaded, ascending.
    public let loads: [Double]
    /// The empty bar; nil for anything without one.
    public let bar: Double?
    /// The plate sizes he has, heaviest first; empty without a bar.
    public let plates: [Double]
    let plateLoad: PlateLoad?

    /// One side's plates, heaviest first (empty for the bare bar), or nil without a bar or when nothing makes it.
    public func platesPerSide(_ weight: Double) -> [Double]? {
        plateLoad?.plates(for: weight)
    }
}

@MainActor
public extension TrainingLedger {
    /// Tonight's lifts from a routine or a workout, in order. A private exercise is skipped, and a private routine or
    /// workout gives none.
    func tonightLifts(of source: ObjectRecord, unit: MassUnit) -> [TonightLift] {
        guard ObjectPrivacy.shownLabel(of: source, in: store, classes: classes) == nil else { return [] }
        let isWorkout = classes[.workout].map { workout in
            source.classDef.map { ClassResolver.isSubclass($0, of: workout) } ?? false
        } ?? false
        return source.orderedChildren.compactMap { item in
            guard !item.isDeleted, let exercise = store.linkedClass("exercise", of: item),
                  !ObjectPrivacy.isPrivateWord(exercise.name, in: store) else { return nil }
            let lastSets = sessions(of: exercise, excludingWorkout: isWorkout ? source.id : nil).first?.sets ?? []
            let planned: Double?
            let sets: Double?
            let reps: Int
            if isWorkout {
                planned = openingWeight(of: item)
                sets = store.number("targetSets", of: item)
                reps = store.number("targetReps", of: item).map(Int.init) ?? prefill(for: item).reps
            } else {
                let target = nextTarget(for: exercise, slot: item)
                // As `StartRoutine` would lay it out: last time's set 1 may be lighter than its heaviest.
                let weight = target.weight ?? store.startingWeight(for: exercise)
                planned = openingSet(
                    target: weight,
                    reps: target.reps,
                    picks: [nextWeight(of: item)].compactMap(\.self),
                    last: lastSets
                )?.weight ?? weight
                sets = store.number("sets", of: item)
                reps = target.reps
            }
            let own = store.loadProfile(for: exercise)
            let profile = store.loadProfile(for: exercise, unit: unit)
            let plateLoad = profile as? PlateLoad
            let loads = profile.loadable(upTo: unit == .pounds ? 660 : 300)
            // A kilogram weight that is really the pound one beside it (the 20 kg bar, 45 lb) reads as that; any other
            // reads as it is.
            let shown = { (kilograms: Double) -> Double in
                guard unit == .pounds else { return kilograms }
                let exact = unit.fromKilograms(kilograms, rounded: false)
                if abs(own.nearest(to: kilograms) - kilograms) < 0.001,
                   let near = loads.min(by: { abs($0 - exact) < abs($1 - exact) }), abs(near - exact) < 1
                {
                    return near
                }
                return unit.fromKilograms(kilograms)
            }
            let dial = store.weightDial(for: exercise)
            let opened = { (kilograms: Double) in shown(unit == .pounds ? kilograms : dial.snap(kilograms)) }
            return TonightLift(
                id: item.id, exercise: exercise.id, name: exercise.name, equipment: store.equipmentKind(of: exercise),
                planned: planned.map(opened),
                last: lastSets.map(\.weight).max().map(shown), lastOpening: lastSets.first.map { opened($0.weight) },
                sets: Int(sets ?? 3), reps: reps, loads: loads, bar: plateLoad?.bar,
                plates: plateLoad.map { Set($0.plates).sorted(by: >) } ?? [], plateLoad: plateLoad
            )
        }
    }
}

/// Picks tonight's weight for one lift, on the routine's slot or on a workout not started yet. The first set opens
/// at it even when it is less than last time.
public struct PickTonightWeight: EngineAction {
    public static let descriptor = ActionDescriptor(
        name: "pickTonightWeight", summary: "Pick tonight's weight for a lift",
        parameters: [
            .init("item", .object, "A routine slot, or an exercise in a workout not started yet"),
            .init("weight", .number, "Weight in kilograms"),
        ], isOfferedToModel: false
    )

    public var item: UUID
    public var weight: Double

    public init(item: UUID, weight: Double) {
        self.item = item
        self.weight = weight
    }

    public func apply(_ transaction: inout Transaction) throws {
        guard (0 ... 1000).contains(weight) else {
            throw ActionError.invalidArguments(action: Self.descriptor.name, reason: "weight must be 0 to 1000 kg")
        }
        if let slot = try? transaction.object(item, is: .slot) {
            return try EditSlot(slot: slot.id, nextWeight: weight).apply(&transaction)
        }
        let entry = try transaction.object(item, is: .exerciseEntry)
        let store = transaction.store
        guard let workout = try store.ancestor(of: entry, ofClass: transaction.classDef(.workout)),
              ["startedAt", "endedAt"].allSatisfy({ store.value($0, of: workout) == nil }),
              entry.orderedChildren.isEmpty
        else {
            throw ActionError.invalidArguments(action: Self.descriptor.name, reason: "the workout has started")
        }
        try transaction.set("targetWeight", to: .mass(weight), on: entry)
        try transaction.set("pickedWeight", to: .mass(weight), on: entry)
        if let slot = store.linkedObjects("slot", of: entry).first,
           store.linkedClass("exercise", of: slot)?.id == store.linkedClass("exercise", of: entry)?.id
        {
            try EditSlot(slot: slot.id, nextWeight: weight).apply(&transaction)
        }
    }

    public func summary(in _: ObjectStore) -> String {
        "Changed tonight's weight"
    }
}
