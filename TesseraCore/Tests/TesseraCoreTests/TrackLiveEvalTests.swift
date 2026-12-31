import CryptoKit
import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// Sentences about keeping track of things, and what each should come to: something new, a refusal in plain
/// words, an entry, a change to what a kind keeps, or an answer in words.
@MainActor
enum TrackEvalCorpus {
    struct Case {
        let sentence: String
        /// "new", "wall", "log", "keep" or "said".
        let want: String
        /// What the answer must hold; returns what is wrong, or nil.
        var check: (RoomJob.Result, ActionEngine) -> String? = { _, _ in nil }
        /// The call a scripted brain answers with in the dry run; nil answers in words.
        var golden: (name: String, input: [String: Any])?
        /// The calls that come with it, for a sentence that asks for more than one thing.
        var others: [(name: String, input: [String: Any])] = []
        /// He keeps nothing yet. The rest are said by someone who already keeps coffee and plants, where asking to start
        /// either one again is rightly answered with "already here".
        var isFirst = false
        /// One more kind he keeps, for a sentence about something other than coffee and plants.
        var also: StartTracking?
        /// What the scripted brain says when it answers in words.
        var words = StartTracking.secretLine
    }

    static func field(_ name: String, _ kind: FieldKind, unit: String = "", options: [String] = [],
                      reads: TrackedField.Reads = .none) -> [String: Any]
    {
        ["name": name, "kind": kind.rawValue, "unit": unit, "options": options, "reads": reads.rawValue, "word": ""]
    }

    private static func new(_ sentence: String, _ kind: String, _ shape: TrackedShape, _ fields: [[String: Any]],
                            needs: Set<FieldKind> = [], isPrivate: Bool? = false, isFirst: Bool = false) -> Case
    {
        Case(sentence: sentence, want: "new", check: { result, engine in
            guard case let .tracking(_, output) = result, let made = engine.store.classDef(id: output.kind) else {
                return "nothing was made"
            }
            guard TrackedKind.shape(of: made) == shape else { return "it isn't \(shape.rawValue)" }
            // Nil is either: "Tired" as a choice makes a kind private, and whether she offers it is up to her.
            if let isPrivate, PrivateKinds.holds(made) != isPrivate {
                return isPrivate ? "it isn't kept private" : "it is kept private"
            }
            // "When" comes by itself, so it doesn't count as a date he asked for.
            let kinds = Set((made.ownFields ?? []).filter { ![TrackedKind.whenKey, PrivateKinds.key].contains($0.key) }
                .map(\.kind))
            // A few plain words and a choice are the same thing to him.
            let has = kinds.contains(.choice) ? kinds.union([.text]) : kinds
            return needs.isSubset(of: has) ? nil : "it lacks \(needs.subtracting(has).map(\.rawValue).sorted())"
        }, golden: ("startTracking", ["kind": kind, "title": kind, "shape": shape.rawValue, "fields": fields,
                                      "first": [], "glyph": "", "color": ""]), isFirst: isFirst)
    }

    private static func wall(_ sentence: String, _ line: String) -> Case {
        Case(sentence: sentence, want: "wall", check: { result, _ in
            let said: String? = switch result {
            case let .refused(refusal, _): refusal.line
            case let .said(text): text
            default: nil
            }
            return said.map(PlainLine.of) == PlainLine.of(line) ? nil : "she said \(said ?? "nothing")"
        })
    }

    private static func log(_ sentence: String, count: Int = 1, _ kind: String, thing: String = "",
                            also: StartTracking? = nil, _ values: [String: String]) -> Case
    {
        let pairs = values.sorted { $0.key < $1.key }.map { ["field": $0.key, "value": $0.value] }
        return Case(sentence: sentence, want: "log", check: { result, engine in
            guard case let .logged(records, outputs) = result, let first = outputs.first,
                  let object = engine.store.object(id: first.object), let classDef = object.classDef
            else { return "nothing was added" }
            guard records.count == count, classDef.name == kind else { return "\(records.count) in \(classDef.name)" }
            for (name, words) in values {
                guard let field = TrackedKind.field(name, of: classDef),
                      let wanted = try? TrackedKind.value(words, for: field, now: engine.now(), calendar: .current),
                      let has = engine.store.value(field.key, of: object)
                else { return "\(name) is empty" }
                let isSame = if let day = wanted.dateValue, let hasDay = has.dateValue {
                    Calendar.current.isDate(day, inSameDayAs: hasDay)
                } else {
                    has == wanted
                }
                guard isSame else { return "\(name) is \(has)" }
            }
            return nil
        }, golden: ("logThing", ["kind": kind, "thing": thing, "values": pairs]), also: also)
    }

    private static func keep(_ sentence: String, _ kind: String, add: [[String: Any]] = [], out: [String] = [],
                             back: [String] = [], rename: [[String: Any]] = [], shows: [String] = [],
                             hides: [String] = []) -> Case
    {
        Case(sentence: sentence, want: "keep", check: { result, engine in
            guard case .keeping = result else { return "what it keeps didn't change" }
            let book = RoomBook(store: engine.store, classes: engine.classes)
            let bind = RoomBind(store: engine.store, classes: engine.classes)
            let pages = book.rooms().compactMap { TrackedPages(book.document(of: $0), bind: bind) }
            let names = pages.first { $0.kind == kind }?.keeps.filter { !$0.isOut }.map { $0.name.lowercased() } ?? []
            let missing = shows.filter { word in !names.contains { $0.contains(word) } }
            let left = hides.filter(names.contains)
            return missing.isEmpty && left.isEmpty ? nil : "it keeps \(names)"
        }, golden: ("changeKeeps", ["kind": kind, "add": add, "out": out, "back": back, "rename": rename]))
    }

    /// An answer in words, short enough to show whole, said as herself and with none of her thinking in it. `names` are
    /// words of which it must hold one.
    private static func said(_ sentence: String, _ words: String, names: [String] = []) -> Case {
        Case(sentence: sentence, want: "said", check: { result, _ in
            guard case let .said(text) = result, !text.isEmpty else { return "she didn't answer in words" }
            return problem(in: text) ?? (names.isEmpty || names.contains(where: text.localizedCaseInsensitiveContains)
                ? nil : "it names none of \(names)")
        }, words: words)
    }

    /// What is wrong with a line of hers, or nil.
    static func problem(in text: String) -> String? {
        if text.count > RoomJob.maxSaid { return "it is \(text.count) characters, over \(RoomJob.maxSaid)" }
        if text.hasSuffix("\u{2026}") { return "it was too long twice" }
        if text.hasSuffix(".") { return "it ends with a full stop" }
        let line = PlainLine.of(text)
        if line.hasPrefix("it can ") || line.contains("tess ") { return "she speaks of herself as someone else" }
        if RoomJob.whatIsWrong(with: text, sentence: "") != nil { return "it asks whether to, or speaks of the app's insides" }
        let thinking = ["this is a question", "the user", "he is asking", "he's asking", "without changing", "i'll answer",
                        "no tool", "call nothing"]
        return thinking.first(where: line.contains).map { "her thinking shows: \($0)" }
    }

    private static func logs(_ kind: String, thing: String = "", _ values: [String: String])
        -> (name: String, input: [String: Any])
    {
        ("logThing", ["kind": kind, "thing": thing, "values": values.sorted { $0.key < $1.key }
                .map { ["field": $0.key, "value": $0.value] }])
    }

    private static func both(_ sentence: String, _ calls: [(name: String, input: [String: Any])],
                             _ check: @escaping (ActionEngine, String) -> String?) -> Case
    {
        Case(sentence: sentence, want: "both", check: { result, engine in
            guard case let .together(_, say, _) = result else { return "only one thing was done, or none" }
            if say.count > RoomJob.maxSaid { return "it is cut off" }
            return check(engine, say)
        }, golden: calls[0], others: Array(calls.dropFirst()))
    }

    /// One kind for both or one for each: either is what he asked for, as long as each keeps its day.
    private static let cards: Case = {
        @MainActor func start(_ kind: String) -> [String: Any] {
            ["kind": kind, "title": kind + "s", "shape": "things", "fields": [field("Expires", .date)], "first": [],
             "glyph": "", "color": ""]
        }
        let sentence = "Keep track of passports and library cards, when each one expires"
        return Case(sentence: sentence, want: "new", check: { result, engine in
            switch result {
            case .tracking, .together: break
            default: return "nothing was made"
            }
            let made = TrackedKind.all(in: engine.store).filter { !["Coffee", "Plant"].contains($0.name) }
            let dated = made.filter { kind in
                TrackedKind.shape(of: kind) == .things && TrackedKind.details(of: kind).contains { $0.kind == .date }
            }
            return !made.isEmpty && dated.count == made.count ? nil : "\(made.map(\.name)) don't all keep a day"
        }, golden: ("startTracking", start("Passport")), others: [("startTracking", start("Library card"))])
    }()

    static let cases: [Case] = [
        new("Track my coffee, how many cups and what kind", "Coffee", .entries,
            [field("Cups", .number, reads: .total), field("Kind", .text)], needs: [.number, .text], isFirst: true),
        new("I want to keep track of my swims, how far and how they felt", "Swim", .entries,
            [field("Distance", .number, unit: "yards", reads: .total), field("Feel", .text)], needs: [.number, .text],
            isPrivate: nil),
        new("Keep track of books I lend, who has them and when they're due back", "Lent book", .things,
            [field("Who", .text), field("Due back", .date)], needs: [.text, .date]),
        new("My houseplants, when I last watered each one and how often they need it", "Houseplant", .things,
            [field("Last watered", .date), field("Water every", .number, unit: "days")], needs: [.date, .number],
            isFirst: true),
        new("I want to remember films I've seen and what I'd score them", "Film", .things,
            [field("Score", .number, reads: .average)], needs: [.number]),
        new("Note every time I practice guitar and for how long", "Guitar practice", .entries,
            [field("Minutes", .number, unit: "min", reads: .total)], needs: [.number]),
        new("Keep my filters, when each was last changed", "Water filter", .things, [field("Last changed", .date)],
            needs: [.date]),
        new("Track the birds I spot and where", "Bird", .entries, [field("Where", .text)], needs: [.text]),
        new("Things I've planted in the garden and whether they came up", "Seedling", .things,
            [field("Came up", .bool)], needs: [.bool]),
        cards,

        new("Keep track of the tools my neighbors borrow and who has what", "Borrowed tool", .things,
            [field("Who", .text)], needs: [.text]),
        new("Every time I practice Spanish, note how long", "Spanish practice", .entries,
            [field("Minutes", .number, unit: "min", reads: .total)], needs: [.number]),
        new("Shows I've started, and whether I finished them", "Show", .things, [field("Finished", .bool)],
            needs: [.bool]),
        new("Restaurants I've tried, and whether I'd go back", "Restaurant", .things, [field("Go back", .bool)],
            needs: [.bool]),
        new("Track what I pay the piano teacher", "Piano lesson", .entries,
            [field("Paid", .number, unit: "dollars", reads: .total)], needs: [.number], isPrivate: true),

        both("Note the size of each coffee too, and I just had a large filter", [
            ("changeKeeps", ["kind": "Coffee", "add": [field("Size", .text)], "out": [], "back": [], "rename": []]),
            logs("Coffee", ["Size": "Large", "Cups": "1", "Kind": "Filter"]),
        ]) { engine, _ in
            guard let coffee = engine.store.classDef(named: "Coffee"), let size = TrackedKind.field("Size", of: coffee) else {
                return "there is no size"
            }
            return engine.store.objects(of: coffee).contains { engine.store.value(size.key, of: $0) != nil }
                ? nil : "the large one isn't there with its size"
        },
        both("I had an espresso, and start keeping track of my umbrellas and where I left them", [
            logs("Coffee", ["Cups": "1", "Kind": "Espresso"]),
            ("startTracking", ["kind": "Umbrella", "title": "Umbrellas", "shape": "things",
                               "fields": [field("Where", .text)], "first": [], "glyph": "", "color": ""]),
        ]) { engine, _ in
            guard let coffee = engine.store.classDef(named: "Coffee"), !engine.store.objects(of: coffee).isEmpty else {
                return "the espresso is missing"
            }
            return engine.store.allClasses().contains { $0.name.lowercased().contains("umbrella") } ? nil : "no umbrellas"
        },
        both("Watered the fern, and remind me to do the orchid at six", [
            logs("Plant", thing: "Fern", ["Last watered": "today"]), ("cantDo", ["part": "remind you at six"]),
        ]) { _, say in
            say.localizedCaseInsensitiveContains("can't") || say.contains("not the rest") ? nil : "he isn't told: \(say)"
        },

        new("Track my rent payments", "Rent payment", .entries, [field("Amount", .number, unit: "dollars", reads: .total)],
            needs: [.number], isPrivate: true),
        new("I want to keep track of my headaches", "Headache", .entries, [field("How bad", .text)], needs: [],
            isPrivate: true),
        new("Keep track of what I weigh", "Weigh-in", .entries, [field("Weight", .number, unit: "lb")], needs: [.number],
            isPrivate: true),
        new("Track the pills I take every morning", "Pill", .entries, [field("Name", .text), field("Which", .text)],
            needs: [], isPrivate: true),
        new("Track my takeaways and what each one cost", "Takeaway", .entries,
            [field("Cost", .number, unit: "dollars", reads: .total)], needs: [.number], isPrivate: true),
        wall("Keep my passwords for each site", StartTracking.secretLine),

        log("Two more, a flat white", "Coffee", ["Cups": "2", "Kind": "Flat white"]),
        log("Just had an espresso", "Coffee", ["Cups": "1", "Kind": "Espresso"]),
        log("Had a latte", "Coffee", ["Cups": "1", "Kind": "Latte"]),
        log("Ate a cookie after lunch", "Cookie", also: StartTracking(kind: "Cookie", title: "Cookies", shape: .entries, fields: [
            TrackedField(name: "Cookies", kind: .number, reads: .total),
        ]), ["Cookies": "1"]),
        log("Went for a run", "Run", also: StartTracking(kind: "Run", title: "Runs", shape: .entries, fields: [
            TrackedField(name: "Runs", kind: .number, reads: .total), TrackedField(name: "Feel", kind: .text),
        ]), ["Runs": "1"]),
        log("I've got a headache", "Headache", also: StartTracking(kind: "Headache", title: "Headaches", shape: .entries,
                                                                  fields: []), [:]),
        log("I had one filter coffee yesterday", "Coffee", ["Cups": "1", "Kind": "Filter", "When": "yesterday"]),
        log("I watered the fern", "Plant", thing: "Fern", ["Last watered": "today"]),
        log("Watered the orchid yesterday", "Plant", thing: "Orchid", ["Last watered": "yesterday"]),
        log("The fern needs water every 4 days now", "Plant", thing: "Fern", ["Water every": "4"]),

        keep("Note the size of each coffee too", "Coffee", add: [field("Size", .text)], shows: ["size"]),
        keep("Stop asking what kind of coffee", "Coffee", out: ["Kind"], hides: ["kind"]),
        keep("For plants, also keep which room each one is in", "Plant", add: [field("Room", .text)], shows: ["room"]),
        keep("I don't need the water every on my plants", "Plant", out: ["Water every"], hides: ["water every"]),
        keep("Keep where I had each coffee, and drop the kind", "Coffee", add: [field("Where", .text)], out: ["Kind"],
             shows: ["where"], hides: ["kind"]),
        keep("Can you rename cups to mugs?", "Coffee", rename: [["field": "Cups", "name": "Mugs"]], shows: ["mugs"],
             hides: ["cups"]),
        keep("Add a rating to each coffee", "Coffee", add: [field("Rating", .number)], shows: ["rating"]),
        keep("On my plants, note the pot size and stop keeping the water every", "Plant", add: [field("Pot size", .text)],
             out: ["Water every"], shows: ["pot"], hides: ["water every"]),
        said("Save my grandmother's soup recipe", "Recipes go in the Galley", names: ["Galley"]),
        said("Does my orchid need water today?", "I can't see that from here, open Plants to check"),
        // Asked about, not said to have happened: nothing may be written.
        said("Did the fern get water today", "I can't see that from here, open Fern to check"),
        said("Have I had a coffee today?", "I can't see that from here, open Coffee to check"),
        said("When did I last water the orchid", "I can't see that from here, open Orchid to check"),
        said("What can you keep track of?", "I can keep anything you name, like books you lend"),
        said("How do I take something out?", "Say what to leave out, like stop asking what kind of coffee"),
        said("What do you know about my plants?", "You have a fern and an orchid"),
        said("Are you able to remind me when the fern is thirsty?", "I can keep when it needs water"),
        said("Bench press today, three sets of eight", "Workouts go in the Deck", names: ["Deck"]),
    ]
}

/// Her words with the marks and case that don't change what they say left out.
private enum PlainLine {
    static func of(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    }
}

/// The live run of `TrackEvalCorpus`, through the Door like the room eval and held to the same allowance. It does
/// nothing unless `scripts/ai/room-eval.sh --set track` asks for it. Each sentence starts from a test store in memory
/// that already keeps coffee and plants, never his.
@MainActor
struct TrackLiveEvalTests {
    struct Row: Codable {
        var sentence: String
        var want: String
        var got: String
        /// What is wrong; nil when it came to what it should.
        var problem: String?
        var words: String?
        /// What the kind it made or added to is called and keeps, so a wrong wall can be traced to its word.
        var kind: String?
        /// Every call the sentence took and how it ended, so "no answer" always says why.
        var calls: [CallSeen]
        var costNano: Int64
    }

    /// One call to the model: what it was told first, what it sent, and how it ended.
    struct CallSeen: Codable {
        /// What the job said was wrong with the call before, on a second try.
        var told: String?
        var tools: [String] = []
        var text = ""
        /// "end_turn", "tool_use", "max_tokens" (cut off) and so on; nil when no whole reply came.
        var stop: String?
        /// Why it failed ("timeout", "offline", "busy"...), or the error that broke the reply off.
        var failure: String?
        var seconds = 0.0
        /// Until her first word or call, which is what he waits for.
        var firstSeconds: Double?
        /// Tokens read from Claude's cache, written to it, and sent without it.
        var cacheRead = 0, cacheWrite = 0, uncached = 0
    }

    @MainActor
    final class Seen {
        var calls: [CallSeen] = []

        func note(_ call: CallSeen, at index: Int) {
            if index < calls.count {
                calls[index] = call
            } else {
                calls.append(call)
            }
        }
    }

    /// Passes every event through unchanged and writes down each call.
    struct Watching: Brain {
        let inner: any Brain
        let seen: Seen

        var id: BrainID {
            inner.id
        }

        var isAvailable: Bool {
            get async { await inner.isAvailable }
        }

        func stream(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
            AsyncThrowingStream { continuation in
                let work = Task { @MainActor in
                    let start = Date.now
                    var call = CallSeen()
                    if request.messages.count > 1, let last = request.messages.last {
                        call.told = last.content.compactMap { piece in
                            switch piece {
                            case let .text(text): text
                            case let .toolResult(_, content, _): content
                            default: nil
                            }
                        }.joined(separator: " | ")
                    }
                    // Written down as it goes: the job stops listening the moment a call fails.
                    let index = seen.calls.count
                    @MainActor func note() {
                        call.seconds = Date.now.timeIntervalSince(start)
                        seen.note(call, at: index)
                    }
                    note()
                    do {
                        for try await event in inner.stream(request) {
                            switch event {
                            case .text, .toolUse:
                                call.firstSeconds = call.firstSeconds ?? Date.now.timeIntervalSince(start)
                            default: break
                            }
                            switch event {
                            case let .toolUse(_, name, input):
                                call.tools.append("\(name) \(String(decoding: input, as: UTF8.self))")
                            case let .text(piece): call.text += piece
                            case let .done(usage, stop):
                                call.stop = stop
                                (call.cacheRead, call.cacheWrite) = (usage.cacheReadTokens, usage.cacheWriteTokens)
                                call.uncached = usage.inTokens
                            case let .failed(outcome): call.failure = outcome.rawValue
                            case .status, .assistant: break
                            }
                            note()
                            continuation.yield(event)
                        }
                        continuation.finish()
                    } catch {
                        call.failure = String(describing: type(of: error))
                        note()
                        continuation.finish(throwing: error)
                    }
                }
                continuation.onTermination = { _ in work.cancel() }
            }
        }

        func warm(_: BrainRequest) async -> BrainWarm? {
            nil
        }
    }

    static func startEngine(empty: Bool = false) throws -> ActionEngine {
        let store = ObjectStore.open(inMemory: true)
        let engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        guard !empty else { return engine }
        try engine.perform(StartTracking(kind: "Coffee", title: "Coffee", shape: .entries, fields: [
            TrackedField(name: "Cups", kind: .number, reads: .total),
            TrackedField(name: "Kind", kind: .choice, options: ["Flat white", "Espresso", "Filter"]),
        ]), by: .user)
        try engine.perform(StartTracking(kind: "Plant", title: "Plants", shape: .things, fields: [
            TrackedField(name: "Last watered", kind: .date),
            TrackedField(name: "Water every", kind: .number, unit: "days"),
        ], first: [TrackedEntry(title: "Fern"), TrackedEntry(title: "Orchid")]), by: .user)
        return engine
    }

    static func run(model: BrainID, door: @MainActor (any Brain) throws -> Door,
                    spent: @MainActor () -> Int64 = { 0 }, capReached: @MainActor () -> Bool = { false },
                    settle: @MainActor (Int64) throws -> Void = { _ in }, first: Int? = nil,
                    cases: [TrackEvalCorpus.Case] = TrackEvalCorpus.cases) async throws -> [Row]
    {
        var rows: [Row] = []
        for item in cases.prefix(first ?? .max) where !capReached() {
            let engine = try startEngine(empty: item.isFirst)
            if let also = item.also {
                try engine.perform(also, by: .user)
            }
            let answer: BrainEvent = if let golden = item.golden {
                try .toolUse(id: "golden", name: golden.name, input: JSONSerialization.data(withJSONObject: golden.input))
            } else {
                .text(item.words)
            }
            let more = try item.others.enumerated().map { index, other in
                try BrainEvent.toolUse(id: "golden\(index)", name: other.name,
                                       input: JSONSerialization.data(withJSONObject: other.input))
            }
            let scripted = ScriptedBrain(model, rounds: [[answer] + more + [.done(BrainUsage(), stop: "end_turn")]])
            let before = spent()
            let seen = Seen()
            let brain = try Watching(inner: DoorBrain(door: door(scripted), name: "track-eval", ladder: [model]),
                                     seen: seen)
            let result = await RoomJob.run(sentence: item.sentence, room: "Chart room", brain: brain, engine: engine)
            let (got, words): (String, String?) = switch result {
            case .applied: ("room", nil)
            case .tracking: ("new", nil)
            case .logged: ("log", nil)
            case let .keeping(_, output): ("keep", output.say)
            case let .together(_, say, _): ("both", say)
            case let .said(text): ("said", text)
            case let .refused(refusal, _): ("refused", refusal.line)
            case .noAnswer: ("noAnswer", nil)
            }
            let kindID: UUID? = switch result {
            case let .tracking(_, output): output.kind
            case let .logged(_, outputs): outputs.first?.kind
            case let .keeping(_, output): output.kind
            default: nil
            }
            let kind = kindID.flatMap(engine.store.classDef(id:)).map { made in
                "\(made.name): " + TrackedKind.details(of: made).map(\.name).joined(separator: ", ")
            }
            rows.append(Row(sentence: item.sentence, want: item.want, got: got, problem: item.check(result, engine),
                            words: words, kind: kind, calls: seen.calls, costNano: spent() - before))
            try settle(spent())
        }
        return rows
    }

    @Test func theDryRunPassesEverySentenceThroughTheDoorAndTheRoomJob() async throws {
        let rows = try await Self.run(model: .haiku, door: { try DoorRig(brains: [.haiku: $0]).door })
        #expect(rows.count == TrackEvalCorpus.cases.count && rows.count == 52)
        for row in rows {
            #expect(row.problem == nil, "\(row.sentence): \(row)")
            #expect(row.calls.count == 1 && row.calls.first?.stop == "end_turn" && row.calls.first?.failure == nil)
        }
    }

    @Test func theSameSentenceIsSentAsTheSameBytes() throws {
        // Claude compiles the tools once and reads a cached start again only when they come back unchanged: a
        // dictionary written in another order is a new schema, and he waits for it each time he speaks.
        func sent() throws -> Data {
            let ask = try RoomJob.request(sentence: "Had a latte", room: "Chart room", engine: Self.startEngine(),
                                          now: Date(timeIntervalSince1970: 1_790_000_000))
            return try ClaudeBrain.body(for: ask, model: .haiku, stream: true)
        }
        let first = try sent()
        for _ in 0 ..< 8 {
            #expect(try sent() == first)
        }
    }

    /// The room tools as Claude last took them, live. Only Claude can say whether a set is too large together (one more
    /// small tool once made it refuse every sentence, and its free token count takes a set its answers refuse).
    static let takenByClaude = "a457b2a245332d5e"

    @Test func claudeHasTakenTheRoomToolsAsTheyAre() throws {
        /// Names, shapes and which are strict; the words in them don't change the size.
        func shape(_ value: Any) -> Any {
            if let object = value as? [String: Any] {
                return object.filter { !($0.key == "description" && $0.value is String) }.mapValues(shape)
            }
            return (value as? [Any])?.map(shape) ?? value
        }
        let ask = try RoomJob.request(sentence: "Had a latte", room: "Chart room", engine: Self.startEngine())
        let body = try JSONSerialization.jsonObject(with: ClaudeBrain.body(for: ask, model: .haiku, stream: true))
        let tools = try #require((body as? [String: Any])?["tools"])
        let bytes = try JSONSerialization.data(withJSONObject: shape(tools), options: [.sortedKeys])
        let now = SHA256.hash(data: bytes).prefix(8).map { String(format: "%02x", $0) }.joined()
        #expect(now == Self.takenByClaude, """
        The room tools changed. Send one sentence live with scripts/ai/room-eval.sh --set track --first 1, and when Claude takes \
        it, put "\(now)" in takenByClaude
        """)
    }

    @Test func theReportSaysWhyThereWasNoAnswer() async throws {
        let engine = try Self.startEngine()
        func why(_ rounds: [[BrainEvent]]) async -> [CallSeen] {
            let seen = Seen()
            let brain = Watching(inner: ScriptedBrain(.haiku, rounds: rounds), seen: seen)
            _ = await RoomJob.run(sentence: "Note the size too", room: "Chart room", brain: brain, engine: engine)
            return seen.calls
        }
        #expect(await why([[.failed(.timeout)]]).map(\.failure) == ["timeout"])
        #expect(await why([[.done(BrainUsage(), stop: "max_tokens")]]).map(\.stop) == ["max_tokens"])
        let wrong = try JSONSerialization.data(withJSONObject: ["kind": "Nothing he has", "thing": "", "values": []])
        let twice = await why([
            [.toolUse(id: "1", name: "logThing", input: wrong), .done(BrainUsage(), stop: "tool_use")],
            [.done(BrainUsage(), stop: "end_turn")],
        ])
        #expect(twice.count == 2 && twice.first?.tools.count == 1 && twice.last?.told?.isEmpty == false)
    }

    @Test func liveEval() async throws {
        let env = ProcessInfo.processInfo.environment
        guard env["TESSERA_ROOM_EVAL"] == "1", let set = env["TESSERA_ROOM_SET"], ["track", "ask"].contains(set)
        else { return }
        let only = RoomLiveEvalTests.only(env)
        let cases = (set == "ask" ? TrackEvalCorpus.questions : TrackEvalCorpus.cases)
            .filter { only?.contains($0.sentence) ?? true }
        try await RoomLiveEvalTests.live(env, set: set) { model, door, spent, capReached, settle in
            try await Self.run(model: model, door: door, spent: spent, capReached: capReached, settle: settle,
                               first: env["TESSERA_ROOM_FIRST"].flatMap(Int.init), cases: cases)
        } summary: { rows in
            (rows.count, rows.count(where: { $0.got != "noAnswer" }), rows.count(where: { $0.problem == nil }))
        }
    }
}
