import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// The Chart room's 20-sentence eval. Offline: every golden answer is valid and has the shape the sentence calls for,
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

    @Test func twentySentencesWithGoldensThatPassTheValidatorAndHaveTheirShape() {
        #expect(RoomEvalCorpus.cases.count == 20)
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
