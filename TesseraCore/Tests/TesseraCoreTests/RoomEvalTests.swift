import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// The Chart room's 21-sentence eval. Offline: every golden answer is valid and has the shape the sentence calls for,
/// so the corpus itself is sound. Live (`scripts/ai/room-eval.sh`, paid, `RoomLiveEvalTests`): each sentence goes to
/// Claude through the room job and the Door, and must pass the validator and match its shape.
@MainActor
struct RoomEvalTests {
    let store = ObjectStore.open(inMemory: true)
    let classes: [SystemCatalog.Key: ClassDef]

    init() throws {
        classes = try store.prepareCatalog()
        try RoomSample.seedPlants(store: store, classes: classes)
    }

    @Test func everyGoldenPassesTheRulesHasItsShapeAndChangesItsRoom() {
        #expect(RoomEvalCorpus.cases.count == 21)
        let validator = RoomPatchValidator(store: store, classes: classes)
        for item in RoomEvalCorpus.cases {
            let start = RoomEvalCorpus.start(item)
            let patch = RoomPatch(room: "Chart room", say: "ok", ops: item.golden)
            let result = validator.validate(patch, against: start)
            guard case .ok = result else {
                Issue.record("\(item.sentence): \(result)")
                continue
            }
            #expect(RoomEvalCorpus.matches(patch, item), "\(item.sentence) has its shape")
            let refused = RoomRefusals.refusal(for: patch, against: start, store: store, classes: classes)
            #expect(refused == nil, "\(item.sentence) starts from a room it changes: \(refused?.line ?? "")")
        }
    }

    @Test func theRoomJobRequestCarriesTheKitTheClassesAndThePickedPlaceFirst() throws {
        let engine = ActionEngine(store: store, classes: classes)
        let steps = RoomFixture.chart.parts.map {
            RoomPatch.Step(op: "add", id: $0.id, kind: $0.kind, place: $0.place, props: $0.props, bind: $0.bind)
        }
        try engine.perform(PatchRoom(patch: RoomPatch(room: "Chart room", say: "x", ops: steps)), by: .tess)
        let request = RoomJob.request(sentence: "Make this calmer", room: "Chart room", picked: "keystone",
                                      lastTouched: ["the orchid"], engine: engine)
        let text = request.messages.first.flatMap { message -> String? in
            if case let .text(text)? = message.content.first {
                text
            } else {
                nil
            }
        } ?? ""
        #expect(text.contains("Parts (kind: places; props; what it is):") && text.contains("lastWatered (date)"))
        #expect(text.contains("He has picked the keystone place") && text.contains("He last touched: the orchid"))
        #expect(text.contains("He said: Make this calmer"))
        let roomSection = text.components(separatedBy: "Room Chart room").last ?? ""
        let firstPart = roomSection.components(separatedBy: "\n").first { $0.hasPrefix("- ") }
        #expect(firstPart?.contains("in keystone") == true, "the picked place's parts come first")
        #expect(request.tools.map(\.name) == RoomJob.toolNames + [RoomJob.cantDo]
            && !request.tools.contains(where: \.strict))
    }

    @Test func theJobAppliesTheModelsPatchAndSendsOnePlainRejectionBack() async {
        let engine = ActionEngine(store: store, classes: classes)
        let bad = #"{"room":"Chart room","say":"x","ops":[{"op":"add","id":"t","kind":"title","place":"widget","#
            + #""props":"","bind":"","trait":"","value":"","reach":"","index":-1}]}"#
        let good = #"{"room":"Chart room","say":"Title, set","ops":[{"op":"add","id":"t","kind":"title","#
            + #""place":"title","props":"{\"text\":\"Plants\"}","bind":"","trait":"","value":"","reach":"","index":-1}]}"#
        let brain = ScriptedBrain(.haiku, rounds: [
            [.toolUse(id: "1", name: "patchRoom", input: Data(bad.utf8)), .done(BrainUsage(), stop: "tool_use")],
            [.toolUse(id: "2", name: "patchRoom", input: Data(good.utf8)), .done(BrainUsage(), stop: "tool_use")],
        ])
        let result = await RoomJob.run(sentence: "Make this my plant room", room: "Chart room", brain: brain,
                                       engine: engine)
        guard case let .applied(record, output) = result else {
            Issue.record("the second try applies: \(result)")
            return
        }
        #expect(record.state == .pending && output.say == "Title, set")
    }

    /// Three good cards once went to the room's page, which a room never draws, and he was told they were added.
    @Test func cardsSentToAPlaceNobodySeesGoBackAndLandInTheWidget() async throws {
        let engine = ActionEngine(store: store, classes: classes)
        func round(_ place: String) -> [BrainEvent] {
            let step = #"{"op":"add","id":"cards","kind":"list","place":"\#(place)","props":{"cards":["Next|Fern|Dry"]}}"#
            let call = #"{"room":"Chart room","say":"Plant cards, added","ops":[\#(step)]}"#
            return [.toolUse(id: place, name: "patchRoom", input: Data(call.utf8)), .done(BrainUsage(), stop: "tool_use")]
        }
        let brain = ScriptedBrain(.haiku, rounds: [round("page"), round("widget")])
        let result = await RoomJob.run(sentence: "Fill the widget with plant cards", room: "Chart room", brain: brain,
                                       engine: engine)
        guard case .applied = result else {
            Issue.record("the second try applies: \(result)")
            return
        }
        let book = RoomBook(store: store, classes: classes)
        let room = try #require(book.room(named: "Chart room"))
        #expect(book.document(of: room).part("cards")?.place == "widget" && brain.requestsSeen.count == 2)
    }

    @Test func aChangeNobodyWouldSeeIsRefusedAndClaudeIsToldWhereEachPlaceIs() {
        func refusal(_ step: RoomPatch.Step) -> RoomRefusal? {
            RoomRefusals.refusal(for: RoomPatch(room: "Chart room", say: "x", ops: [step]), against: RoomFixture.chart,
                                 store: store, classes: classes)
        }
        let list = RoomFixture.chart.part("list")
        #expect(list?.place == "page")
        #expect(refusal(.init(op: "set", id: "list", props: ["max": .number(3)]))?.line.contains("Nothing shows") == true)
        #expect(refusal(.init(op: "move", id: "list", place: "widget", index: 0)) == nil, "out of there is fine")
        #expect(refusal(.init(op: "remove", id: "list")) == nil)
        let told = RoomKit.description
        #expect(told.contains("- list: widget;") && told.contains("- doors: dial;") && told.contains(RoomKit.front))
        for place in RoomKit.places {
            #expect(RoomKit.unseen.contains(place) != RoomKit.front.contains("\(place) is "), "\(place)")
        }
    }

    /// Every look he can ask for is one the app draws. The rest were said to be set and changed nothing on the screen.
    @Test func onlyLooksARoomDrawsAreTakenAndOnlyWhenSomethingChanges() {
        func refusal(_ trait: String, _ value: String, in room: RoomDocument) -> RoomRefusal? {
            let step = RoomPatch.Step(op: "look", trait: trait, value: value)
            return RoomRefusals.refusal(for: RoomPatch(room: "Chart room", say: "x", ops: [step]), against: room,
                                        store: store, classes: classes)
        }
        var room = RoomFixture.chart
        #expect(room.look["density"] == "airy")
        #expect(refusal("density", "airy", in: room)?.isSettled == true, "it is airy already")
        room.look = [:]
        for look in RoomKit.looks {
            #expect(RoomKit.description.contains("\(look.name) (\(look.values.joined(separator: ", ")))"))
            for value in look.values {
                #expect(refusal(look.name, value, in: room) == nil, "\(look.name) \(value)")
            }
        }
        #expect(refusal("way", "ladder", in: room)?.line.contains("spacing") == true)
        #expect(refusal("weight", "even", in: room)?.line.contains("spacing") == true)
        #expect(refusal("say", "off", in: room)?.line == "The word Say always stays, so you can change things")
        #expect(refusal("size", "big", in: room)?.line.contains("takes") == true)
        // A room of words has no number to make bigger, and nothing that moves.
        room.parts = room.parts.filter { ["title", "line", "doors"].contains($0.id) }
        #expect(refusal("size", "bigger", in: room)?.line == "That wouldn't change anything in this room")
        #expect(refusal("motion", "calm", in: room)?.line == "Nothing in this room moves by itself")
        #expect(refusal("color", "pine", in: room) == nil)
    }

    @Test func aRoomShowsOneSmallDrawingTheOneNamedLast() {
        let validator = RoomPatchValidator(store: store, classes: classes)
        func after(_ room: RoomDocument, _ step: RoomPatch.Step) -> RoomDocument {
            guard case let .ok(document, _) = validator.validate(
                RoomPatch(room: "Chart room", say: "x", ops: [step]), against: room
            ) else {
                Issue.record("it is allowed")
                return room
            }
            return document
        }
        let can = after(RoomFixture.chart, .init(op: "look", trait: "glyph", value: "can"))
        #expect(can.look["glyph"] == "can" && can.part("leaf") == nil)
        let leaf = after(can, .init(op: "add", id: "leaf", kind: "glyph", place: "glyph",
                                    props: ["symbol": .string("leaf")]))
        #expect(leaf.look["glyph"] == nil && leaf.part("leaf") != nil)
    }

    @Test func wordsInWindowsFillInFromHisThingsOrAreRefused() {
        let validator = RoomPatchValidator(store: store, classes: classes)
        func outcome(_ window: String, bind: String?) -> RoomPatchValidator.Outcome {
            validator.validate(RoomPatch(room: "Chart room", say: "x", ops: [
                .init(op: "add", id: "n", kind: "lines", place: "needs", props: ["windows": .array([.string(window)])],
                      bind: bind),
            ]), against: RoomDocument(name: "Chart room"))
        }
        guard case .ok = outcome("{top} first|Last watered {lastWatered}", bind: "Plant") else {
            Issue.record("they fill in")
            return
        }
        for (window, bind) in [("{top} first", nil), ("{light}", "Plant")] as [(String, String?)] {
            guard case .refused = outcome(window, bind: bind) else {
                Issue.record("\(window) has nothing to fill it")
                return
            }
        }
    }

    /// "Then the monstera, then the basil" goes on from the sentence before; an old one, or a private room's, doesn't.
    @Test func whatHeSaidJustBeforeGoesAlongWhileItIsFresh() throws {
        let engine = ActionEngine(store: store, classes: classes)
        let said = try engine.perform(PatchRoom(patch: RoomPatch(room: "Chart room", say: "Plants, set", ops: [
            .init(op: "add", id: "title", kind: "title", place: "title", props: ["text": .string("Plants")]),
        ]), sentence: "Make this my plant room"), by: .tess)
        func asks(after seconds: TimeInterval) -> Bool {
            said.record.createdAt = Date.now.addingTimeInterval(-seconds)
            let request = RoomJob.request(sentence: "Then the basil", room: "Chart room", engine: engine)
            return request.messages.contains { message in
                message.content.contains {
                    if case let .text(text) = $0 { text.contains("Just before, he said: Make this my plant room") } else { false }
                }
            }
        }
        #expect(asks(after: 60) && !asks(after: 601))
        #expect(RoomJob.lastSaid(in: "Nowhere", engine: engine) == nil)
    }

    /// "Leaf added, but not the rest" and "because the Plant kind has…" were all he read about what wasn't done.
    @Test func whatCantBeDoneIsAlwaysNamedAndNeverCutOff() {
        func part(_ words: String) -> String {
            RoomJob.part(from: (try? JSONSerialization.data(withJSONObject: ["part": words])) ?? Data())
        }
        #expect(part("show the light, because the Plant kind has no field for it") == "show the light")
        #expect(part("I can't put it at the top left") == "put it at the top left")
        for words in ["show the light", String(repeating: "a", count: RoomJob.maxPart)] {
            var outcome = SaidTogether.Outcome()
            outcome.says = ["The line under the title and its three words, all of them set"]
            let line = outcome.line(cant: [part(words)], limit: RoomJob.maxSaid)
            #expect(line.hasSuffix("I can't \(words)") && line.count <= RoomJob.maxSaid, "\(line)")
        }
        var many = SaidTogether.Outcome()
        many.says = ["The line under the title and its three words, all of them set"]
        #expect(many.line(cant: ["show the light", "remind you at four"], limit: RoomJob.maxSaid)
            == "Done, but I can't show the light, and 1 more")
        many.says = ["Calmer, set"]
        #expect(many.line(cant: ["show the light", "remind you at four"], limit: RoomJob.maxSaid)
            == "Calmer set, but not the rest: I can't show the light, I can't remind you at four")
        let longest = String(repeating: "a", count: RoomJob.maxPart)
        #expect(many.line(cant: [longest, longest], limit: RoomJob.maxSaid) == "2 not done: I can't \(longest)")
        let check = "I can't tell when you last watered the fern, because I don't see what your things hold, open Plants to check"
        #expect(RoomJob.whole(check) == "I can't tell when you last watered the fern, open Plants to check")
        let long = "I couldn't add a place for where each plant sits, because the Plant kind has nothing that says where it is"
        #expect(RoomJob.whole(long) == "I couldn't add a place for where each plant sits")
        let both = "Say how often and where each one sits"
        #expect(RoomJob.whatIsWrong(with: "I can't show where each one sits", sentence: both)?.contains(RoomJob.cantDo) == true)
        #expect(RoomJob.whatIsWrong(with: "The Plant kind has no place", sentence: "Where is it")?.contains("the word kind") == true)
        #expect(RoomJob.whatIsWrong(with: "I can't send reminders", sentence: "Remind me at four") == nil)
        #expect(RoomJob.whatIsWrong(with: "That's the same kind of tea", sentence: "Is it") == nil)
    }

    /// patchRoom isn't strict, so any shape can come: none is applied, said to be set, or a crash.
    @Test func anOddRoomChangeIsSentBackAndNeverSaidToBeSet() async throws {
        let engine = ActionEngine(store: store, classes: classes)
        let title = #"{"op":"add","id":"t","kind":"title","place":"title","props":"{\"text\":\"Plants\"}"}"#
        func call(_ ops: String) -> String {
            #"{"room":"Chart room","say":"Plants, set","ops":\#(ops)}"#
        }
        let odd = ["{}", "[]", #"{"room":"Chart room","say":"Plants, set"}"#, #"{"room":"Chart room","ops":[\#(title)]}"#,
                   #"{"room":"Chart room","say":" ","ops":[\#(title)]}"#, #"{"room":7,"say":"x","ops":[\#(title)]}"#,
                   call("[]"), call("null"), call(#""add a title""#), call(title), call("[\(title),7]"), call("[{}]"),
                   call(#"[{"op":3}]"#), call(#"[{"op":"set","id":"t"}]"#), call(#"[{"op":"set","id":"t","props":"text"}]"#),
                   call(#"[{"op":"set","id":"t","props":["text"]}]"#), call(#"[{"op":"add","id":4,"kind":"title","place":"title"}]"#),
                   call(#"[{"op":"look","trait":"color"}]"#), call(#"[{"op":"paint"}]"#)]
        for input in odd {
            func round(_ id: String) -> [BrainEvent] {
                [.toolUse(id: id, name: "patchRoom", input: Data(input.utf8)), .done(BrainUsage(), stop: "tool_use")]
            }
            let brain = ScriptedBrain(.haiku, rounds: [round("1"), round("2")])
            let result = await RoomJob.run(sentence: "Call it Plants", room: "Chart room", brain: brain, engine: engine)
            guard case .refused = result else {
                Issue.record("\(input): \(result)")
                continue
            }
            #expect(brain.requestsSeen.count == 2 && engine.pendingRecords().isEmpty, "\(input)")
        }
        // Left out is not given, props may be the object itself, and an index past any Int is no place at all.
        let good = call(#"[{"op":"add","id":"t","kind":"title","place":"title","props":{"text":"Plants"},"index":1e300}]"#)
        let patch = try #require(RoomJob.patch(from: Data(good.utf8)))
        #expect(patch.ops[0].props == ["text": .string("Plants")] && patch.ops[0].index == nil)
    }
}
