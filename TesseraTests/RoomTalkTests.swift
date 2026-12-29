import Foundation
@testable import Tessera
import TesseraCore
import TesseraTess
import Testing
import UIKit

/// Sheet 407: what the screen shows while he talks to a room, from the engine's events alone.
@MainActor
struct RoomTalkTests {
    let deck = RoomAddress.parse("ask the Deck how is bench", experts: [.training])!

    private func talk(site: RoomTalk.Site = .room) -> RoomTalk {
        let talk = RoomTalk()
        talk.isStill = true
        talk.room = site == .room ? "deck" : "bridge"
        talk.ask("how is bench", to: deck, site: site)
        return talk
    }

    @Test func itThinksThenSpeaksAndTheTitleIsItsVoice() {
        let talk = talk()
        #expect(talk.phase == .thinking && talk.shows(in: "Deck") && !talk.shows(in: "Galley"))
        talk.receive(.speaking(TessSpeaker(agent: "Training", title: "Deck")))
        #expect(talk.phase == .thinking, "knowing who answers isn't an answer yet")
        talk.receive(.words("Up ten pou"))
        #expect(talk.phase == .speaking && talk.shown == "Up ten", "half a word waits")
        talk.receive(.words("nds "))
        talk.receive(.finished("Up ten pounds"))
        #expect(talk.phase == .said && talk.shown == "Up ten pounds" && talk.answered)
    }

    @Test func aPassKeepsItsWordsAndTessAnswers() {
        let talk = talk()
        talk.receive(.words("Something light. "))
        talk.receive(.speaking(.tess))
        #expect(talk.phase == .passed && talk.shown == "Something light.")
        talk.receive(.finished("Rice and an egg"))
        #expect(talk.shown == "Something light." && talk.tessLine == "Rice and an egg")
        #expect(!talk.answered, "in its room Tess says her own line beside her")
        #expect(talk.followWord == nil)

        let away = self.talk(site: .layer)
        away.receive(.speaking(.tess))
        away.receive(.finished("Rice and an egg"))
        #expect(away.answered, "in her layer her line is under the room's")
    }

    @Test func noAnswerSaysWhyAndWhatStillWorks() {
        let talk = talk()
        talk.fail(.network, line: "")
        #expect(talk.phase == .cannot && talk.remedy == .again)
        #expect(talk.shown == "I can't reach Claude right now, so I can't answer. The board still works")
        let noKey = self.talk()
        noKey.fail(.noKey, line: "")
        #expect(noKey.remedy == .key && noKey.shown == "I need Claude for that, and there's no key yet")
    }

    @Test func stoppingDropsWhatComesLater() {
        let talk = talk()
        let turn = talk.turn
        talk.stop()
        #expect(talk.phase == .stopped && talk.turn != turn && talk.question == "how is bench")
        talk.receive(.finished("Too late"))
        #expect(talk.shown == "Stopped")
        let changed = self.talk()
        changed.stop(nothingChanged: true)
        #expect(changed.shown == "Stopped, nothing changed")
    }

    @Test func theNextThingHeSaysStillGoesThereOnlyWhereHeWas() {
        let talk = talk(site: .layer)
        talk.receive(.finished("Push A"))
        #expect(talk.followWord == nil, "its words are still up")
        talk.close()
        #expect(talk.followWord == "Deck")
        talk.room = "galley"
        #expect(talk.followWord == nil)
        talk.room = "bridge"
        talk.unfollow()
        #expect(talk.followWord == nil)
    }

    @Test func aRoomHeMadeKeepsHisPlainWords() {
        let made = MadeRooms.Room.route(UUID())
        #expect(RoomTalk.hearsItself(made) && RoomTalk.hearsItself("chart"))
        #expect(!RoomTalk.hearsItself("deck") && !RoomTalk.hearsItself("bridge"))
        let talk = talk(site: .layer)
        talk.room = made
        talk.ask("how is bench", to: deck, site: .layer)
        talk.receive(.finished("Better"))
        talk.close()
        #expect(talk.followWord == nil, "the next thing he says is the room's, so no word may say it is the Deck's")
    }

    @Test func imHereListensAgainOnlyWhenHeSpoke() throws {
        let opening = try #require(RoomAddress.parse("talk to the Deck", experts: [.training]))
        let talk = RoomTalk()
        talk.isStill = true
        talk.room = "deck"
        talk.ask("Talk to the Deck", to: opening, site: .room)
        talk.receive(.finished("I'm here"))
        #expect(talk.invites == 0, "he typed it")
        talk.listen(in: "Deck")
        talk.ask("Talk to the Deck", to: opening, site: .room)
        talk.receive(.finished("I'm here"))
        #expect(talk.invites == 1)
    }

    @Test func wordsComeUpOneAtATime() async throws {
        let talk = RoomTalk()
        talk.room = "deck"
        talk.ask("how is bench", to: deck, site: .room)
        talk.receive(.finished("Up ten pounds since May"))
        #expect(talk.released < 5)
        for _ in 0 ..< 100 where talk.phase != .said {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(talk.released == 5 && talk.phase == .said)
    }

    /// One Undo for everything a talk changed, whether it is still drying (2 s) or already kept.
    @Test(arguments: [false, true])
    func undoTakesBackEveryChange(dried: Bool) throws {
        let container = TesseraSchema.makeContainer(inMemory: true)
        let model = AppModel(context: container.mainContext, launchDefaults: .testSuite())
        DemoData.prepare(model)
        let calls: [(String, [String: Any])] = [
            ("logSet", ["exercise": "Bench Press", "weight": 80, "reps": 8, "sets": 1, "unit": "kg"]),
            ("logSet", ["exercise": "Back Squat", "weight": 100, "reps": 5, "sets": 1, "unit": "kg"]),
            ("createNote", ["body": "New grip on the bar"]),
        ]
        let done = try calls.flatMap { name, arguments in
            try TessTools.run(name, arguments: JSONSerialization.data(withJSONObject: arguments), engine: model.engine)
        }
        try #require(done.count == 3)
        _ = model.land(TessCapture(records: done, line: "", source: .claude))
        if dried {
            model.commitCapture()
        }
        #expect(done.allSatisfy { $0.state == (dried ? .committed : .pending) })
        #expect(model.takeBack(all: done).isEmpty)
        #expect(done.allSatisfy { $0.state == .undone })
        #expect(model.pendingCapture == nil && model.pendingCaptures.isEmpty && model.lastCapture == nil)
    }

    /// Two answers land within the drying time. The same sentence sent twice brings the same change: it goes on drying
    /// and a swipe still drops it. Another sentence's change settles the first.
    @Test(arguments: [true, false])
    func aSecondLandingSettlesOnlyAnEarlierChange(same: Bool) throws {
        let container = TesseraSchema.makeContainer(inMemory: true)
        let model = AppModel(context: container.mainContext, launchDefaults: .testSuite())
        DemoData.prepare(model)
        let made = try ["New grip on the bar", "New shoes"].flatMap { body in
            try TessTools.run("createNote", arguments: JSONSerialization.data(withJSONObject: ["body": body]),
                              engine: model.engine)
        }
        try #require(made.count == 2)
        _ = model.land(TessCapture(records: [made[0]], line: "", source: .claude))
        _ = model.land(TessCapture(records: [made[same ? 0 : 1]], line: "", source: .claude))
        #expect(made[0].state == (same ? .pending : .committed) && made[1].state == .pending)
        model.discardCapture()
        #expect(made[same ? 0 : 1].state == .undone && model.pendingCapture == nil)
    }

    /// What waits or was held is the foot's action word, before the room's own.
    @Test func aWaitingAskIsTheFootsSmallLine() async throws {
        let container = TesseraSchema.makeContainer(inMemory: true)
        let model = AppModel(context: container.mainContext, launchDefaults: .testSuite())
        let live = TessLive(engine: model.engine, keys: EmptyKeychain(), asksClaude: { false })
        model.tessLive = live
        func words(_ content: SlotContent?) -> String? {
            guard case let .action(steps, _) = content?.payload, let step = steps.first else { return nil }
            return "\(step.verb) \(step.object)"
        }
        #expect(model.askFoot(in: "deck") == nil)
        let first = try #require(live.run.lineUp("note the size too"))
        try #require(await live.run.line.turn(first))
        _ = live.run.lineUp("Then move the gym to six")
        #expect(words(model.askFoot(in: "deck")) == "Stop then move the gym to six")
        _ = live.run.lineUp("add milk")
        #expect(words(model.askFoot(in: "deck")) == "Stop then move the gym to six, and 1 more")
        model.stopAsk()
        #expect(words(model.askFoot(in: "deck")) == "Go on move the gym to six, and 1 more")
        model.leaveOffer()
        #expect(model.askFoot(in: "deck") == nil)
        // After a restart it stands on Home.
        live.run.line.reopened(with: ["move the gym to six"])
        let foot = try #require(model.askFoot(in: BridgeRoomContent.room))
        let shell = RootShellContent(rooms: [BridgeRoomContent.room: BridgeRoomContent()],
                                     foot: (BridgeRoomContent.room, foot))
        let screen = shell.screen(for: .landing(BridgeRoomContent.room), state: RoomState())
        #expect(words(screen.slots[.actionWord]) == "Go on move the gym to six")
        // Undo for a change just made comes first there; "Go on" is kept and comes after its 10 s.
        guard Tier1b.undoIsOn else { return }
        let task = try model.engine.perform(CreateTask(title: "Call the dentist"), by: .user)
        #expect(model.askFoot(in: BridgeRoomContent.room) == nil && live.run.line.offer != nil)
        task.record.createdAt = .now.addingTimeInterval(-11)
        #expect(words(model.askFoot(in: BridgeRoomContent.room)) == "Go on move the gym to six")
    }

    @Test func hisWordsGoFromWhereHeSaidThem() async throws {
        let move = AskMove()
        let line = CGRect(x: 24, y: 800, width: 220, height: 18)
        move.waits("add milk", id: UUID(), smallLine: line, joins: false, isReady: true)
        #expect(move.flight == nil, "nothing on screen to come from")
        move.stands(.field, at: CGRect(x: 28, y: 640, width: 300, height: 24))
        move.stands(.live, at: CGRect(x: 28, y: 500, width: 300, height: 36))
        move.left(.live)
        let id = UUID()
        move.waits("Then move the gym to six.", id: id, smallLine: line, joins: false, isReady: true)
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        #expect(move.flight?.text == "move the gym to six" && move.flight?.from.frame.minY == 500)
        #expect(move.landing?.id == id && move.hidesSmallLine && !move.hidesQuestion)
        try await Task.sleep(for: .seconds(0.6))
        #expect(move.flight == nil && move.landing == nil && !move.hidesSmallLine)
    }
}

private struct EmptyKeychain: TessKeychain {
    func read() -> String? {
        nil
    }

    func save(_: String) -> Bool {
        false
    }

    func delete() {}
}
