import Foundation

/// Runs typed actions and keeps the operation log: commit, pending previews, undo and redo.
///
/// - Every action is one `OpRecord` holding the ops it applied, its actor and a one-line summary.
/// - A pending action (Tess's ghost row) is already applied, so it shows; `commit` makes it final,
///   `discard` reverts it.
/// - Undo and redo replay ops only where the data still looks the way the op left it. Anything changed since
///   (by a later edit or a sync) is left alone and reported as a conflict, never overwritten.
@MainActor
public final class ActionEngine {
    public struct Result<Output> {
        public let record: OpRecord
        public let output: Output
    }

    public enum ReplayOutcome: Equatable {
        case applied
        /// Some ops were skipped because the data changed since; the rest were applied.
        case partial(skipped: [Op])
        case nothingToDo
        /// The change holds a step a newer Tessera wrote. Nothing was changed, and its state is as it was.
        case unreadable
    }

    public let store: ObjectStore
    public let classes: [SystemCatalog.Key: ClassDef]
    /// How long a pending preview waits before `commitExpired` makes it final.
    public var pendingGracePeriod: TimeInterval = 2

    public init(store: ObjectStore, classes: [SystemCatalog.Key: ClassDef]) {
        self.store = store
        self.classes = classes
    }

    /// Set by Tess's router while one route runs, so the ops it performs record which route and model did them.
    public var attribution: (route: OpRoute, model: String?)?
    /// The zone stamped on each record: the device's zone now (autoupdating, so a flight is seen without a relaunch;
    /// QA Z1), unless a test sets it.
    public var zone: () -> TimeZone = { TimeZone.autoupdatingCurrent }
    /// The clock actions read when the caller gave no time (the app sets its own, so `-demoTime` and the test world
    /// hold; Kitchen actions use it for "tomorrow's 4 am" and "this weekday").
    public var now: () -> Date = { Date.now }
    /// Gregorian in the engine's zone: the calendar days are read in.
    public func calendar() -> Calendar {
        var calendar = Calendar.current
        calendar.timeZone = zone()
        return calendar
    }

    // MARK: Performing

    /// Runs an action and logs it. If it throws, everything it wrote so far is rolled back.
    @discardableResult
    public func perform<A: EngineAction>(_ action: A, by actor: Actor,
                                         pending: Bool = false) throws -> Result<A.Output>
    {
        var transaction = Transaction(store: store, classes: classes, now: now(), calendar: calendar())
        let output: A.Output
        do {
            output = try action.apply(&transaction)
        } catch {
            // Not in the log yet, so the way back is told here: a class it made goes with what it held.
            unlogged = transaction.ops
            defer { unlogged = [] }
            _ = replay(transaction.ops.reversed().map(\.inverse), guarded: false)
            throw error
        }
        let record = OpRecord(
            action: A.descriptor.name,
            actor: actor,
            summary: action.summary(in: store, output: output),
            ops: transaction.ops,
            state: pending ? .pending : .committed
        )
        record.receipt = action.receipt(in: store, output: output)
        if let attribution, actor == .tess {
            record.routeRaw = attribution.route.rawValue
            record.model = attribution.model
        }
        // Which zone he was in, so a day can be read where it happened (a New York session stays Wednesday's).
        record.zone = zone().identifier
        // A mount that changed nothing writes nothing (the record is returned but never stored).
        if (transaction.ops.isEmpty && !action.logsWhenEmpty) || !action.recordsOps {
            return Result(record: record, output: output)
        }
        store.context.insert(record)
        if !pending {
            notify(record)
        }
        return Result(record: record, output: output)
    }

    /// Decodes a tool call (from Tess, Claude or an intent) and runs it. Dates are ISO 8601.
    @discardableResult
    public func perform(named name: String, arguments: Data, by actor: Actor,
                        pending: Bool = false) throws -> OpRecord
    {
        let action = try ActionRegistry.decode(name: name, arguments: arguments)
        return try performErased(action, by: actor, pending: pending)
    }

    private func performErased(_ action: some EngineAction, by actor: Actor, pending: Bool) throws -> OpRecord {
        try perform(action, by: actor, pending: pending).record
    }

    // MARK: Observers

    /// Called on the main actor for every action once it's committed (straight away, or when a preview commits).
    /// Integrations hang off this: Apple Health saves a workout when `finishWorkout` lands.
    public func observe(_ observer: @escaping @MainActor (OpRecord) -> Void) {
        observers.append(observer)
    }

    private var observers: [@MainActor (OpRecord) -> Void] = []
    /// What a failed action did, while it is being taken back.
    private var unlogged: [Op] = []

    private func notify(_ record: OpRecord) {
        for observer in observers {
            observer(record)
        }
    }

    // MARK: Pending previews

    public func commit(_ record: OpRecord) throws {
        guard record.state == .pending else { throw ActionError.notPending(record.id) }
        record.state = .committed
        notify(record)
    }

    /// Reverts a preview the person dismissed.
    @discardableResult
    public func discard(_ record: OpRecord) throws -> ReplayOutcome {
        guard record.state == .pending else { throw ActionError.notPending(record.id) }
        return undo(record)
    }

    /// Commits every preview older than the grace period, except a room patch that widens reach (it waits for Allow).
    /// Call it from a timer or on the next interaction.
    public func commitExpired(now: Date = .now) {
        for record in pendingRecords()
            where now.timeIntervalSince(record.createdAt) >= pendingGracePeriod && !RoomReach.holds(record, in: store)
        {
            record.state = .committed
            notify(record)
        }
    }

    public func pendingRecords() -> [OpRecord] {
        store.context.all(OpRecord.self)
            .filter { $0.state == .pending }
            .sorted { $0.createdAt < $1.createdAt }
    }

    /// Whether an object only exists or changed because of a preview (draw it as a ghost).
    public func isPending(_ objectID: UUID) -> Bool {
        pendingRecords().contains { $0.objectIDs.contains(objectID) }
    }

    // MARK: Undo & redo

    /// Reverts an action. Works on any committed or pending record, not only the latest. What was logged since inside
    /// something it made stays (`stepsBack`); a workout's start with sets in it is refused, and its state is as it was.
    @discardableResult
    public func undo(_ record: OpRecord) -> ReplayOutcome {
        guard record.state != .undone else { return .nothingToDo }
        guard record.isReadable else { return .unreadable }
        guard let steps = stepsBack(of: record) else {
            return .partial(skipped: record.ops.reversed().map(\.inverse))
        }
        let places = workoutProcesses(in: record)
        // Places to write again: where the workout stays without this, or its place has been written since.
        var moved = steps.count < record.ops.count ? workoutsKept(from: record) : []
        var outcome = replay(steps, guarded: true)
        record.state = .undone
        if case let .partial(skipped) = outcome {
            let passed = skipped.filter { isPlace($0, in: places) }
            moved.formUnion(passed.map(\.objectID))
            let left = skipped.filter { !passed.contains($0) }
            outcome = left.isEmpty ? .applied : .partial(skipped: left)
        }
        if outcome == .applied {
            // The last of what a lift or a workout held is gone, and so is the set that made it.
            for (holder, steps) in outlived(by: record) where isEmpty(holder) {
                _ = replay(steps.reversed().map(\.inverse), guarded: true)
            }
        }
        moved.forEach(keepPlace)
        return outcome
    }

    @discardableResult
    public func redo(_ record: OpRecord) -> ReplayOutcome {
        guard record.state == .undone else { return .nothingToDo }
        guard record.isReadable else { return .unreadable }
        for (holder, steps) in outlived(by: record).reversed() where holder.isDeleted {
            _ = replay(steps, guarded: true)
        }
        let outcome = replay(record.ops, guarded: true)
        record.state = .committed
        return outcome
    }

    /// Undoes the latest action, optionally only one by a given actor ("undo what Tess did") or of a given
    /// kind ("undo the last set" from the Lock Screen: `undoLatest(action: LogSet.descriptor.name)`).
    @discardableResult
    public func undoLatest(by actor: Actor? = nil, action: String? = nil) -> OpRecord? {
        // With neither an actor nor an action named, the app's own housekeeping (the 04:00 roll, a wrap-up) is skipped:
        // Undo takes back
        // what he did, never the roll that ran at 04:00 (QA D1).
        let match = { (record: OpRecord) in
            record.state != .undone
                && (actor.map { record.actor == $0 } ?? (action != nil || record.actor != .system))
                && (action == nil || record.action == action)
        }
        guard let record = history(limit: 200).first(where: match) else { return nil }
        // Nothing older goes in its place: that would take back something he didn't mean.
        return undo(record) == .unreadable || record.state != .undone ? nil : record
    }

    /// A set taken back by `takeBackLatestSet()`: the record that undid it and its number in its exercise.
    public struct TakenBackSet {
        public let record: OpRecord
        /// 1-based, counted among the exercise's sets before it went.
        public let number: Int
    }

    /// Takes back exactly one set: the newest one logged (typed, the prefill hold, the Lock Screen's Done, Tess) in
    /// the workout that's still going. Never reaches into a finished workout, and never takes more than that set:
    /// when the action that logged it also made other things (Quick Capture's "3x10 bench 80" logs three sets and
    /// may start the workout), only the newest of its sets is deleted, through the op log, and the rest stays.
    @discardableResult
    public func takeBackLatestSet(by actor: Actor = .intent) -> TakenBackSet? {
        guard let setClass = classes[.set], let workoutClass = classes[.workout] else { return nil }
        for record in history(limit: 300) where record.state != .undone {
            var created = 0
            var newest: ObjectRecord?
            for op in record.ops {
                guard case let .create(objectID, classID, _, _) = op else { continue }
                created += 1
                guard let classDef = store.classDef(id: classID), store.isSubclass(classDef, ofClassID: setClass.id),
                      let set = store.object(id: objectID), !set.isDeleted else { continue }
                newest = set
            }
            guard let set = newest, let workout = store.ancestor(of: set, ofClass: workoutClass) else { continue }
            guard store.value("endedAt", of: workout) == nil else { return nil }
            let siblings = set.parent?.orderedChildren.filter { !$0.isDeleted } ?? [set]
            let number = (siblings.firstIndex { $0.id == set.id } ?? siblings.count - 1) + 1
            if created == 1 {
                undo(record)
                return TakenBackSet(record: record, number: number)
            }
            guard let deletion = try? perform(DeleteObject(object: set.id), by: actor) else { return nil }
            return TakenBackSet(record: deletion.record, number: number)
        }
        return nil
    }

    /// `takeBackLatestSet()`, returning only the record.
    @discardableResult
    public func undoLatestSet() -> OpRecord? {
        takeBackLatestSet()?.record
    }

    // MARK: History

    /// Newest first.
    public func history(limit: Int = 100) -> [OpRecord] {
        Array(newestFirst().prefix(limit))
    }

    /// Records made in `start ..< end`, newest first. Filters before it sorts, so one day's read never sorts years of
    /// history (the Day log's window, QA S1 on #318).
    public func history(from start: Date, to end: Date) -> [OpRecord] {
        store.context.operations.values.filter { $0.createdAt >= start && $0.createdAt < end }
            .sorted { ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString) }
    }

    /// Actions that touched an object, newest first (for the object page's history scrubber).
    public func history(of objectID: UUID, limit: Int = 100) -> [OpRecord] {
        Array(newestFirst().lazy.filter { $0.objectIDs.contains(objectID) }.prefix(limit))
    }

    private func newestFirst() -> [OpRecord] {
        store.context.all(OpRecord.self).sorted { ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString) }
    }

    // MARK: Replay

    private func replay(_ ops: [Op], guarded: Bool) -> ReplayOutcome {
        var skipped: [Op] = []
        let removed = Set(ops.compactMap { op -> UUID? in
            if case let .deleteClass(classID, _, _, _, _) = op {
                classID
            } else {
                nil
            }
        })
        for operation in ops where !apply(operation, guarded: guarded, removedClasses: removed) {
            skipped.append(operation)
        }
        return skipped.isEmpty ? .applied : .partial(skipped: skipped)
    }

    /// Applies one op. When guarded, only if the current state still matches the op's "before".
    /// `removedClasses` are the classes this replay takes away: their fields go only when they do.
    private func apply(_ operation: Op, guarded: Bool, removedClasses: Set<UUID>) -> Bool {
        // Classes and fields are not objects: their ops are applied here.
        switch operation {
        case let .createClass(classID, parent, name, symbol, color):
            guard store.classDef(id: classID) == nil else { return !guarded }
            store.createClass(name: name, parent: parent.flatMap { store.classDef(id: $0) }, symbolName: symbol,
                              colorRole: color, id: classID)
            return true
        case let .deleteClass(classID, _, _, _, _):
            guard let classDef = store.classDef(id: classID) else { return !guarded }
            return store.deleteClass(classDef, canMove: canFindTheirWayBack)
        case let .createField(classID, shape):
            guard store.context.fields[shape.id] == nil else { return !guarded }
            guard let classDef = store.classDef(id: classID) else { return false }
            let field = shape.makeField()
            // A rename he hasn't taken back outlives an undo and redo of the class.
            field.name = lastRename(of: shape.id, in: classID) ?? field.name
            // So do the choices added since.
            for choice in choicesAdded(to: shape.id, in: classID) where !field.enumOptions.contains(choice) {
                field.enumOptions.append(choice)
            }
            store.addField(field, to: classDef)
            return true
        case let .deleteField(classID, shape):
            guard let field = store.context.fields[shape.id] else { return !guarded }
            if removedClasses.contains(classID), let classDef = store.classDef(id: classID),
               !store.canDeleteClass(classDef, canMove: canFindTheirWayBack)
            {
                return false
            }
            return store.deleteField(field)
        case let .renameField(_, fieldID, old, new):
            guard let field = store.context.fields[fieldID], !guarded || field.name == old else { return false }
            field.name = new
            store.invalidateCaches()
            return true
        case let .addChoice(_, fieldID, choice):
            guard let field = store.context.fields[fieldID] else { return false }
            if !field.enumOptions.contains(choice) {
                field.enumOptions.append(choice)
                store.invalidateCaches()
            }
            return true
        case let .removeChoice(_, fieldID, choice):
            guard let field = store.context.fields[fieldID] else { return !guarded }
            // Something else he has says this word, so the field goes on holding it.
            if !isChosen(choice, in: fieldID) {
                field.enumOptions.removeAll { $0 == choice }
                store.invalidateCaches()
            }
            return true
        default:
            break
        }
        guard let object = store.object(id: operation.objectID) else { return false }
        switch operation {
        case .create, .restore:
            // Redoing a creation brings the same object back.
            return setDeleted(false, object, guarded: guarded)
        case .softDelete:
            return setDeleted(true, object, guarded: guarded)
        case let .setSortIndex(_, old, new):
            if guarded, object.sortIndex != old {
                return false
            }
            object.sortIndex = new
            store.noteChange(object)
        case let .setTitle(_, old, new):
            if guarded, object.title != old {
                return false
            }
            object.title = new
            object.updatedAt = .now
            store.noteChange(object)
        case let .setValue(_, field, old, new):
            if guarded, object.values[field] != old {
                return false
            }
            store.setRaw(fieldID: field, to: new, on: object)
        case let .setLinks(_, field, old, new):
            if guarded, store.ownLinkTargets(fieldID: field, of: object) != old {
                return false
            }
            store.setLinksRaw(fieldID: field, on: object, to: new)
        case .createClass, .deleteClass, .createField, .deleteField, .renameField, .addChoice, .removeChoice:
            return false
        }
        return true
    }

    private func setDeleted(_ deleted: Bool, _ object: ObjectRecord, guarded: Bool) -> Bool {
        guard object.isDeleted != deleted else { return !guarded }
        if deleted {
            store.softDelete(object)
        } else {
            guard returnToClass(object) else { return false }
            store.restore(object)
            returnChoices(of: object)
        }
        return true
    }

    // MARK: Objects of a class that was undone

    /// The class each object was made in, from the op log.
    private func madeIn(_ ids: Set<UUID>) -> [UUID: UUID] {
        var found: [UUID: UUID] = [:]
        for record in store.context.operations.values where record.objectIDs.contains(where: ids.contains) {
            for case let .create(object, classID, _, _) in record.ops where ids.contains(object) {
                found[object] = classID
            }
        }
        for case let .create(object, classID, _, _) in unlogged where ids.contains(object) {
            found[object] = classID
        }
        return found
    }

    /// Deleted objects may outlive their class only when the log says which class to put them back in.
    private func canFindTheirWayBack(_ objects: [ObjectRecord]) -> Bool {
        guard !objects.isEmpty else { return true }
        let made = madeIn(Set(objects.map(\.id)))
        return objects.allSatisfy { made[$0.id] != nil && made[$0.id] == $0.classDef?.id }
    }

    /// Before an object comes back: it and what is inside it return to the class they were made in, if undoing that
    /// class moved them up. False while that class is still undone; it has to come back first.
    private func returnToClass(_ object: ObjectRecord) -> Bool {
        var family = [object]
        var index = 0
        while index < family.count {
            family.append(contentsOf: Array(family[index].children ?? []))
            index += 1
        }
        let made = madeIn(Set(family.map(\.id)))
        var moves: [(ObjectRecord, ClassDef)] = []
        for item in family {
            guard let home = made[item.id], home != item.classDef?.id else { continue }
            if let classDef = store.classDef(id: home) {
                moves.append((item, classDef))
            } else if isUndone(classID: home) {
                return false
            }
        }
        for (item, classDef) in moves {
            item.classDef = classDef
        }
        return true
    }

    private func lastRename(of fieldID: UUID, in classID: UUID) -> String? {
        store.context.operations.values.filter { $0.state != .undone && $0.objectIDs.contains(classID) }
            .sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
            .flatMap(\.ops).reduce(nil) { name, op in
                if case let .renameField(_, renamed, _, new) = op, renamed == fieldID {
                    new
                } else {
                    name
                }
            }
    }

    /// The words added to a choice field that he hasn't taken back, oldest first.
    private func choicesAdded(to fieldID: UUID, in classID: UUID) -> [String] {
        store.context.operations.values.filter { $0.state != .undone && $0.objectIDs.contains(classID) }
            .sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
            .flatMap(\.ops).compactMap { op in
                if case let .addChoice(_, field, choice) = op, field == fieldID {
                    choice
                } else {
                    nil
                }
            }
    }

    /// A word taken out of a kind's choices while only a deleted thing held it comes back with that thing.
    private func returnChoices(of object: ObjectRecord) {
        guard !object.isDeleted else { return }
        for (id, value) in object.values.storage {
            guard case let .choice(word) = value, !word.isEmpty, let field = store.context.fields[id],
                  field.kind == .choice, let owner = field.owner, owner.systemKey == nil,
                  !field.enumOptions.contains(word) else { continue }
            field.enumOptions.append(word)
            store.invalidateCaches()
        }
        for child in Array(object.children ?? []) {
            returnChoices(of: child)
        }
    }

    /// Whether a live object holds this choice.
    private func isChosen(_ choice: String, in fieldID: UUID) -> Bool {
        store.context.objects.values.contains { !$0.isDeleted && $0.values[fieldID] == .choice(choice) }
    }

    private func isUndone(classID: UUID) -> Bool {
        store.context.operations.values.contains { record in
            record.state == .undone && record.objectIDs.contains(classID)
        }
    }
}
