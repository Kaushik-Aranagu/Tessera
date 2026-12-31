import Foundation

/// One thing he finished today, for the star it becomes in the mosaic's sky (sheet 430): what it was, when, and its
/// room's color. Drawn on this phone only and never counted. Money, health and private things are not in it at all.
public struct DoneThing: Equatable, Sendable, Identifiable {
    /// The thing itself, so its star keeps its place all day and nothing makes two.
    public let id: UUID
    public let name: String
    public let at: Date
    public let accent: OneThing.Accent

    /// "Push A, 6:32 pm".
    public func line(calendar: Calendar = .current) -> String {
        "\(name), \(HouseTime.clock(at, calendar: calendar))"
    }
}

@MainActor
public enum DoneToday {
    private static let finishes: Set<String> = [
        "setTaskDone", "finishWorkout", "finishWorkoutEarly", "finishShop", "finishCookSession", "finishCooking",
        "finishListRun", "endProcess", "finishBook", "tendRoutine", "tendRoutineStep",
    ]

    /// What he finished since his day began at 4 am, in the order he did. One he took back is gone from it.
    public static func things(engine: ActionEngine, now: Date, calendar: Calendar = .current) -> [DoneThing] {
        let start = TesseraDay(calendar: calendar).start(of: now)
        var seen: Set<UUID> = [], found: [DoneThing] = []
        for record in engine.history(from: start, to: now.addingTimeInterval(1)).reversed()
            where record.state == .committed && record.actor != .system && finishes.contains(record.action)
        {
            // A shop or a list run may touch only its process.
            let touched = record.objectIDs.compactMap { engine.store.object(id: $0) }.flatMap { object in
                object.classDef?.id == engine.classes[.process]?.id
                    ? engine.store.linkedObjects("subject", of: object) : [object]
            }
            for object in touched where !object.isDeleted {
                guard let (subject, name, accent) = finished(object, by: record.action, engine),
                      isPlain(name, engine), seen.insert(subject.id).inserted else { continue }
                found.append(DoneThing(id: subject.id, name: name, at: record.createdAt, accent: accent))
            }
        }
        return found
    }

    /// What a finish was about. A dish is itself whether he cooked it or ticked its task; the rest of what an action
    /// touched (sets, processes, the sink) is nothing he finished.
    private static func finished(_ object: ObjectRecord, by action: String, _ engine: ActionEngine)
        -> (ObjectRecord, String, OneThing.Accent)?
    {
        let store = engine.store, classes = engine.classes
        guard let classID = object.classDef?.id, !PrivateKinds.holds(object) else { return nil }
        func shown(_ record: ObjectRecord) -> String? {
            let name = AppSummaryLines.shown(record.title, in: store, classes: classes, of: record)
            return name.isPrivate ? nil : name.text
        }
        switch classID {
        case classes[.task]?.id:
            guard store.value("isDone", of: object) == .bool(true) else { return nil }
            if let recipe = store.linkedObjects("about", of: object)
                .first(where: { $0.classDef?.id == classes[.recipe]?.id })
            {
                return shown(recipe).map { (recipe, $0, .app(.kitchen)) }
            }
            let name = OneThings.taskName(object, engine: engine)
            return name.isPrivate ? nil : (object, name.text, .ink)
        case classes[.workout]?.id:
            guard store.value("endedAt", of: object) != nil else { return nil }
            return shown(object).map { (object, $0, .app(.training)) }
        case classes[.cook]?.id:
            guard store.value("cookedAt", of: object) != nil,
                  let recipe = store.linkedObjects("recipe", of: object).first else { return nil }
            return shown(recipe).map { (recipe, $0, .app(.kitchen)) }
        case classes[.list]?.id:
            guard action == "finishShop" || action == "finishListRun" else { return nil }
            return object.id == Groceries.listID ? (object, "Groceries", .app(.kitchen))
                : shown(object).map { (object, $0, .app(.lists)) }
        case classes[.routineRun]?.id:
            guard let routine = store.linkedObjects("routine", of: object).first else { return nil }
            return shown(routine).map { (routine, $0, .app(.routines)) }
        case classes[.book]?.id where action == "finishBook":
            return shown(object).map { (object, $0, .app(.notes)) }
        default: return nil
        }
    }

    private static func isPlain(_ name: String, _ engine: ActionEngine) -> Bool {
        let words = PrivateFacts.words(name.lowercased())
        return !name.isEmpty && !TrackedKind.saysMoneyOrBody(name)
            && !words.contains { TessMemoryScreen.healthWords.contains($0) || TessMemoryScreen.moneyWords.contains($0) }
            && !AppSummaryLines.shown(name, in: engine.store, classes: engine.classes).isPrivate
    }
}
