import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// He talks in bursts: a second ask waits for the first, and only a stop or a clear correction takes one back.
@MainActor
@Suite(.oldWalls)
struct AskLineTests {
    let helper = TessRunTests()
    let stops = StoppedAskTests()

    /// As the app does it: in line, asked at its turn, out once it has landed.
    func say(_ text: String, _ desk: TessRunTests.Rig) -> Task<TessRunEvent?, Never> {
        let place = desk.run.lineUp(text)
        return Task {
            guard let place else { return nil }
            defer { desk.run.line.leave(place) }
            guard await desk.run.line.turn(place) else { return nil }
            let last = await helper.collect(desk.run.ask(text, to: .training)).last
            for record in desk.engine.pendingRecords() {
                try? desk.engine.commit(record)
            }
            return last
        }
    }

    @Test func aBurstIsDoneInOrderAndNothingIsLost() async throws {
        let haiku = ScriptedBrain(.haiku, rounds: [
            [stops.set("a", "Bench Press")], [.text("Bench is in")],
            [stops.set("b", "Back Squat")], [.text("Squat is in")],
            [.text("Three")],
        ])
        haiku.delays = [1: .milliseconds(150)]
        let desk = try helper.rig([.haiku: haiku])
        let asks = ["log bench", "log squat", "how many this week"].map { say($0, desk) }
        #expect(desk.run.line.waiting.map(\.text) == ["log squat", "how many this week"])
        #expect(await asks[0].value == .finished("Bench is in"))
        #expect(await asks[1].value == .finished("Squat is in"))
        #expect(await asks[2].value == .finished("Three"))
        #expect(stops.changes(desk).map(\.state) == [.committed, .committed] && !desk.run.line.isBusy)
        #expect(haiku.streamCount == 5)
    }

    @Test func theSameWordsSentTwiceAreDoneOnce() async throws {
        let haiku = ScriptedBrain(.haiku, rounds: [[stops.set("a", "Bench Press")], [.text("In")]])
        haiku.delays = [1: .milliseconds(150)]
        let desk = try helper.rig([.haiku: haiku])
        let first = say("log bench", desk), second = say("log bench", desk)
        #expect(desk.run.line.waiting.isEmpty)
        #expect(await first.value == .finished("In"))
        let other = await second.value
        #expect(other == .finished("In") || other == nil)
        #expect(stops.changes(desk).count == 1 && haiku.streamCount == 2)
    }

    @Test func stopEndsOneAndOffersTheRest() async throws {
        let haiku = ScriptedBrain(.haiku, rounds: [[stops.set("a", "Bench Press")], [.text("late")], [.text("Six")]])
        haiku.delays = [2: .seconds(3600)]
        let desk = try helper.rig([.haiku: haiku])
        let first = say("log bench", desk), second = say("move the gym to six", desk)
        try await stops.wait { haiku.streamCount == 2 }
        #expect(desk.run.stopCurrent() == true)
        #expect(await first.value == .failed("Cancelled, nothing was changed"))
        #expect(await second.value == nil)
        #expect(stops.changes(desk).allSatisfy { $0.state == .undone } && haiku.streamCount == 2)
        #expect(desk.run.line.offer?.why == .stopped)
        let held = desk.run.line.takeOffer()
        #expect(held.map(\.text) == ["move the gym to six"] && desk.run.line.offer == nil)
        #expect(await say(held[0].text, desk).value == .finished("Six"))
    }

    @Test func aCorrectionReplacesOnlyTheOneBefore() async throws {
        let haiku = ScriptedBrain(.haiku, rounds: [[.text("Bench is in")], [.text("Eggs it is")]])
        haiku.delays = [1: .milliseconds(200)]
        let desk = try helper.rig([.haiku: haiku])
        let first = say("log bench", desk), milk = say("put milk on the list", desk)
        let eggs = say("No, make it eggs", desk)
        #expect(await milk.value == nil)
        #expect(await first.value == .finished("Bench is in"))
        #expect(await eggs.value == .finished("Eggs it is"))
        // The one it corrects never ran, but she can read it: "make it eggs" means nothing alone.
        #expect(desk.run.conversation.turns().contains { desk.run.conversation.text(of: $0) == "put milk on the list" })
    }

    @Test func aCorrectionOfTheOneBeingDoneTakesItBackAndSaysSo() async throws {
        let haiku = ScriptedBrain(.haiku, rounds: [[stops.set("a", "Bench Press")], [.text("late")], [.text("Seven")]])
        haiku.delays = [2: .seconds(3600)]
        let desk = try helper.rig([.haiku: haiku])
        let first = say("log bench at six", desk)
        try await stops.wait { haiku.streamCount == 2 }
        let second = say("no, seven", desk)
        #expect(await first.value == .failed("Dropped “log bench at six”"))
        #expect(await second.value == .finished("Seven"))
        #expect(stops.changes(desk).allSatisfy { $0.state == .undone })
    }

    @Test func neverMindTakesOutTheOneItNames() async throws {
        let haiku = ScriptedBrain(.haiku, rounds: [[.text("Bench is in")], [.text("Milk")]])
        haiku.delays = [1: .milliseconds(200)]
        let desk = try helper.rig([.haiku: haiku])
        let first = say("log bench", desk), gym = say("move the gym to six", desk), milk = say("add milk", desk)
        #expect(desk.run.lineUp("Never mind the gym") == nil)
        #expect(desk.run.line.waiting.map(\.text) == ["add milk"])
        #expect(await gym.value == nil)
        #expect(await first.value == .finished("Bench is in"))
        #expect(await milk.value == .finished("Milk"))
    }

    @Test func whenSheAsksWhatHeSaysNextAnswersHer() async throws {
        let desk = try helper.rig([.haiku: ScriptedBrain(.haiku, rounds: [])])
        let line = desk.run.line
        let first = try #require(desk.run.lineUp("add it")), gym = try #require(desk.run.lineUp("move the gym"))
        #expect(await line.turn(first))
        line.expectReply(true)
        line.leave(first)
        let reply = try #require(desk.run.lineUp("no, groceries"))
        #expect(line.places.map(\.text) == ["no, groceries", "move the gym"], "an answer to her corrects nothing")
        #expect(await line.turn(reply) && !gym.isRunning)
        line.leave(reply)
        #expect(await line.turn(gym))
    }

    @Test func anUnreachableClaudeIsNotAskedForTheRest() async {
        let line = AskLine()
        let first = line.join("note the size", expert: nil, at: .now), second = line.join(
            "add milk",
            expert: nil,
            at: .now
        )
        #expect(await line.turn(first))
        line.holdUnreachable(first)
        line.leave(first)
        #expect(await !line.turn(second))
        #expect(line.offer?.why == .unreachable && line.offer?.asks.map(\.text) == ["note the size", "add milk"])
    }

    @Test func anAnswerStaysUpToBeRead() async {
        let line = AskLine()
        let first = line.join("one", expert: nil, at: .now), second = line.join("two", expert: nil, at: .now)
        #expect(await line.turn(first))
        let start = ContinuousClock.now
        line.leave(first, reading: .milliseconds(300))
        #expect(!line.places.contains { $0.isDone && $0 !== first })
        #expect(await line.turn(second))
        #expect(ContinuousClock.now - start >= .milliseconds(290))
    }

    @Test func hisLineIsNeverGoneBetweenWaitingAndItsTurn() async {
        let line = AskLine()
        let first = line.join("note the size", expert: nil, at: .now)
        #expect(await line.turn(first))
        let second = line.join("move the gym to six", expert: nil, at: .now)
        var turns = 0
        second.onTurn = {
            turns += 1
            #expect(line.waiting.isEmpty)
        }
        let turn = Task { await line.turn(second) }
        while !second.isAsleep {
            await Task.yield()
        }
        #expect(turns == 0)
        line.leave(first)
        // In the same moment, with nothing awaited in between.
        #expect(turns == 1 && second.isRunning && line.waiting.isEmpty)
        #expect(await turn.value)
        #expect(turns == 1)
    }

    @Test func whatWasKeptGoesWhenTheDayTurns() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        let noon = try #require(Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: .now))
        let line = AskLine(url: url)
        #expect(await line.turn(line.join("note the size", expert: nil, at: noon)))
        _ = line.join("move the gym to six", expert: nil, at: noon)
        let again = AskLine(url: url, now: noon)
        again.dropOld(now: noon.addingTimeInterval(3600))
        #expect(again.offer != nil)
        again.dropOld(now: noon.addingTimeInterval(86400))
        #expect(again.offer == nil && !FileManager.default.fileExists(atPath: url.path))
    }

    @Test func closingTheAppKeepsWhatWaitedAndNeverRunsIt() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        let noon = try #require(Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: .now))
        let line = AskLine(url: url)
        let first = line.join("note the size", expert: nil, at: noon)
        #expect(await line.turn(first))
        _ = line.join("move the gym to six", expert: "training", at: noon)
        _ = line.join("my locker code is 4471", expert: nil, at: noon)
        let kept = try String(decoding: Data(contentsOf: url), as: UTF8.self)
        #expect(!kept.contains("4471") && !kept.contains("note the size"), "no secret, and nothing half done")

        let again = AskLine(url: url, now: noon.addingTimeInterval(3600))
        #expect(again.offer?.why == .closed && again.offer?.asks.map(\.text) == ["move the gym to six"])
        #expect(again.offer?.asks.first?.expert == "training" && again.places.isEmpty)
        // Opened twice without an answer, it is still there; tomorrow, or once he has touched it, it is gone.
        #expect(AskLine(url: url, now: noon.addingTimeInterval(3700)).offer != nil)
        #expect(again.takeOffer().count == 1 && AskLine(url: url, now: noon).offer == nil)
        _ = line.join("add milk", expert: nil, at: noon)
        #expect(AskLine(url: url, now: noon.addingTimeInterval(86400)).offer == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func aFileThatCantBeReadIsKeptAndOfferedOnceItCan() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        let line = AskLine(url: url)
        #expect(await line.turn(line.join("note the size", expert: nil, at: .now)))
        _ = line.join("move the gym to six", expert: nil, at: .now)
        let before = try Data(contentsOf: url)
        // As on a locked phone: the file is there and can't be read.
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        let again = AskLine(url: url)
        let first = again.join("add milk", expert: nil, at: .now)
        #expect(await again.turn(first))
        again.leave(first)
        #expect(again.offer == nil && FileManager.default.fileExists(atPath: url.path))
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        #expect(try Data(contentsOf: url) == before)
        again.dropOld()
        #expect(again.offer?.why == .closed && again.offer?.asks.map(\.text) == ["move the gym to six"])
        #expect(AskLine(url: url).offer?.asks.map(\.text) == ["move the gym to six"])
    }

    @Test(arguments: ["Stop", "cancel that", "No, stop it", "never mind", "Nevermind.", "forget it", "please stop"])
    func aStop(_ text: String) {
        #expect(AskWords.isStop(text) && !AskWords.isCorrection(text) && AskWords.dropped(text) == nil)
    }

    @Test(arguments: ["No, make it eggs", "no make that two", "actually, make it seven", "I meant squats", "no, seven",
                      "Sorry, eggs", "no, not that one", "scratch that, two sets"])
    func aCorrection(_ text: String) {
        #expect(AskWords.isCorrection(text) && !AskWords.isStop(text))
    }

    /// Nothing here may cost him the ask before.
    @Test(arguments: ["no gym today", "no, also add eggs", "No, thanks", "actually how was my week", "add milk",
                      "stop the timer at six", "I meant to ask how my week was", "make it a habit to stretch",
                      "no bread left, add some", "wait for the parcel", "cancel the gym",
                      "no, I'm not going to the gym"])
    func neitherAStopNorACorrection(_ text: String) {
        #expect(!AskWords.isStop(text) && !AskWords.isCorrection(text))
    }

    @Test func theSmallLine() {
        #expect(AskWords.small(["Then move the gym to six."]) == "move the gym to six")
        #expect(AskWords.small(["and next, add milk", "x", "y"]) == "add milk, and 2 more")
        #expect(AskWords.small(["I did five sets"]) == "I did five sets")
        #expect(AskWords.small(["Remind me to call the dentist about Friday"]) == "remind me to call the dentist")
    }
}

@MainActor
struct AskLineEdgeTests {
    /// The second of the same two sentences is still being read by the phone when the first one's answer is up to be
    /// read.
    @Test func aTwinThatComesLateIsNotAskedAgain() async {
        let line = AskLine()
        let first = line.join("add milk", expert: nil, at: .now)
        let twin = line.join("add milk", expert: nil, at: .now)
        _ = line.join("how was my week", expert: nil, at: .now)
        #expect(await line.turn(first))
        line.leave(first, reading: .seconds(2))
        #expect(await line.turn(twin) == false)
    }

    @Test func skipIsAnAskOfItsOwn() {
        #expect(AskWords.dropped("skip squats") == nil)
    }
}
