import Foundation

/// Undo inside a workout. Saying the first set also starts the workout, so that one change made the workout and holds
/// everything logged since: Undo takes back what the change logged and keeps whatever still holds something else.
extension ActionEngine {
    /// The steps that take a record back, newest first. Nil when it only set out a workout (a start, an added lift)
    /// that has had sets logged in it since: there is nothing of it to take back without them.
    func stepsBack(of record: OpRecord) -> [Op]? {
        let steps = record.ops.reversed().map(\.inverse)
        let made = Set(record.ops.compactMap(Self.created))
        let kept = made.filter { id in
            isA(id, .workout, .exerciseEntry) && holdsMore(than: made, in: id)
        }
        guard !kept.isEmpty else { return steps }
        guard made.contains(where: { isA($0, .set) }) else { return nil }
        return steps.filter { step in
            let id = step.objectID
            // A workout that stays keeps running: its process stays, and one it set aside stays aside.
            return !kept.contains(id) && !(isA(id, .process) && (!made.contains(id) || isProcess(id, ofOneOf: kept)))
        }
    }

    /// The workouts' processes this record touched, asked before it is taken back. None for a change to nothing but a
    /// process: the place is then what it changed.
    func workoutProcesses(in record: OpRecord) -> Set<UUID> {
        let touched = Set(record.ops.map(\.objectID))
        guard touched.contains(where: { !isA($0, .process) }) else { return [] }
        return touched.filter { isA($0, .process) && workout(of: $0) != nil }
    }

    /// The open processes of the workouts this record logged in.
    func workoutsKept(from record: OpRecord) -> Set<UUID> {
        guard let workoutClass = classes[.workout] else { return [] }
        let table = ProcessTable(engine: self)
        return Set(record.ops.compactMap(Self.created).compactMap { store.object(id: $0) }.compactMap { object in
            store.ancestor(of: object, ofClass: workoutClass).flatMap { table.process(for: $0)?.object.id }
        })
    }

    /// Whether a step is a workout's place (its next set, the rest that runs). It is written again after every set, so
    /// it
    /// rarely matches what the set wrote, and it isn't his.
    func isPlace(_ step: Op, in processes: Set<UUID>) -> Bool {
        guard case let .setValue(id, field, _, _) = step, processes.contains(id),
              let processClass = classes[.process] else { return false }
        return ["resumePoint", "nextStep", "lastTouchedAt"].contains {
            ClassResolver.field($0, of: processClass)?.id == field
        }
    }

    /// The workout goes on from the set that is next now. The rest that runs stays, unless its set has gone.
    func keepPlace(in process: UUID) {
        guard let object = store.object(id: process), !object.isDeleted, let workout = workout(of: process),
              let open = ProcessTable(engine: self).process(for: workout), open.object.id == process else { return }
        let progress = WorkoutProgress(of: workout, ledger: TrainingLedger(store: store, classes: classes))
        var point = progress.resumePoint
        let extras = open.resumePoint?.extras ?? [:]
        if extras.values.compactMap(UUID.init(uuidString:)).allSatisfy({ store.object(id: $0)?.isDeleted == false }) {
            point.extras = extras
        }
        guard let text = point.encoded else { return }
        try? store.set("resumePoint", to: .text(text), on: object)
        try? store.set("nextStep", to: progress.nextStep.map(FieldValue.text), on: object)
    }

    /// What `record` logged in: the lift and its workout, inside first, each with the steps that made it when that
    /// change
    /// is undone already and it only stayed for what it held.
    func outlived(by record: OpRecord) -> [(holder: ObjectRecord, steps: [Op])] {
        var holders: [ObjectRecord] = []
        for id in record.ops.compactMap(Self.created) where isA(id, .set, .exerciseEntry) {
            var above = store.object(id: id)?.parent
            while let holder = above {
                if isA(holder.id, .workout, .exerciseEntry), !holders.contains(where: { $0.id == holder.id }) {
                    holders.append(holder)
                }
                above = holder.parent
            }
        }
        guard !holders.isEmpty else { return [] }
        let undone = store.context.operations.values.filter { $0.id != record.id && $0.state == .undone }
        return holders.sorted { !isA($0.id, .workout) && isA($1.id, .workout) }.compactMap { holder in
            guard let maker = undone.first(where: { $0.ops.contains { Self.created($0) == holder.id } }) else {
                return nil
            }
            // A workout comes with its process and what that set aside.
            let withProcess = isA(holder.id, .workout)
            return (holder, maker.ops.filter {
                $0.objectID == holder.id || (withProcess && isA($0.objectID, .process))
            })
        }
    }

    func isEmpty(_ holder: ObjectRecord) -> Bool {
        !holder.isDeleted && !holdsMore(than: [], in: holder.id)
    }

    private static func created(_ step: Op) -> UUID? {
        if case let .create(id, _, _, _) = step {
            id
        } else {
            nil
        }
    }

    private func isA(_ id: UUID, _ keys: SystemCatalog.Key...) -> Bool {
        guard let classDef = store.object(id: id)?.classDef else { return false }
        return keys.contains { key in classes[key].map { ClassResolver.isSubclass(classDef, of: $0) } ?? false }
    }

    private func holdsMore(than made: Set<UUID>, in id: UUID) -> Bool {
        (store.object(id: id)?.children ?? []).contains { child in
            !child.isDeleted && (!made.contains(child.id) || holdsMore(than: made, in: child.id))
        }
    }

    private func workout(of process: UUID) -> ObjectRecord? {
        guard let object = store.object(id: process) else { return nil }
        return store.linkedObjects("subject", of: object).first { isA($0.id, .workout) }
    }

    private func isProcess(_ id: UUID, ofOneOf workouts: Set<UUID>) -> Bool {
        workout(of: id).map { workouts.contains($0.id) } ?? false
    }
}
