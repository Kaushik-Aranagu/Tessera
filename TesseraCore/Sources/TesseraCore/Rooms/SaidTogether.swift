import Foundation

// "Note the size too, and I just had a large": one sentence, two things. Each stays a change of its own in the history,
// because a private one must be able to leave a copy without taking the other with it, and one Undo takes all of them
// back. What couldn't be done is said, never dropped.

/// The changes one sentence asked for, when they are of more than one sort.
@MainActor
public enum SaidTogether {
    public enum Change: Sendable {
        case start(StartTracking)
        case keep(ChangeKeeps)
        case log(LogThing)
        case room(RoomPatch)

        /// A room patch goes first because it settles what is drying; then what makes a kind, what changes one, and
        /// what is added to it ("note the size too, I had a large" needs the size to be there).
        var order: Int {
            switch self {
            case .room: 0
            case .start: 1
            case .keep: 2
            case .log: 3
            }
        }
    }

    public struct Outcome {
        /// What was done, in the order it was, for one Undo.
        public var records: [OpRecord] = []
        /// What was done, one line each ("Size, added").
        public var says: [String] = []
        /// How many things were added, said as one number when there is more than one.
        public var logged: [LogThing.Output] = []
        /// Why each of the rest wasn't.
        public var refused: [String] = []
        /// The room of the first kind it made, which opens; nil leaves him where he is.
        public var roomName: String?
    }

    /// The same changes with what was asked twice asked once: every change to what one kind keeps is one, and an entry
    /// already given with a new kind isn't added again.
    public static func tidy(_ changes: [Change]) -> [Change] {
        var out: [Change] = []
        for change in changes {
            if case let .keep(more) = change, let at = out.firstIndex(where: {
                if case let .keep(has) = $0 { isSame(has.kind, more.kind) } else { false }
            }), case var .keep(has) = out[at] {
                has.add += more.add.filter { new in !has.add.contains { isSame($0.name, new.name) } }
                has.out += more.out
                has.back += more.back
                has.rename += more.rename
                out[at] = .keep(has)
            } else {
                out.append(change)
            }
        }
        return out.filter { change in
            guard case let .log(entry) = change else { return true }
            return !out.contains { other in
                guard case let .start(made) = other, isSame(made.kind, entry.kind) else { return false }
                return made.first.contains { isSame($0.title, entry.thing) && plain($0.values) == plain(entry.values) }
            }
        }
    }

    /// Does each change that can be done; why each of the others wasn't is in `refused`.
    public static func run(_ changes: [Change], sentence: String, picked: String? = nil, engine: ActionEngine,
                           pending: Bool) throws -> Outcome
    {
        try RoomPatcher.settle(engine)
        let store = engine.store
        // Words about his rent must not stay in his coffee's history, nor take his coffee off Home.
        let isMixed = changes.contains { isPrivate($0, among: changes, in: store) }
        var out = Outcome()
        for change in changes.enumerated().sorted(by: { ($0.element.order, $0.offset) < ($1.element.order, $1.offset) })
            .map(\.element)
        {
            let said = isMixed && !isPrivate(change, among: changes, in: store) ? nil : sentence
            do {
                try perform(change, sentence: said, heard: sentence, picked: picked, engine: engine, pending: pending,
                            into: &out)
            } catch let ActionError.invalidArguments(_, reason) {
                out.refused.append(reason)
            } catch {
                out.refused.append("I couldn't do that one")
            }
        }
        return out
    }

    private static func perform(_ change: Change, sentence: String?, heard: String, picked: String?,
                                engine: ActionEngine, pending: Bool, into out: inout Outcome) throws
    {
        switch change {
        case var .start(action):
            action.sentence = sentence
            let done = try engine.perform(action, by: .tess, pending: pending)
            out.records.append(done.record)
            out.says.append(done.output.say)
            out.roomName = out.roomName ?? done.output.roomName
        case var .keep(action):
            action.sentence = sentence
            let done = try engine.perform(action, by: .tess, pending: pending)
            out.records.append(done.record)
            out.says.append(done.output.say)
        case var .log(action):
            // Never kept, only read: a new choice has to be a word of his.
            action.sentence = heard
            let done = try engine.perform(action, by: .tess, pending: pending)
            out.records.append(done.record)
            out.logged.append(done.output)
        case let .room(patch):
            switch try RoomPatcher.apply(patch, sentence: sentence ?? patch.say, picked: picked, engine: engine,
                                         pending: pending)
            {
            case let .refused(refusal, queued):
                // Her offer and the install queue need a line of their own, so he asks for the room by itself.
                queued.map { _ = engine.undo($0) }
                out.refused.append(refusal.line)
            case let .applied(record, output):
                guard !output.needsAllow else {
                    engine.undo(record)
                    out.refused.append("The room change needs your Allow, so ask for it by itself")
                    return
                }
                out.records.append(record)
                out.says.append(output.say)
            }
        }
    }

    /// Whether a change holds something private by what it is itself, never by what else he said with it.
    private static func isPrivate(_ change: Change, among all: [Change], in store: ObjectStore) -> Bool {
        switch change {
        case let .start(action):
            return [action.kind, action.title].contains { TrackedKind.isWalled($0, in: store) }
                || action.fields.contains { TrackedKind.isPrivate($0, in: store) }
        case let .keep(action):
            return TrackedKind.named(action.kind, in: store).map(PrivateKinds.holds) ?? false
                || action.add.contains { TrackedKind.isPrivate($0, in: store) }
                || action.rename.contains { TrackedKind.isWalled($0.name, in: store) }
        case let .log(action):
            return TrackedKind.named(action.kind, in: store).map(PrivateKinds.holds) ?? false
                || action.values.values.contains { TrackedKind.isWalled($0, in: store) }
                || all.contains { other in
                    guard case let .start(made) = other, isSame(made.kind, action.kind) else { return false }
                    return isPrivate(other, among: [], in: store)
                }
        case let .room(patch):
            return PrivateKinds.isPrivate(roomNamed: patch.room, in: store)
        }
    }

    private static func isSame(_ one: String, _ other: String) -> Bool {
        TrackedKind.singular(one) == TrackedKind.singular(other)
    }

    private static func plain(_ values: [String: String]) -> [String: String] {
        Dictionary(values.filter { !$0.value.isEmpty }.map { ($0.key.lowercased(), $0.value.lowercased()) },
                   uniquingKeysWith: { first, _ in first })
    }
}

public extension SaidTogether.Outcome {
    /// One line for all of it, whole in `limit` characters. What wasn't done always gets its words: the list of what
    /// was gives way first.
    func line(cant: [String] = [], limit: Int) -> String {
        var done = says.map(Self.short)
        if logged.count == 1 {
            done.append(Self.short(logged[0].say))
        } else if logged.count > 1 {
            done.append("\(logged.count) added")
        }
        let all = done.count < 2 ? done.first ?? "" : done.dropLast().joined(separator: ", ") + " and " + done[done.count - 1]
        let count = records.count == 1 ? "One thing done" : "\(records.count) things done"
        let rest = cant.map { "I can't \($0)" } + refused
        guard let first = rest.first else {
            return [all, count].first { $0.count <= limit } ?? count
        }
        // What wasn't done is always named, one of them when they don't all fit: he can't tell from "the rest".
        if rest.count > 1 {
            let named = rest.min { $0.count < $1.count } ?? first
            let each = rest.joined(separator: ", ")
            let some = "\(first), and \(rest.count - 1) more"
            return ["\(all), but not the rest: \(each)", "\(all), but \(each)", "\(all), but \(some)", "Done, but \(some)",
                    "\(rest.count) not done: \(named)", "\(all), but not the rest", "\(count), but not the rest"]
                .first { $0.count <= limit } ?? "Not all of it was done"
        }
        let why = first
        return ["\(all), but not the rest: \(why)", "\(all), but \(why)", "\(count), but not the rest: \(why)",
                "Done, but \(why)", "\(all), but not the rest", "\(count), but not the rest"]
            .first { $0.count <= limit } ?? "Not all of it was done"
    }

    /// "Size, added" beside another reads as a list, so it loses its comma: "Size added".
    private static func short(_ say: String) -> String {
        guard let comma = say.range(of: ", ") else { return say }
        return say.replacingCharacters(in: comma, with: " ")
    }
}
