import Foundation
import TesseraCore

/// The room job (Chart room R1 spec section 2): turns one free sentence into what it asks for and runs it. A sentence
/// about something new to keep track of makes it (`startTracking`), one about something he already keeps adds to it
/// (`logThing`), and one about the room itself changes the room (`patchRoom`). What it is sent: the sentence, the room's parts (kind,
/// place, props, bind; no object values), the kit generated from code, the class catalog (names, fields, kinds), what
/// he last touched within 30 s, and the look traits. While a place is picked, that place's parts come first. Everything
/// may go to Claude except the key (his Oct 27 rule). A plain rejection goes back once; a second is shown to him.
@MainActor
public enum RoomJob {
    /// The tools the job sends; no screen place offers them (they are not a place's call).
    public static let toolNames = ["patchRoom", "startTracking", "logThing", "changeKeeps"]
    /// The most entries one sentence may add ("two coffees, one at eight and one at ten").
    static let maxLogged = 10
    /// The most characters her answer in words may have: the room shows it on one short line and cuts a longer one.
    static let maxSaid = 80

    public enum Result: Sendable {
        case applied(OpRecord, PatchRoom.Output)
        /// A new kind, its room and its first entries, in one group: one Undo takes all of it back.
        case tracking(OpRecord, StartTracking.Output)
        /// Entries added to, or things changed in, a kind he already keeps; Undo takes them all back.
        case logged([OpRecord], [LogThing.Output])
        /// What a kind of his keeps was changed.
        case keeping(OpRecord, ChangeKeeps.Output)
        /// She answered in words and changed nothing.
        case said(String)
        /// Tess's words, an offer when the rules allow a nearest thing, or a part queued for the next install.
        case refused(RoomRefusal, queued: OpRecord?)
        /// The model gave nothing to do, or could not be reached.
        case noAnswer
    }

    static let instructions = """
    You are Tess, and he is talking to you in this app. He makes what matters to him real by saying it, one sentence \
    at a time. First decide which one thing he means:
    - Something new to keep track of, that none of his kinds under Classes keeps: call startTracking once. Every detail \
    he names gets its own field, of the kind that holds it: whether something was done or happened is a bool, how much, \
    how many or how long a number, a day a date. Then add only what the thing is no use without: anything paid or \
    bought needs its amount. Keep to two to four fields unless he names more. Something he does or has again and again \
    is entries; something that stays and changes is things, and what he does to it is a date field named Last and what \
    was done (Last watered). Put anything he already told you in first.
    - Something that happened to, or belongs in, a kind he already has: call logThing, once for each. \
    One he had or did is one: "another glass" is 1 of whatever that kind counts, so give that number too. \
    For a choice, give the one that is what he said, a slip of spelling included. When none is, give his own word and it \
    is added: never the nearest one, and never a word he didn't say.
    - What a kind he already has should keep about each one (note the size too, stop asking for the kind, \
    call cups mugs): call changeKeeps once, with all he asked for in that one call: what comes in under add and what \
    goes under out. Renaming a field is a rename, never one out and one in.
    - How the room looks or what it shows: call patchRoom once.
    - A question, or something you can't tell: call nothing and answer him as yourself, "I" for you and "you" for him, \
    in one sentence of at most \(maxSaid) characters with no full stop. He sees only that sentence, so it is the answer \
    itself: never what kind of message his was, what you are about to do or what you leave unchanged. If he asks how \
    to do something here, give him words he can say to you. Use his words, never ones like field, class or kind.
    Say only what you can see here. Of his things you see the names and nothing they hold, so never say what one holds, \
    is due or shows. You can't send reminders or do anything later by yourself, so say so when he asks for that.
    Six sorts of thing have a room of their own in the app, and only those: gym workouts (the Deck), \
    recipes and groceries (the Galley), tasks (the Bridge), plain notes (the Log) and daily routines (the Watch). \
    For one of these, make nothing and name its room, unless a kind he already has keeps it. Everything else is his to \
    keep, a hobby, a skill he works on or something he shares with people included, so make it even when a room sounds \
    close. Nothing is kept unless it is one of those six or stands under Classes: never tell him that something is \
    already kept when it isn't there.
    Money, body and health things (rent, headaches, what he weighs) are his to keep like anything else: name them \
    plainly, as he did, so the app can keep them private. For passwords, codes or other secrets, answer with exactly \
    this and nothing else: \(StartTracking.secretLine)
    For patchRoom, think in plain words about which places and parts it touches and what the kit allows. Use only the \
    kit and the look traits listed; name a part by its id; a colour is a role, never a hex. If the kit has no such part, still \
    call patchRoom with the part he named so it can be queued. Lines have no full stop at the end. Never write money.
    Every add gives the part a short id of your own (title, row, doors); set, remove and move name an id the room \
    already has, never a placeholder. Leave fields you do not use as empty strings and index as -1. say is a short \
    receipt such as "Plants, set", never a placeholder. A part's place must be one its kind allows; a title sits in the \
    title place. A stack or grid lists other parts, never itself. To show a count or a ranking of his things, bind the \
    part to their class.
    """

    /// The most names of a kind's things the model is sent.
    static let maxNames = 40

    /// The class catalog: his own classes by name, their fields and kinds, and the names of what is in them.
    static func classCatalog(_ store: ObjectStore) -> String {
        store.allClasses().filter { $0.systemKey == nil }.sorted { $0.name < $1.name }.map { classDef in
            let fields = TrackedKind.details(of: classDef).map { field in
                let more = field.kind == .choice ? ": " + field.enumOptions.joined(separator: " or ")
                    : field.unit.map { ", \($0)" } ?? ""
                return "\(field.key) (\(field.kind.rawValue)\(more))"
            }
            let line = "- \(classDef.name): " + fields.joined(separator: ", ")
            guard TrackedKind.shape(of: classDef) == .things else { return line + ". Entries" }
            // The names he can mean by "the fern". A private one reads as its label.
            let all = RoomPart(id: "names", kind: "list", place: "page", bind: classDef.name)
            let names = RoomBind(store: store, classes: [:]).rows(for: all).prefix(maxNames).map(\.title)
            return names.isEmpty ? line : line + ". He has " + names.joined(separator: ", ")
        }.joined(separator: "\n")
    }

    static func traits() -> String {
        var all = RoomPatchValidator.traitValues
        for (name, values) in RoomKit.roomTraits {
            all[name, default: []].formUnion(values)
        }
        return all.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.sorted().joined(separator: ", "))" }
            .joined(separator: "; ")
    }

    /// The room as the model reads it: parts only, the picked place's first.
    static func roomText(_ document: RoomDocument, picked: String?) -> String {
        let parts = document.parts.sorted { ($0.place == picked ? 0 : 1) < ($1.place == picked ? 0 : 1) }
        let lines = parts.map { part -> String in
            let props = RoomDocument.text(part.props)
            return "- \(part.id): \(part.kind) in \(part.place), props \(props)" +
                (part.bind.map { ", bind \($0)" } ?? "")
        }
        return "Room \(document.name), colour \(document.color), look \(RoomDocument.text(document.look)), "
            + "reach \(document.reach).\n" + (lines.isEmpty ? "No parts yet." : lines.joined(separator: "\n"))
    }

    public static func request(sentence: String, room: String, picked: String? = nil, lastTouched: [String] = [],
                               engine: ActionEngine, now: Date = .now,
                               calendar: Calendar = .current) -> BrainRequest
    {
        let book = RoomBook(store: engine.store, classes: engine.classes)
        let document = book.room(named: room).map(book.document(of:)) ?? RoomDocument(name: room)
        var context = [
            RoomKit.description,
            "Look traits: " + traits(),
            "Classes:\n" + classCatalog(engine.store),
            roomText(document, picked: picked),
        ]
        if let picked {
            context.append("He has picked the \(picked) place: change only that place.")
        }
        if !lastTouched.isEmpty {
            context.append("He last touched: " + lastTouched.joined(separator: ", "))
        }
        let day = now.formatted(Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day()
            .time(includingFractionalSeconds: false).timeSeparator(.colon))
        context.append("It is \(day)")
        context.append("He said: \(sentence)")
        let specs = toolNames.compactMap(TessTools.tool(named:)).compactMap { tool in
            (try? JSONSerialization.data(withJSONObject: tool.input.json)).map {
                ToolSpec(name: tool.name, description: tool.description, schema: $0, strict: true)
            }
        }
        return BrainRequest(system: [TextBlock(instructions)],
                            messages: [BrainMessage(.user, text: context.joined(separator: "\n\n"))],
                            tools: specs, toolChoice: .auto, maxTokens: 4096, effort: .low,
                            thinking: true, deadline: .seconds(45))
    }

    struct Call {
        let id: String
        let name: String
        let input: Data
    }

    struct Answer {
        var calls: [Call] = []
        var text = ""
        /// The whole assistant message, to replay.
        var raw: [Data] = []
    }

    /// One round: the calls the model made and what it said. A stream that broke gives no calls, so half an answer is
    /// never run.
    static func ask(_ brain: any Brain, _ request: BrainRequest) async -> Answer {
        var answer = Answer()
        do {
            for try await event in brain.stream(request) {
                switch event {
                case let .toolUse(id, name, input) where toolNames.contains(name):
                    answer.calls.append(Call(id: id, name: name, input: input))
                case let .text(text): answer.text += text
                case let .assistant(blocks): answer.raw = blocks
                case .failed: return Answer()
                default: break
                }
            }
        } catch {
            return Answer()
        }
        return answer
    }

    static func patch(from input: Data) -> RoomPatch? {
        guard let object = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any],
              let room = object["room"] as? String, let say = object["say"] as? String,
              let steps = try? (object["ops"] as? [[String: Any]] ?? []).map(TessTools.roomStep) else { return nil }
        return RoomPatch(room: room, say: say, ops: steps)
    }

    /// What one answer came to: done, or a line for the model to correct itself by.
    private enum Step {
        case done(Result)
        case retry(String, else: Result)
    }

    /// Runs a sentence: asks the model, does what it called, and on a plain rejection asks once more with the reason.
    public static func run(sentence: String, room: String, picked: String? = nil, lastTouched: [String] = [],
                           brain: any Brain, engine: ActionEngine, pending: Bool = true, now: Date = .now,
                           calendar: Calendar = .current) async -> Result
    {
        var request = request(sentence: sentence, room: room, picked: picked, lastTouched: lastTouched, engine: engine,
                              now: now, calendar: calendar)
        var last = Result.noAnswer
        for round in 0 ..< 2 {
            let answer = await ask(brain, request)
            // He stopped it while she was thinking: nothing is written, whatever came back.
            guard !Task.isCancelled else { return .noAnswer }
            guard let first = answer.calls.first else {
                let text = ShownLine.unstopped(answer.text, between: ", ")
                // Too long would be cut off part way through, so she says it once more, shorter.
                let isFalse = claimsWhatIsNotKept(text, in: engine.store)
                if round == 0, isFalse || text.count > maxSaid, !answer.raw.isEmpty {
                    last = isFalse ? .noAnswer : .said(text)
                    request.messages.append(BrainMessage(.assistant, answer.raw.map { .raw($0) }))
                    request.messages.append(BrainMessage(.user, text: isFalse ? notKept : tooLong))
                    continue
                }
                return text.isEmpty || isFalse ? last : .said(text)
            }
            let step: Step = switch first.name {
            case "startTracking": start(first, sentence: sentence, engine: engine, pending: pending)
            case "logThing": log(answer.calls.filter { $0.name == first.name }, sentence: sentence, engine: engine,
                                 pending: pending)
            case "changeKeeps": keep(answer.calls.filter { $0.name == first.name }, sentence: sentence, engine: engine,
                                    pending: pending)
            default: change(first, sentence: sentence, room: room, picked: picked, engine: engine, pending: pending)
            }
            switch step {
            case let .done(result): return result
            case let .retry(line, result):
                last = result
                request.messages.append(BrainMessage(.assistant, answer.raw.map { .raw($0) }))
                // Every call needs its answer, the ones that were not run too.
                request.messages.append(BrainMessage(.user, answer.calls.map {
                    .toolResult(id: $0.id, content: line, isError: true)
                }))
            }
        }
        return last
    }

    private static func change(_ call: Call, sentence: String, room: String, picked: String?, engine: ActionEngine,
                               pending: Bool) -> Step
    {
        guard var patch = patch(from: call.input) else { return .done(.noAnswer) }
        // The room he is in, whatever she called it: a slip in the name must never start another room.
        patch.room = room
        guard let outcome = try? RoomPatcher.apply(patch, sentence: sentence, picked: picked, engine: engine,
                                                   pending: pending) else { return .done(.noAnswer) }
        switch outcome {
        case let .applied(record, output): return .done(.applied(record, output))
        case let .refused(refusal, queued):
            // A rule with an offer, or a queued part, is Tess's answer. A plain rejection goes back once.
            let result = Result.refused(refusal, queued: queued)
            return refusal.offer != nil || refusal.queue != nil ? .done(result) : .retry(refusal.line, else: result)
        }
    }

    private static func start(_ call: Call, sentence: String, engine: ActionEngine,
                              pending: Bool) -> Step
    {
        attempt {
            let action = try TessTools.startTrackingAction(arguments(call), sentence: sentence)
            try RoomPatcher.settle(engine)
            let made = try engine.perform(action, by: .tess, pending: pending)
            return .tracking(made.record, made.output)
        }
    }

    static let tooLong = "That is too long to show. Say only the answer, in at most \(maxSaid) characters"
    static let notKept = "That isn't so: nothing under Classes keeps it, and you named no room that does. If he wants to "
        + "keep it, call startTracking. If not, answer without saying it is kept"

    /// "The app already keeps your books" when nothing here does. He would believe it and lose what he wanted kept, so
    /// it is checked, never shown: an "already kept" must name a kind he has or one of the app's rooms.
    static func claimsWhatIsNotKept(_ text: String, in store: ObjectStore) -> Bool {
        func words(_ text: String) -> Set<String> {
            Set(text.split { !$0.isLetter && !$0.isNumber }.map { TrackedKind.singular(String($0)) })
        }
        let said = words(text)
        let kept: Set<String> = ["keep", "kept", "keeping", "track", "tracked", "tracking", "have", "ha", "has"]
        guard said.contains("already"), !said.isDisjoint(with: kept) else { return false }
        let rooms = ["Deck", "Galley", "Bridge", "Log", "Watch", "Purse", "Lookout"]
        return !rooms.contains { text.contains("the \($0)") || text.contains("The \($0)") }
            && !TrackedKind.all(in: store).contains { words($0.name).isSubset(of: said) }
    }

    /// All she asked to change about one kind is one change, however many calls it came in. A second kind goes back.
    private static func keep(_ calls: [Call], sentence: String, engine: ActionEngine, pending: Bool) -> Step {
        attempt {
            let asked = try calls.map { try TessTools.changeKeepsAction(arguments($0), sentence: sentence) }
            guard var action = asked.first else { throw TessToolError("Say what to change") }
            for more in asked.dropFirst() {
                guard TrackedKind.singular(more.kind) == TrackedKind.singular(action.kind) else {
                    throw TessToolError("One kind at a time")
                }
                action.add += more.add.filter { new in
                    !action.add.contains { $0.name.caseInsensitiveCompare(new.name) == .orderedSame }
                }
                action.out += more.out
                action.back += more.back
                action.rename += more.rename
            }
            try RoomPatcher.settle(engine)
            let done = try engine.perform(action, by: .tess, pending: pending)
            return .keeping(done.record, done.output)
        }
    }

    /// All of a sentence's entries or none: one that doesn't fit takes back the ones before it.
    private static func log(_ calls: [Call], sentence: String, engine: ActionEngine, pending: Bool) -> Step {
        attempt {
            guard calls.count <= maxLogged else { throw TessToolError("That's more than \(maxLogged) at once") }
            let actions = try calls.map { try TessTools.logThingAction(arguments($0), sentence: sentence) }
            try RoomPatcher.settle(engine)
            var records: [OpRecord] = []
            var outputs: [LogThing.Output] = []
            do {
                for action in actions {
                    let made = try engine.perform(action, by: .tess, pending: pending)
                    records.append(made.record)
                    outputs.append(made.output)
                }
            } catch {
                for record in records.reversed() {
                    engine.undo(record)
                }
                throw error
            }
            return .logged(records, outputs)
        }
    }

    private static func arguments(_ call: Call) throws -> [String: Any] {
        guard let object = (try? JSONSerialization.jsonObject(with: call.input)) as? [String: Any] else {
            throw TessToolError("unreadable arguments")
        }
        return object
    }

    private static func attempt(_ work: () throws -> Result) -> Step {
        let line: String
        do {
            return try .done(work())
        } catch let error as TessToolError {
            line = error.description
        } catch let ActionError.invalidArguments(_, reason) {
            line = reason
        } catch {
            return .done(.noAnswer)
        }
        let refused = Result.refused(RoomRefusal(line: line, receipt: "Nothing changed"), queued: nil)
        // A secret refused is his answer. Sent back, she could leave out the part he asked for and never say so.
        return line == StartTracking.secretLine ? .done(refused) : .retry(line, else: refused)
    }
}
