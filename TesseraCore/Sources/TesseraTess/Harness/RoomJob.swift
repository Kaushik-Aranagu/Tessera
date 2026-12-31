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
    /// What she is asked to stay under, as she counts by feel; the second time shorter still.
    static let askedSaid = 70
    static let askedAgain = 60

    public enum Result: Sendable {
        case applied(OpRecord, PatchRoom.Output)
        /// A new kind, its room and its first entries, in one group: one Undo takes all of it back.
        case tracking(OpRecord, StartTracking.Output)
        /// Entries added to, or things changed in, a kind he already keeps; Undo takes them all back.
        case logged([OpRecord], [LogThing.Output])
        /// What a kind of his keeps was changed.
        case keeping(OpRecord, ChangeKeeps.Output)
        /// Several things of different sorts from one sentence, each a change of its own; Undo takes them all back.
        /// `say` names what wasn't done too, and `room` is a new kind's room, to open.
        case together([OpRecord], say: String, room: String?)
        /// She answered in words and changed nothing.
        case said(String)
        /// Tess's words, an offer when the rules allow a nearest thing, or a part queued for the next install.
        case refused(RoomRefusal, queued: OpRecord?)
        /// The model gave nothing to do, or could not be reached.
        case noAnswer
    }

    static let instructions = """
    You are Tess, and he is talking to you in this app. He makes what matters to him real by saying it, one sentence \
    at a time. Decide what he asks for. It is one of these, or more than one in the same sentence: then make every call \
    in this one answer, and for a part that none of them can do call cantDo beside them. Never leave a part out silently.
    - Something new to keep track of, that none of his kinds under Classes keeps: call startTracking, once for each. Every detail \
    he names gets its own field, of the kind that holds it: whether something was done or happened is a bool, how much, \
    how many or how long a number, a day a date. Then add only what the thing is no use without: anything paid or \
    bought needs its amount. Keep to two to four fields unless he names more. Something he does or has again and again \
    is entries; something that stays and changes is things, and what he does to it is a date field named Last and what \
    was done (Last watered). Put anything he already told you in first. \
    He may only name them and what to note, such as "Boats I've sailed, and who with": that is a clear request, so make it \
    at once. Never ask whether to: Undo takes it back.
    - Something that happened to, or belongs in, a kind he already has: call logThing, once for each. \
    One he had or did is one: "another glass" is 1 of whatever that kind counts, so give that number too. \
    Every value goes in with its words, never blank: a day a thing was done is today unless he says another. \
    For a choice, give the one that is what he said, a slip of spelling included. When none is, give his own word and it \
    is added: never the nearest one, and never a word he didn't say.
    - What a kind he already has should keep about each one (note the size too, stop asking for the kind, \
    call cups mugs): call changeKeeps, once for each kind, with all he asked for in that one call: what comes in under add and what \
    goes under out. Renaming a field is a rename, never one out and one in.
    - How the room looks or what it shows: call patchRoom once.
    - A question, or something you can't tell: call nothing and answer him as yourself, "I" for you and "you" for him, \
    in one sentence of at most \(askedSaid) characters with no full stop. He sees only that sentence, so it is the answer \
    itself: never what kind of message his was, what you are about to do or what you leave unchanged. If he asks how \
    to do something here, give him words he can say to you, such as: Say stop asking for the size. Never say field, class or kind, or how the \
    app works inside.
    Of his things you know the names and nothing they hold, so never say what one holds or when it's due. When he asks, \
    send him to its room: Open Boats to see that. You can't send reminders or do anything later by yourself, so say so when he asks for that.
    Six sorts of thing have a room of their own in the app, and only those: gym workouts (the Deck), \
    recipes and groceries (the Galley), tasks (the Bridge), plain notes (the Log) and daily routines (the Watch). \
    For one of these, make nothing and tell him to add it there himself (Open the Bridge to add that), unless a kind he \
    already has keeps it. You can't put anything there, so never sound as if you did. Everything else is his to \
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

    /// The room as the model reads it: parts only, the picked place's first.
    static func roomText(_ document: RoomDocument, picked: String?) -> String {
        let parts = document.parts.sorted { ($0.place == picked ? 0 : 1) < ($1.place == picked ? 0 : 1) }
        let lines = parts.map { part -> String in
            let props = RoomDocument.text(part.props)
            let place = RoomKit.unseen.contains(part.place) ? "\(part.place), where nothing shows" : part.place
            return "- \(part.id): \(part.kind) in \(place), props \(props)" +
                (part.bind.map { ", bind \($0)" } ?? "")
        }
        return "Room \(document.name), colour \(document.color), look \(RoomDocument.text(document.look)), "
            + "reach \(document.reach).\n" + (lines.isEmpty ? "No parts yet." : lines.joined(separator: "\n"))
    }

    /// How long he can go on from what he said last ("then the monstera, then the basil").
    static let goesOnFor: TimeInterval = 600

    /// The last sentence that changed this room, while it is fresh. A private room keeps no words, so it has none.
    /// The log is dated by the clock on the wall, never by the demo's.
    static func lastSaid(in room: String, engine: ActionEngine, now: Date = .now) -> String? {
        guard !PrivateKinds.isPrivate(roomNamed: room, in: engine.store),
              let last = RoomHistory.entries(of: room, engine: engine).first,
              (0 ... goesOnFor).contains(now.timeIntervalSince(last.at)), !last.note.isEmpty else { return nil }
        return ShownLine.unstopped(last.note)
    }

    public static func request(sentence: String, room: String, picked: String? = nil, lastTouched: [String] = [],
                               engine: ActionEngine, now: Date = .now,
                               calendar: Calendar = .current) -> BrainRequest
    {
        let book = RoomBook(store: engine.store, classes: engine.classes)
        let document = book.room(named: room).map(book.document(of:)) ?? RoomDocument(name: room)
        var context = [
            RoomKit.description,
            "Classes:\n" + classCatalog(engine.store),
            roomText(document, picked: picked),
        ]
        if let picked {
            context.append("He has picked the \(picked) place: change only that place.")
        }
        if let before = lastSaid(in: room, engine: engine) {
            context.append("Just before, he said: \(before). That is done; use it only when he goes on from it")
        }
        if !lastTouched.isEmpty {
            context.append("He last touched: " + lastTouched.joined(separator: ", "))
        }
        let day = now.formatted(Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day()
            .time(includingFractionalSeconds: false).timeSeparator(.colon))
        context.append("It is \(day)")
        context.append("He said: \(sentence)")
        // None is strict. Claude compiles strict tools into one grammar first, which made his first sentence of the day
        // take about 11 s, and refused every sentence when they were too large together. So nothing about a call's shape
        // is promised, and all of it is checked as it is read: `LooseInput`, `TessTools.roomSteps` and `part`.
        let specs = toolNames.compactMap(TessTools.tool(named:)).compactMap { tool in
            (try? JSONSerialization.data(withJSONObject: tool.input.json)).map {
                ToolSpec(name: tool.name, description: tool.description, schema: $0, strict: false)
            }
        }
        return BrainRequest(system: [TextBlock(instructions)],
                            messages: [BrainMessage(.user, text: context.joined(separator: "\n\n"))],
                            tools: specs + [cantDoSpec].compactMap(\.self), toolChoice: .auto, maxTokens: 4096, effort: .low,
                            // The tools come before the instructions, so one mark keeps both.
                            cacheAfter: [CacheMark(0, .oneHour)],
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
                case let .toolUse(id, name, input) where toolNames.contains(name) || name == cantDo:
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
              !say.allSatisfy(\.isWhitespace), let steps = try? TessTools.roomSteps(object["ops"]) else { return nil }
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
        // What the first answer asked for, when it was sent back, and why.
        var owed: (count: Int, line: String)?
        // The calls of a first answer that logged nothing when he said something happened.
        var held: [Call] = []
        // Her first answer said she can't do one part of a sentence with more than one, and it went back.
        var refusedPart = false
        // Her first answer was words alone, and he only asks: what she writes after that isn't what he wants.
        var askedInWords = false
        for round in 0 ..< 2 {
            var answer = await ask(brain, request)
            // He stopped it while she was thinking: nothing is written, whatever came back.
            guard !Task.isCancelled else { return .noAnswer }
            let text = ShownLine.unstopped(answer.text, between: ", ")
            let both = merged(answer.calls, after: held)
            answer.calls = both.calls
            guard !answer.calls.isEmpty else {
                // Too long would be cut off part way through, so she says it once more, shorter.
                let isFalse = claimsWhatIsNotKept(text, in: engine.store)
                if round == 0, !answer.raw.isEmpty,
                   let wrong = isFalse ? notKept : whatIsWrong(with: text, sentence: sentence)
                   ?? (saysItHappened(sentence) ? askToLogOrSay : nil)
                {
                    last = isFalse ? .noAnswer : .said(whole(text))
                    refusedPart = refusesPart(text, sentence: sentence)
                    askedInWords = onlyAsks(sentence)
                    request.messages.append(BrainMessage(.assistant, answer.raw.map { .raw($0) }))
                    request.messages.append(BrainMessage(.user, text: wrong))
                    continue
                }
                return text.isEmpty || isFalse ? last : .said(whole(text))
            }
            var asked = sorted(answer.calls, sentence: sentence, room: room, isLast: round > 0)
            if refusedPart || askedInWords {
                let isUnread = asked.changes.isEmpty && !asked.unread.isEmpty
                let kept = guarded(asked.changes, sentence: sentence)
                // Nothing he asked for is left, so her first answer stands.
                if kept.isEmpty, !asked.changes.isEmpty || isUnread, case .said = last { return last }
                asked.changes = kept
            }
            // Sent back, she may leave out the one that didn't fit: he is told that too.
            if let owed, asked.count < owed.count, asked.cant.isEmpty {
                asked.unread.append(owed.line)
            }
            let isUnlogged = asked.unread.isEmpty && !asked.isLogged && saysItHappened(sentence)
            if isUnlogged, round == 0 {
                held = answer.calls
                request.messages.append(BrainMessage(.assistant, answer.raw.map { .raw($0) }))
                request.messages.append(BrainMessage(.user, answer.calls.map {
                    .toolResult(id: $0.id, content: askToLog, isError: true)
                }))
                continue
            }
            if isUnlogged, !asked.changes.isEmpty {
                asked.unread.append(nothingLogged)
            }
            // She did the rest and no longer says what she can't: he is told, or he'd wait for it.
            if both.isShort || refusedPart && asked.cant.isEmpty && asked.unread.isEmpty && !asked.changes.isEmpty {
                asked.unread.append(leftOut)
            }
            let step: Step
            if asked.changes.isEmpty, asked.unread.isEmpty, !asked.cant.isEmpty {
                // Nothing to do beside it, so her words are the answer.
                let line = !text.isEmpty && text.count <= maxSaid && !claimsWhatIsNotKept(text, in: engine.store) ? text
                    : "I can't \(asked.cant[0])"
                step = .done(.said(isUnlogged ? andNothingLogged(line) : line))
            } else if asked.isOneSort {
                step = single(asked.changes, sentence: sentence, room: room, picked: picked, engine: engine,
                              pending: pending)
            } else if asked.count == 1, let line = asked.unread.first {
                step = attempt { throw TessToolError(line) }
            } else {
                step = together(asked, sentence: sentence, picked: picked, engine: engine, pending: pending,
                                isLast: round > 0)
            }
            switch step {
            case let .done(result): return result
            case let .retry(reason, result):
                var line = asked.isOneSort || asked.changes.isEmpty ? advice(reason, for: asked.changes, in: engine.store) : reason
                if !asked.wrong.isEmpty {
                    line += ". What couldn't be read: " + asked.wrong.joined(separator: "; ")
                }
                last = result
                if case let .refused(refusal, _) = result {
                    owed = (asked.count, refusal.line)
                }
                request.messages.append(BrainMessage(.assistant, answer.raw.map { .raw($0) }))
                // Every call needs its answer, the ones that were not run too.
                request.messages.append(BrainMessage(.user, answer.calls.map {
                    .toolResult(id: $0.id, content: line, isError: true)
                }))
            }
        }
        return last
    }

    /// One sort of thing: the change with its own words, screen and retry.
    private static func single(_ changes: [SaidTogether.Change], sentence: String, room: String, picked: String?,
                               engine: ActionEngine, pending: Bool) -> Step
    {
        switch changes[0] {
        case let .start(action): start(action, engine: engine, pending: pending)
        case let .keep(action): keep(action, engine: engine, pending: pending)
        case .log:
            log(changes.compactMap { if case let .log(action) = $0 { action } else { nil } }, engine: engine,
                pending: pending)
        case let .room(patch): change(patch, sentence: sentence, picked: picked, engine: engine, pending: pending)
        }
    }

    private static func change(_ patch: RoomPatch, sentence: String, picked: String?, engine: ActionEngine,
                               pending: Bool) -> Step
    {
        guard let outcome = try? RoomPatcher.apply(patch, sentence: sentence, picked: picked, engine: engine,
                                                   pending: pending) else { return .done(.noAnswer) }
        switch outcome {
        case let .applied(record, output): return .done(.applied(record, output))
        case let .refused(refusal, queued):
            // A rule with an offer, a queued part, or a room that is that way already is Tess's answer. A plain rejection goes back once.
            let result = Result.refused(refusal, queued: queued)
            return refusal.offer != nil || refusal.queue != nil || refusal.isSettled ? .done(result) : .retry(refusal.line, else: result)
        }
    }

    private static func start(_ action: StartTracking, engine: ActionEngine, pending: Bool) -> Step {
        attempt {
            try RoomPatcher.settle(engine)
            let made = try engine.perform(action, by: .tess, pending: pending)
            return .tracking(made.record, made.output)
        }
    }

    static let tooLong = "That is too long to show. Say only the answer, in at most \(askedAgain) characters"
    static let notKept = "That isn't so: nothing under Classes keeps it, and you named no room that does. If he wants to "
        + "keep it, call startTracking. If not, answer without saying it is kept"

    /// What to put right in an answer in words, once; said again the same way, it is shown.
    static func whatIsWrong(with text: String, sentence: String) -> String? {
        func words(_ text: String) -> Set<String> {
            Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
        }
        if text.count > maxSaid { return tooLong }
        let lowered = text.lowercased()
        if ["shall i ", "should i ", "do you want me to", "want me to ", "would you like me to"].contains(where: lowered.contains) {
            return "Don't ask whether to: if what he wants is clear enough to offer, make the call now, Undo takes it back. "
                + "Only if you can't tell what he wants, ask him that"
        }
        if lowered.contains(/\bthe (?!same |right |only |wrong |best )\w+ kind\b/) {
            return "He doesn't know the word kind for what he keeps. Say the same in his words, and shorter"
        }
        // One thing she can't do must not cost him the other.
        if refusesPart(text, sentence: sentence) {
            return "If any part of what he asked can be done, make that call now and call \(cantDo) for the rest. If no part "
                + "can, say what can't be done in his words, without the reason"
        }
        let inside = words(text).intersection(["field", "fields", "class", "classes"]).subtracting(words(sentence))
        return inside.isEmpty ? nil : "He doesn't know the word \(inside.sorted()[0]). Say the same in his words"
    }

    /// Whether she says no to a sentence that asks for more than one thing. A question asks for nothing to be done: "did I
    /// water the fern and the orchid" must never become a watering.
    static func refusesPart(_ text: String, sentence: String) -> Bool {
        let lowered = text.lowercased()
        return ["can't", "can\u{2019}t", "couldn't", "couldn\u{2019}t", "cannot"].contains(where: lowered.contains)
            && sentence.lowercased().contains(" and ") && !onlyAsks(sentence)
    }

    /// "The app keeps your books" when nothing here does. He would believe it and lose what he wanted kept, so it is
    /// checked, never shown: a line that says something is kept must name a kind he has or one of the app's rooms. What
    /// she could keep, or doesn't, claims nothing.
    static func claimsWhatIsNotKept(_ text: String, in store: ObjectStore) -> Bool {
        func words(_ text: String) -> [String] {
            text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        let said = words(text)
        let isClaim: Bool
        if said.contains("already") {
            isClaim = !Set(said).isDisjoint(with: ["keep", "keeps", "kept", "keeping", "track", "tracks", "tracked",
                                                   "tracking", "have", "has"])
        } else {
            let claims = !Set(said).isDisjoint(with: ["keeps", "kept", "tracks", "tracked"])
                || zip(said, said.dropFirst()).contains { ["i", "we", "you"].contains($0) && ["keep", "track"].contains($1) }
            let open: Set<String> = ["can", "could", "will", "would", "if", "once", "when", "not", "nothing", "never", "yet",
                                     "don", "doesn", "isn", "aren", "anything", "whatever", "what", "everything", "private"]
            isClaim = claims && open.isDisjoint(with: said)
        }
        guard isClaim else { return false }
        let rooms = ["Deck", "Galley", "Bridge", "Log", "Watch", "Purse", "Lookout"]
        let names = Set(said.map(TrackedKind.singular))
        return !rooms.contains { text.contains("the \($0)") || text.contains("The \($0)") }
            && !TrackedKind.all(in: store).contains { Set(words($0.name).map(TrackedKind.singular)).isSubset(of: names) }
    }

    /// The part of a sentence none of the other calls can do. Only this job knows it, so it isn't one of Tess's tools.
    static let cantDo = "cantDo"
    private static var cantDoSpec: ToolSpec? {
        let input = TessSchema.object([
            ("part", .string("What you can't do, as words after I can't, to him: remind you at four")),
        ])
        return (try? JSONSerialization.data(withJSONObject: input.json)).map {
            ToolSpec(name: cantDo, description: "Tell him one part of his sentence can't be done here, next to the calls "
                + "that do the rest. Only for something he asked for that no other call can do", schema: $0, strict: false)
        }
    }

    /// The most characters what she can't do may have, so "2 not done: I can't" fits before it.
    static let maxPart = 60

    /// The words after "I can't": what she sent, when it is one short line, or plain words when it is missing or odd.
    static func part(from input: Data) -> String {
        let object = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any]
        var words = (object?["part"] as? String ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))
        for start in ["I can't ", "I can\u{2019}t ", "can't ", "can\u{2019}t "] where words.lowercased().hasPrefix(start.lowercased()) {
            words = String(words.dropFirst(start.count))
            break
        }
        words = withoutReason(words)
        if words.count > maxPart, let comma = words.firstIndex(of: ",") {
            words = String(words[..<comma])
        }
        return words.isEmpty || words.count > maxPart ? "do all of that" : words
    }

    static let unreadOne = "I couldn't work out part of that"
    static let unreadRoom = "I couldn't work out that room change"

    /// What a call asks for, or the line that says why it can't be read.
    private static func change(from call: Call, sentence: String, room: String) throws -> SaidTogether.Change {
        switch call.name {
        case "startTracking": return try .start(TessTools.startTrackingAction(arguments(call), sentence: sentence))
        case "changeKeeps": return try .keep(TessTools.changeKeepsAction(arguments(call), sentence: sentence))
        case "logThing": return try .log(TessTools.logThingAction(arguments(call), sentence: sentence))
        default:
            guard var patch = patch(from: call.input) else { throw TessToolError(unreadRoom) }
            // The room he is in, whatever she called it: a slip in the name must never start another room.
            patch.room = room
            return .room(patch)
        }
    }

    /// More than one sort of thing in one sentence: all of them, under one Undo. The first time, one that doesn't fit
    /// sends all of them back; the second time the rest are done, and the line says which one wasn't and why.
    private static func together(_ sorted: Sorted, sentence: String, picked: String?, engine: ActionEngine,
                                 pending: Bool, isLast: Bool) -> Step
    {
        let logs = sorted.changes.count { if case .log = $0 { true } else { false } }
        guard logs <= maxLogged else {
            let line = "That's more than \(maxLogged) at once"
            return .done(.refused(RoomRefusal(line: line, receipt: "Nothing changed"), queued: nil))
        }
        // A secret is never sent back to be left out: he is told.
        let canRetry = !isLast && !sorted.unread.contains(StartTracking.secretLine)
        guard var outcome = try? SaidTogether.run(sorted.changes, sentence: sentence, picked: picked, engine: engine,
                                                  pending: pending) else { return .done(.noAnswer) }
        outcome.refused += sorted.unread
        let line = outcome.refused.first ?? sorted.cant.first.map { "I can't \($0)" } ?? "Nothing changed"
        let refused = Result.refused(RoomRefusal(line: line, receipt: "Nothing changed"), queued: nil)
        if canRetry, !outcome.refused.isEmpty, !outcome.refused.contains(StartTracking.secretLine) {
            for record in outcome.records.reversed() {
                engine.undo(record)
            }
            let why = outcome.refused.map { advice($0, for: sorted.changes, in: engine.store) }.joined(separator: ". ")
            return .retry("Nothing was done yet, because: " + why + ". Send every call "
                + "again with that put right. If one can't be, leave it out and call \(cantDo) for it", else: refused)
        }
        guard !outcome.records.isEmpty else { return .done(refused) }
        let say = outcome.line(cant: sorted.cant, limit: maxSaid)
        return .done(.together(outcome.records, say: say, room: outcome.roomName))
    }

    /// What she is told when a call doesn't fit: the line he would see, and what to send instead when the line alone
    /// doesn't say. An empty change was once sent twice because "take out" never said where its name goes.
    static func advice(_ line: String, for changes: [SaidTogether.Change], in store: ObjectStore) -> String {
        if StartTracking.isNameTaken(line) {
            return line + ". He doesn't keep this yet, so call startTracking again with a kind named in his words that says "
                + "which one it is, like Index card where Index is taken"
        }
        if line == unreadRoom {
            return "That room change couldn't be read, so nothing changed. Send patchRoom again with room, say and ops, "
                + "where each of ops has an op and what it changes, all as text"
        }
        if LogThing.isNothingGiven(line) {
            let kinds = changes.compactMap { change -> String? in
                guard case let .log(action) = change, let classDef = TrackedKind.named(action.kind, in: store) else { return nil }
                return "\(classDef.name) keeps " + TrackedKind.details(of: classDef).map { "\"\($0.name)\"" }
                    .joined(separator: ", ")
            }
            return "Nothing was kept, because values came without words in them. " + kinds.joined(separator: ". ")
                + ". Send the call again with a field and a value for each thing he said: one he had is 1, a day it was "
                + "done is today unless he said another. If he said nothing more than that it happened, send it as it was"
        }
        guard line == ChangeKeeps.emptyLine else { return line }
        let kinds = changes.compactMap { change -> String? in
            guard case let .keep(action) = change, let classDef = TrackedKind.named(action.kind, in: store) else { return nil }
            return "\(classDef.name) keeps " + TrackedKind.details(of: classDef).map { "\"\($0.name)\"" }
                .joined(separator: ", ")
        }
        return "That call was empty: add, out, back and rename held nothing. " + kinds.joined(separator: ". ")
            + ". To stop keeping one, put its name from that list in out. To keep a new one, put it in add"
    }

    /// The calls of one answer, sorted out: what to do, what she says she can't, and what couldn't be read.
    private struct Sorted {
        var changes: [SaidTogether.Change] = []
        var cant: [String] = []
        var unread: [String] = []
        /// What is wrong with the shape of those, for her.
        var wrong: [String] = []

        /// How many things he asked for.
        var count: Int {
            changes.count + cant.count + unread.count
        }

        /// Something that happened is in it: an entry, or a new kind's first.
        var isLogged: Bool {
            changes.contains {
                switch $0 {
                case .log: true
                case let .start(action): !action.first.isEmpty
                default: false
                }
            }
        }

        /// One sort only goes its own way, with its own words.
        var isOneSort: Bool {
            guard cant.isEmpty, unread.isEmpty, let first = changes.first else { return false }
            if case .log = first {
                return changes.allSatisfy { if case .log = $0 { true } else { false } }
            }
            return changes.count == 1
        }
    }

    private static func sorted(_ calls: [Call], sentence: String, room: String, isLast: Bool) -> Sorted {
        var out = Sorted()
        for call in calls {
            if call.name == cantDo {
                out.cant.append(part(from: call.input))
                continue
            }
            do {
                var change = try change(from: call, sentence: sentence, room: room)
                if case var .log(action) = change {
                    action.isLastTry = isLast
                    change = .log(action)
                }
                out.changes.append(change)
            } catch let error as TessToolError where error.description == unreadRoom {
                out.unread.append(unreadRoom)
            } catch let error as TessToolError {
                // What is wrong with its shape is for her; he reads that it couldn't be done.
                out.unread.append(unreadOne)
                out.wrong.append("\(call.name): \(error.description)")
            } catch {
                out.unread.append(unreadOne)
            }
        }
        out.changes = SaidTogether.tidy(out.changes)
        return out
    }

    /// All she asked to change about one kind is one change, however many calls it came in (`SaidTogether.tidy`).
    private static func keep(_ action: ChangeKeeps, engine: ActionEngine, pending: Bool) -> Step {
        attempt {
            try RoomPatcher.settle(engine)
            let done = try engine.perform(action, by: .tess, pending: pending)
            return .keeping(done.record, done.output)
        }
    }

    /// All of a sentence's entries or none: one that doesn't fit takes back the ones before it.
    private static func log(_ actions: [LogThing], engine: ActionEngine, pending: Bool) -> Step {
        attempt {
            guard actions.count <= maxLogged else { throw TessToolError("That's more than \(maxLogged) at once") }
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
