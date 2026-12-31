import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// Talking to a room's expert directly (docs/ai/harness/direct-talk.md): who a sentence is said to, the expert
/// answering as itself, follow-ups, what it remembers later, and what Tess is told.
@MainActor
struct DirectTalkTests {
    let helper = TessRunTests()

    final class Clock {
        var now = Date(timeIntervalSince1970: 1_798_560_000)
        func pass(_ seconds: TimeInterval) {
            now += seconds
        }
    }

    func rig(_ rounds: [[BrainEvent]], asks: Bool = true, policy: DoorPolicy = .lab) throws
        -> (desk: TessRunTests.Rig, brain: ScriptedBrain, clock: Clock)
    {
        let brain = ScriptedBrain(.haiku, rounds: rounds)
        let desk = try helper.rig([.haiku: brain], asks: asks, policy: policy)
        let clock = Clock()
        desk.run.now = { clock.now }
        return (desk, brain, clock)
    }

    func words(_ request: BrainRequest) -> String {
        Door.words(request)
    }

    func lastMessage(_ request: BrainRequest) -> String {
        request.messages.last?.content.compactMap {
            if case let .text(text) = $0 { text } else { nil }
        }.joined(separator: "\n") ?? ""
    }

    // MARK: Who it is said to

    @Test(arguments: [
        ("ask the Deck how bench went", "how bench went"),
        ("Ask the deck, should I go heavier today?", "should I go heavier today?"),
        ("can you ask the deck to log a set", "log a set"),
        ("tell the deck my shoulder hurts", "my shoulder hurts"),
        ("Deck, what's next", "what's next"),
        ("deck what's next", "what's next"),
        ("hey deck how was squat", "how was squat"),
        ("how was bench, Deck?", "how was bench"),
        ("talk to the Deck about squats", "about squats"),
        ("let me talk to the deck", ""),
        ("Talk to the Deck.", ""),
    ])
    func theDeckIsAddressedByName(sentence: String, rest: String) {
        let address = RoomAddress.parse(sentence, experts: [.training])
        #expect(address?.expert?.name == "Training" && address?.text == rest, "\(sentence)")
    }

    @Test(arguments: [
        "add deck screws to the list", "go to the deck", "open the deck", "stain the deck on Saturday",
        "buy stain for the fence, deck", "deck chairs", "the deck's paint is peeling", "ask the decker for a quote",
        "ask Sam about the deck", "how was bench", "hey",
    ])
    func anOrdinarySentenceNamesNobody(sentence: String) {
        #expect(RoomAddress.parse(sentence, experts: [.training]) == nil, "\(sentence)")
    }

    @Test func tessIsAddressedByNameAndEverydayRoomNamesNeedMore() {
        for sentence in ["back to Tess", "Tess, what's on today", "ask Tess what's on today", "hey Tess what's on"] {
            let address = RoomAddress.parse(sentence, experts: [.training])
            #expect(address != nil && address?.expert == nil, "\(sentence)")
        }
        #expect(RoomAddress.parse("watch what I eat", experts: [.watch]) == nil)
        #expect(RoomAddress.parse("log what I ate", experts: [.notes]) == nil)
        #expect(RoomAddress.parse("ask the watch what I skipped", experts: [.watch])?.text == "what I skipped")
    }

    @Test func inTheDecksRoomNoNameIsNeededButScreenCommandsStayWithTess() throws {
        let (desk, _, _) = try rig([])
        let deck = TessFrame(room: "deck"), galley = TessFrame(room: "galley")
        #expect(desk.run.address("is my bench stuck", frame: deck).expert?.name == "Training")
        #expect(desk.run.address("how is my squat form", frame: deck).expert?.name == "Training")
        // The Deck as it is on screen, with its calls: one of their words in a question sends it nowhere else.
        let shown = ElementLooksTests().deckFrame()
        for ask in ["how did bench go last week", "what should I lift after that", "how is my back squat",
                    "how many sets did I do", "how long should I rest", "what was my best bench",
                    "did I finish my squats", "can I rest today", "can I skip today", "could we rest today",
                    "and how did squats go", "so was bench better than the last sets"]
        {
            #expect(desk.run.address(ask, frame: shown).expert?.name == "Training", "\(ask)")
        }
        for said in ["open this", "log 80 for 8", "I did 3 sets", "did 3 sets of squats", "did it",
                     "can you log a set", "ok did 3 sets", "can I open the doors", "start", "show me the doors",
                     "how do I start a workout"]
        {
            #expect(desk.run.address(said, frame: shown).expert == nil, "\(said)")
        }
        #expect(desk.run.address("is my bench stuck", frame: galley).expert == nil)
        #expect(desk.run.address("is my bench stuck", frame: nil).expert == nil)
        #expect(desk.run.address("make the dial look denser", frame: deck).expert == nil)
        #expect(desk.run.address("Tess, is my bench stuck", frame: deck).expert == nil)
        // Only the Deck can be talked to so far: another room's name stays with Tess, who asks that room.
        #expect(desk.run.address("ask the Galley what's for dinner", frame: deck).expert?.name != "Kitchen")
    }

    // MARK: Answering as itself

    @Test func theDeckAnswersAsItselfInItsOwnVoice() async throws {
        let (desk, brain, _) = try rig([[.text("Up two and a half, "), .text("three clean sets.")]])
        let events = await helper.collect(desk.run.ask("how was bench", to: .training))
        #expect(events.contains(.speaking(TessSpeaker(agent: "Training", title: "Deck"))))
        #expect(events.contains(.words("Up two and a half, ")), "its words reach the person as they arrive")
        #expect(events.last == .finished("Up two and a half, three clean sets"))
        let seen = try #require(brain.requestsSeen.first)
        #expect(brain.streamCount == 1, "no second call for Tess to repeat it")
        #expect(seen.system[0].text.contains(Persona.deck) && !seen.system[0].text.contains(TessRun.voice))
        #expect(!seen.system[0].text.contains("You work for Tess"))
        #expect(seen.system[0].text.contains("# Training expertise"))
        let tools = Set(seen.tools.map(\.name))
        #expect(tools.contains("logSet") && tools.contains("recall") && tools.contains(TessRun.handToTess))
        #expect(!tools.contains(TessRun.askAgent))
    }

    @Test func inItsOwnRoomItIsAskedForAShortAnswer() async throws {
        let (desk, brain, clock) = try rig([[.text("Up")], [.text("Rest")]])
        _ = await helper.collect(desk.run.ask("how was bench", to: .training, frame: TessFrame(room: "deck")))
        clock.pass(60)
        _ = await helper.collect(desk.run.ask("and squats", to: .training, frame: TessFrame(room: "bridge")))
        let sent = brain.requestsSeen
        try #require(sent.count == 2)
        #expect(lastMessage(sent[0]).contains(TessRun.shortHere))
        #expect(!lastMessage(sent[1]).contains(TessRun.shortHere), "Tess's layer has the space")
        #expect(sent[0].system == sent[1].system, "the same talk goes on")
        #expect(TessSpeaker(.training).stillWorks != nil && TessSpeaker.tess.stillWorks == nil)
    }

    @Test func aWriteByTheDeckIsAPendingRow() async throws {
        let (desk, _, _) = try rig([
            [helper.use("n1", "createNote", #"{"body":"Left shoulder sore after bench"}"#)],
            [.text("Noted.")],
        ])
        let events = await helper.collect(desk.run.ask("note my shoulder is sore", to: .training))
        let ghosts = events.compactMap { if case let .ghost(id) = $0 { id } else { nil } }
        #expect(ghosts.count == 1 && events.last == .finished("Noted"))
        let row = desk.engine.store.context.all(OpRecord.self).first { $0.id == ghosts.first }
        #expect(row?.state == .pending)
    }

    // MARK: What a talk changed

    func set(_ id: String, _ exercise: String, _ weight: Int, _ reps: Int) -> BrainEvent {
        helper.use(
            id,
            "logSet",
            #"{"exercise":"\#(exercise)","weight":\#(weight),"reps":\#(reps),"sets":1,"unit":"kg"}"#
        )
    }

    /// What the app gets from one talk: every record in order, and what couldn't be done.
    func changes(_ desk: TessRunTests.Rig, _ events: [TessRunEvent]) -> (done: [OpRecord], refused: [String]) {
        var done: [OpRecord] = []
        var refused: [String] = []
        for event in events {
            if case let .ghost(id) = event {
                done += desk.engine.store.context.all(OpRecord.self).filter { $0.id == id }
            } else if case let .refused(names) = event {
                refused = names
            }
        }
        return (done, refused)
    }

    @Test func everythingItChangedIsNamedAndWhatItCouldNotDoIsSaid() async throws {
        let (desk, _, _) = try rig([
            [set("n1", "Bench Press", 80, 8), set("n2", "Moon Hop", 60, 5), set("n3", "Back Squat", 100, 5),
             helper.use("n4", "createNote", #"{"body":"New grip on the bar"}"#)],
            [.text("All in.")],
        ])
        // The things in his store, without what the talk itself keeps (its lines, the sent log).
        func things() -> [String] {
            desk.engine.store.context.all(ObjectRecord.self).filter { !$0.isDeleted }.map {
                "\($0.classDef?.name ?? "?"): \($0.title)"
            }.filter { !$0.hasPrefix("Agent Episode") && !$0.hasPrefix("Tess ") }.sorted()
        }
        let before = things()
        let (done, refused) = await changes(desk, helper.collect(desk.run.ask("log it all", to: .training)))
        #expect(done.count == 3 && refused == ["moon hop"])
        #expect(ChangeLine.line(who: "Deck", records: done, refused: refused)
            == "Deck, logged bench press 1×8 at 80 kg, back squat 1×5 at 100 kg and noted, but moon hop not done")

        #expect(things().count > before.count)
        // One has dried, the others haven't, and a second Undo changes nothing.
        try desk.engine.commit(done[0])
        #expect(desk.engine.takeBack(all: done).isEmpty)
        #expect(done.allSatisfy { $0.state == .undone })
        #expect(things() == before)
        #expect(desk.engine.takeBack(all: done).isEmpty)
        #expect(ChangeLine.takenBack(who: "Deck", records: done, left: []) == "Deck, taken back")
    }

    @Test func aCallThatWorkedTheSecondTimeIsNotSaidToHaveFailed() async throws {
        let (desk, _, _) = try rig([
            [set("n1", "Flat Benchy", 80, 8), set("n2", "Moon Hop", 60, 5)],
            [set("n3", "Bench Press", 80, 8), set("n4", "Moon Hop", 60, 5)],
            [.text("Bench is in.")],
        ])
        let (done, refused) = await changes(desk, helper.collect(desk.run.ask("log bench and moon hop", to: .training)))
        #expect(done.count == 1 && refused == ["moon hop"])
    }

    @Test func whenNothingWasDoneThatIsSaidToo() async throws {
        let (desk, _, _) = try rig([[set("n1", "Moon Hop", 60, 5)], [.text("Hm.")]])
        let (done, refused) = await changes(desk, helper.collect(desk.run.ask("log moon hop", to: .training)))
        #expect(ChangeLine.line(who: "Deck", records: done, refused: refused) == "Deck, moon hop not done")
        #expect(ChangeLine.line(who: "Deck", records: []) == nil)
    }

    @Test func tooManyToNameAreCounted() async throws {
        let names = ["Bench Press", "Back Squat", "Barbell Row", "Deadlift", "Overhead Press", "Lat Pulldown"]
        let (desk, _, _) = try rig([
            names.enumerated().map { set("n\($0.offset)", $0.element, 80, 8) }, [.text("All six are in.")],
        ])
        let (done, refused) = await changes(desk, helper.collect(desk.run.ask("log all six", to: .training)))
        try #require(done.count == 6 && refused.isEmpty)
        #expect(ChangeLine.line(who: "Deck", records: done) == "Deck, logged bench press 1×8 at 80 kg, "
            + "back squat 1×8 at 80 kg, barbell row 1×8 at 80 kg and 3 more")
        // What wasn't done keeps its words, and the list gives way.
        let line = try #require(ChangeLine.line(who: "Deck", records: done, refused: ["moon hop", "sled", "yoke"]))
        #expect(line.hasSuffix("but moon hop, sled and 1 more not done") && line.count <= ChangeLine.limit)
        #expect(line.contains("4 more"))
        #expect(desk.engine.takeBack(all: done).isEmpty && done.allSatisfy { $0.state == .undone })
    }

    @Test func undoSaysWhatItCouldNotTakeBack() async throws {
        let (desk, _, _) = try rig([
            [helper.use("n1", "createNote", #"{"body":"Slept badly"}"#), set("n2", "Bench Press", 80, 8)],
            [.text("In.")],
        ])
        let (done, _) = await changes(desk, helper.collect(desk.run.ask("log it", to: .training)))
        try #require(done.count == 2)
        // A change a newer Tessera wrote: Undo can't read it, so it stays, and that is said.
        done[1].opsData = Data(#"[{"fromLater":{}}]"#.utf8)
        #expect(ChangeLine.line(who: "Deck", records: done)
            == "Deck, a private note and logged bench press 1×8 at 80 kg", "its words stay his")
        let left = desk.engine.takeBack(all: done)
        #expect(left.map(\.id) == [done[1].id] && done[0].state == .undone)
        #expect(ChangeLine.takenBack(who: "Deck", records: done, left: left)
            == "Deck, all but logged bench press 1×8 at 80 kg taken back")
    }

    // MARK: Follow-ups and memory

    @Test func aFollowUpCarriesTheWholeTalkAndNothingSentIsEdited() async throws {
        let (desk, brain, clock) = try rig([
            [helper.use("t1", "recall", #"{"query":"bench","kinds":"all","limit":5}"#)],
            [.text("Stuck at 80.")], [.text("Sleep, mostly.")],
        ])
        _ = await helper.collect(desk.run.ask("is bench stuck", to: .training, frame: TessFrame(room: "deck")))
        clock.pass(60)
        #expect(desk.run.address("why", frame: TessFrame(room: "deck")).expert?.name == "Training")
        _ = await helper.collect(desk.run.ask("and squat", to: .training, frame: TessFrame(room: "deck")))
        let seen = brain.requestsSeen
        try #require(seen.count == 3)
        let earlier = seen[1].messages, later = seen[2].messages
        #expect(later.count == earlier.count + 2)
        #expect(Array(later.prefix(earlier.count)) == earlier, "what was sent before is sent again unchanged")
        #expect(seen[1].messages.first == seen[0].messages.first)
        #expect(seen[2].system == seen[0].system && seen[2].tools.map(\.name) == seen[0].tools.map(\.name))
        #expect(lastMessage(seen[2]).hasPrefix("and squat"))
    }

    @Test func aFollowUpNeedsNoNameUntilHeLeavesTheRoomOrGoesQuiet() async throws {
        let (desk, _, clock) = try rig([[.text("Legs.")]])
        let home = TessFrame(room: "bridge")
        _ = await helper.collect(desk.run.ask("what's next", to: .training, frame: home))
        #expect(desk.run.address("why legs", frame: home).expert?.name == "Training")
        #expect(desk.run.address("why legs", frame: TessFrame(room: "galley")).expert == nil)
        clock.pass(TessRun.followUpWindow + 1)
        #expect(desk.run.address("why legs", frame: home).expert == nil)
    }

    @Test func onFridayItStartsFromWhatWasSaidOnTuesday() async throws {
        let (desk, brain, clock) = try rig([[.text("Drop to 70 for a week.")], [.text("You were on 70.")]])
        _ = await helper.collect(desk.run.ask("my shoulder hurts on bench", to: .training))
        clock.pass(3 * 86400)
        // A new launch: nothing held in memory survives, only the store.
        let again = TessRun(door: desk.run.door, engine: desk.engine, conversation: desk.conversation,
                            runs: TessRunStore(url: nil))
        again.now = { clock.now }
        _ = await helper.collect(again.ask("what did we say about my shoulder", to: .training))
        let seen = brain.requestsSeen[1]
        #expect(seen.messages.count == 1)
        #expect(seen.system[1].text.contains("my shoulder hurts on bench"))
        #expect(seen.system[1].text.contains("Drop to 70 for a week."))
    }

    @Test func theNumbersAndTheInjuryAreKeptButNeverAKeyOrAPassword() throws {
        let (desk, _, clock) = try rig([])
        let episodes = AgentEpisodes(engine: desk.engine)
        episodes.append(agent: "Training", ask: "how was bench", report: "80 kg for 5, and you weighed 82.4 kg",
                        lab: true, at: clock.now)
        episodes.append(agent: "Training", ask: "wifi password is hunter22", report: "No.", lab: true, at: clock.now)
        let kept = episodes.recent(agent: "Training", policy: .lab, now: clock.now)
        #expect(kept.map(\.report) == ["80 kg for 5, and you weighed 82.4 kg"])
        #expect(episodes.recent(agent: "Training", policy: .strict, now: clock.now).isEmpty)
        let book = AgentNotebook(engine: desk.engine, scope: MemoryScope(.training, policy: .lab), now: clock.now)
        try book.create("/memories/training/bench.md", text: "80 kg for 5. Left shoulder hurts past 75 kg")
        #expect(book.view(nil).contains("80 kg"))
        ClaudeSees.$everything.withValue(false) {
            #expect(AgentEpisodes.isWalled("you weighed 82.4 kg", lab: true, in: desk.engine.store))
        }
    }

    @Test func aLongQuietStartsAFreshTalkFromMemory() async throws {
        let (desk, brain, clock) = try rig([[.text("One.")], [.text("Two.")]])
        _ = await helper.collect(desk.run.ask("first", to: .training))
        clock.pass(TessRun.sittingWindow + 1)
        _ = await helper.collect(desk.run.ask("second", to: .training))
        #expect(brain.requestsSeen[1].messages.count == 1)
        #expect(brain.requestsSeen[1].system[1].text.contains("first"))
    }

    @Test func clearingTheConversationEndsTheTalk() async throws {
        let (desk, brain, clock) = try rig([[.text("One.")], [.text("Two.")]])
        _ = await helper.collect(desk.run.ask("first", to: .training))
        desk.conversation.clear()
        clock.pass(5)
        _ = await helper.collect(desk.run.ask("second", to: .training))
        #expect(brain.requestsSeen[1].messages.count == 1)
    }

    @Test func aHandleMeansOneThingForTheWholeTalk() async throws {
        let (desk, brain, clock) = try rig([[.text("One.")], [.text("Two.")]])
        let exercise = try #require(desk.engine.classes[.note])
        let first = try desk.engine.store.create(exercise, title: "Alpha")
        let second = try desk.engine.store.create(exercise, title: "Beta")
        _ = await helper.collect(desk.run.ask("first", to: .training, about: [first]))
        clock.pass(5)
        _ = await helper.collect(desk.run.ask("second", to: .training, about: [second, first]))
        let text = lastMessage(brain.requestsSeen[1])
        #expect(text.contains("[o2]") && text.contains("[o1]"))
        #expect(desk.run.sitting?.handles == ["o1": first.id, "o2": second.id])
    }

    // MARK: Tess and the Deck

    @Test func tessKnowsWhatWasSaidToTheDeckAndNeverTakesItsWordsAsHers() async throws {
        let (desk, brain, clock) = try rig([[.text("Bench on Friday.")], [.text("Noted.")]])
        _ = await helper.collect(desk.run.ask("when do I bench", to: .training))
        clock.pass(60)
        _ = await helper.collect(desk.run.ask("what did the Deck tell me"))
        let seen = brain.requestsSeen[1]
        #expect(seen.messages.count == 1, "the talk is not in her own history")
        let told = lastMessage(seen)
        #expect(told.contains("to the Deck: when do I bench") && told.contains("The Deck said: Bench on Friday."))
        #expect(desk.conversation.turns().map { desk.conversation.speaker(of: $0) } == [nil, "Training", nil, nil])
    }

    @Test func theDeckIsToldWhatWasJustSaidToTess() async throws {
        let (desk, brain, clock) = try rig([[.text("You slept five hours.")], [.text("Go lighter.")]])
        _ = await helper.collect(desk.run.ask("how did I sleep"))
        clock.pass(60)
        _ = await helper.collect(desk.run.ask("so should I still lift", to: .training))
        #expect(try lastMessage(#require(brain.requestsSeen.last)).contains("how did I sleep"))
    }

    @Test(arguments: [DoorPolicy.lab, .strict])
    func theDeckHearsABodyNumberSaidToTessUnlessThePolicyIsStrict(policy: DoorPolicy) async throws {
        let (desk, brain, clock) = try rig([[.text("Go lighter.")]], policy: policy)
        let conversation = desk.conversation
        let said = try #require(conversation.append(role: .user, text: "I weighed 82.4 kg today", at: clock.now))
        _ = conversation.append(role: .tess, text: "Noted", at: clock.now)
        #expect(conversation.isHeldBack(said) && !conversation.text(of: said).contains("82.4"), "the phone masks it")
        clock.pass(60)
        _ = await helper.collect(desk.run.ask("does that change my squat", to: .training))
        let sent = try #require(brain.requestsSeen.first)
        #expect(lastMessage(sent).contains("82.4 kg") == (policy == .lab))
        #expect(!lastMessage(sent).contains(TessConversation.placeholder))
    }

    @Test func aQuestionOutsideTheRoomIsPassedToTessInTheSameAnswer() async throws {
        let (desk, brain, _) = try rig([
            [helper.use("h1", TessRun.handToTess, "{}")], [.text("Pasta tonight.")],
        ])
        let events = await helper.collect(desk.run.ask("what's for dinner", to: .training))
        let speakers = events.compactMap { if case let .speaking(who) = $0 { who.title } else { nil } }
        #expect(speakers == ["Deck", "Tess"] && events.last == .finished("Pasta tonight"))
        #expect(brain.streamCount == 2, "passing it on costs no extra call")
        #expect(words(brain.requestsSeen[1]).contains(TessRun.voice))
        #expect(desk.conversation.turns().count == 2, "the question is kept once")
        #expect(AgentEpisodes(engine: desk.engine).recent(agent: "Training", policy: .lab, now: desk.run.now()).isEmpty)
    }

    // MARK: When Claude can't answer

    @Test func withClaudeOffNothingIsSent() async throws {
        let (desk, brain, _) = try rig([[.text("never")]], asks: false)
        let events = await helper.collect(desk.run.ask("how was bench", to: .training))
        #expect(brain.streamCount == 0)
        guard case .failed = events.last else {
            Issue.record("expected a phone-made line")
            return
        }
        #expect(AgentEpisodes(engine: desk.engine).recent(agent: "Training", policy: .lab, now: desk.run.now()).isEmpty)
    }

    @Test func aKeyShapedLineGoesNowhere() async throws {
        let (desk, brain, _) = try rig([[.text("never")]])
        let events = await helper.collect(desk.run.ask(
            "sk-ant-api03-" + String(repeating: "a", count: 40),
            to: .training
        ))
        #expect(events.last == .failed(TessRun.keyLine) && brain.streamCount == 0 && desk.conversation.count == 0)
    }

    @Test func theLiveTessSaysWhoAnswered() async throws {
        let store = ObjectStore.open(inMemory: true)
        let engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        let brain = ScriptedBrain(.haiku, rounds: [[.text("Legs.")], [.text("Rain.")]])
        let live = TessLive(engine: engine, keys: InMemoryKeychain("sk-ant-test-not-a-real-key"), asksClaude: { true },
                            router: BrainRouter(hedgeAfter: .seconds(1), sleep: { _ in
                                try? await Task.sleep(for: .seconds(3600))
                            }) { $0 == .haiku ? brain : nil })
        let deck = await live.ask(live.address("ask the Deck what's next", frame: nil), frame: nil)
        #expect(deck.speaker.title == "Deck" && deck.line == "Legs")
        let tess = await live.ask(live.address("Tess, will it rain", frame: nil), frame: nil)
        #expect(tess.speaker.isTess && tess.line == "Rain")
    }
}
