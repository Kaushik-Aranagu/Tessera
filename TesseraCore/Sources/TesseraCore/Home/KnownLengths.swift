import Foundation

/// How long things take him, read from the times he did them. Only what he has done three times or more has a length:
/// a guess would put a thing in a quarter of an hour that needs a whole one.
@MainActor
struct KnownLengths {
    /// Times he must have done it before its length may be said.
    static let timesNeeded = 3
    /// The latest times that count, so a length follows him as it changes.
    static let latest = 5
    /// A run shorter or longer than this says he forgot to start or stop it.
    static let believed = 1 ... 180

    struct Length: Equatable {
        let minutes: Int
        /// The minutes he gave its steps, for a routine he only ever marks as done: nothing timed him.
        var isSetByHim = false
    }

    private let engine: ActionEngine
    /// Minutes of each finished run, newest first, by what was done.
    private let runs: [String: [Int]]

    /// Goes through every finished process once. A run he set aside, or left for another, is not a length.
    init(engine: ActionEngine) {
        self.engine = engine
        let store = engine.store
        let processes = engine.classes[.process].map { store.objects(of: $0) } ?? []
        let starts = processes.compactMap { store.value("startedAt", of: $0)?.dateValue }.sorted()
        // Only a run that was set aside or picked up again was touched by one of these.
        let broken = Set(engine.store.context.operations.values.filter {
            $0.state != .undone && ["suspendProcess", "resumeProcess"].contains($0.action)
        }.flatMap(\.objectIDs))
        var found: [String: [(end: Date, minutes: Int)]] = [:]
        for process in processes where !process.isDeleted && !broken.contains(process.id) {
            guard store.value("endReason", of: process)?.stringValue == ProcessEndReason.done.rawValue,
                  let start = store.value("startedAt", of: process)?.dateValue,
                  let end = store.value("endedAt", of: process)?.dateValue,
                  !starts.contains(where: { $0 > start && $0 < end }),
                  let subject = store.linkedObjects("subject", of: process).first,
                  let key = Self.key(of: subject, engine) else { continue }
            let minutes = Int((end.timeIntervalSince(start) / 60).rounded())
            guard Self.believed.contains(minutes) else { continue }
            found[key, default: []].append((end, minutes))
        }
        runs = found.mapValues { $0.sorted { $0.end > $1.end }.map(\.minutes) }
    }

    /// What makes two runs the same thing: the recipe, the list, or a task's own words.
    private static func key(of subject: ObjectRecord, _ engine: ActionEngine) -> String? {
        let classes = engine.classes
        switch subject.classDef?.id {
        case classes[.cook]?.id:
            return engine.store.linkedObjects("recipe", of: subject).first.map { "\($0.id)" }
        case classes[.task]?.id:
            let words = subject.title.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return words.isEmpty ? nil : "task \(words)"
        case classes[.list]?.id: return "\(subject.id)"
        default: return nil
        }
    }

    static func usual(_ minutes: [Int]) -> Length? {
        guard minutes.count >= timesNeeded else { return nil }
        return Length(minutes: RoutineUsual.median(Array(minutes.prefix(latest))))
    }

    func length(ofTask task: ObjectRecord) -> Length? {
        Self.key(of: task, engine).flatMap { runs[$0] }.flatMap(Self.usual)
    }

    func length(ofRecipe recipe: ObjectRecord) -> Length? {
        runs["\(recipe.id)"].flatMap(Self.usual)
    }

    func shop() -> Length? {
        runs["\(Groceries.listID)"].flatMap(Self.usual)
    }

    /// A workout's length is from its first set to its last, as everywhere else in the app.
    func length(ofWorkout routine: ObjectRecord) -> Length? {
        let stats = TrainingStats(store: engine.store, classes: engine.classes)
        guard stats.timedWorkouts(of: routine) >= Self.timesNeeded,
              let minutes = stats.usualMinutes(of: routine) else { return nil }
        return Length(minutes: minutes)
    }

    static func length(of history: RoutineHistory) -> Length? {
        let timed = history.runs.reversed().map { Int(($0.end.timeIntervalSince($0.start) / 60).rounded()) }
            .filter(believed.contains)
        if let usual = usual(timed) {
            return usual
        }
        guard history.days.count >= timesNeeded, let set = history.stepMinutes else { return nil }
        return Length(minutes: set, isSetByHim: true)
    }
}
