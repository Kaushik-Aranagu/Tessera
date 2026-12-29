import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// An ask he stops leaves nothing half done: whatever it had changed, itself or through an expert, is taken back, and
/// nothing is written after the stop.
@MainActor
@Suite(.oldWalls)
struct StoppedAskTests {
    let helper = TessRunTests()

    func set(_ id: String, _ exercise: String) -> BrainEvent {
        helper.use(id, "logSet", #"{"exercise":"\#(exercise)","weight":80,"reps":8,"sets":1,"unit":"kg"}"#)
    }

    /// The things in his store, without the lines of the conversation and the sent log.
    func things(_ desk: TessRunTests.Rig) -> [String] {
        desk.engine.store.context.all(ObjectRecord.self).filter { !$0.isDeleted }.map {
            "\($0.classDef?.name ?? "?"): \($0.title)"
        }.filter { !$0.hasPrefix("Tess ") }.sorted()
    }

    func changes(_ desk: TessRunTests.Rig) -> [OpRecord] {
        desk.engine.store.context.all(OpRecord.self).filter { $0.actorRaw == Actor.tess.rawValue }
    }

    func wait(until done: () -> Bool) async throws {
        for _ in 0 ..< 1000 where !done() {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(done())
    }

    /// Stopped while the Deck is still at it (round 3), and once the Deck has reported and Tess is answering (round 4).
    @Test(arguments: [3, 4])
    func stoppingTessTakesBackWhatAnExpertWasWriting(round: Int) async throws {
        let haiku = ScriptedBrain(.haiku, rounds: [
            [helper.use("t1", TessRun.askAgent, #"{"agents":["Deck"],"question":"Log bench and squat, 8 at 80"}"#)],
            [set("d1", "Bench Press"), set("d2", "Back Squat")],
            [.text("Both are in.")],
            [.text("The Deck logged both.")],
        ])
        haiku.delays = [round: .seconds(3600)]
        let desk = try helper.rig([.haiku: haiku])
        let before = things(desk)
        let asking = desk.run.ask("have the Deck log bench and squat for me")
        try await wait { haiku.streamCount == round }
        #expect(changes(desk).count == 2 && things(desk).count > before.count)

        #expect(desk.run.cancel() == true)
        let events = await helper.collect(asking)
        #expect(events.last == .failed("Cancelled, nothing was changed") && events.contains(.tookBack(whole: true)))
        // Whatever was still under way has time to do harm, and doesn't.
        try await Task.sleep(for: .milliseconds(200))
        #expect(desk.engine.pendingRecords().isEmpty && changes(desk).allSatisfy { $0.state == .undone })
        #expect(things(desk) == before, "the workout, the sets and the Deck's memory of them are gone")
        #expect(haiku.streamCount == round, "nothing more was asked of Claude")
    }

    /// The stop lands anywhere between the changes of one reply.
    @Test func nothingIsWrittenAfterTheStop() async throws {
        let names = ["Bench Press", "Back Squat", "Barbell Row", "Deadlift", "Overhead Press", "Lat Pulldown"]
        let haiku = ScriptedBrain(.haiku, rounds: [
            names.enumerated().map { set("n\($0.offset)", $0.element) }, [.text("All in.")],
        ])
        haiku.delays = [2: .seconds(3600)]
        let desk = try helper.rig([.haiku: haiku])
        let before = things(desk)
        for await event in desk.run.ask("log all six", to: .training) {
            if case .ghost = event {
                desk.run.cancel()
            }
        }
        try await Task.sleep(for: .milliseconds(200))
        #expect(!changes(desk).isEmpty && changes(desk).allSatisfy { $0.state == .undone })
        #expect(desk.engine.pendingRecords().isEmpty && things(desk) == before)
    }

    @Test func aNewAskTakesBackWhatTheOldOneHadStartedAndTheOldOneSaysSo() async throws {
        let haiku = ScriptedBrain(.haiku, rounds: [[set("n1", "Bench Press")], [.text("late")], [.text("Legs.")]])
        haiku.delays = [2: .seconds(3600)]
        let desk = try helper.rig([.haiku: haiku])
        let old = desk.run.ask("log bench", to: .training)
        try await wait { haiku.streamCount == 2 }
        let new = await helper.collect(desk.run.ask("what is next", to: .training))
        #expect(new.last == .finished("Legs"))
        #expect(await helper.collect(old).last
            == .failed("Didn't finish “log bench”, say it again if you still want it"))
        #expect(desk.engine.pendingRecords().isEmpty && changes(desk).allSatisfy { $0.state == .undone })
    }

    @Test func aStopWithNothingChangedSaysOnlyThat() async throws {
        let haiku = ScriptedBrain(.haiku, rounds: [[.text("late")]])
        haiku.delay = .seconds(3600)
        let desk = try helper.rig([.haiku: haiku])
        let asking = desk.run.ask("how was my week")
        try await wait { haiku.streamCount == 1 }
        #expect(desk.run.cancel() == nil && desk.run.cancel() == nil)
        let events = await helper.collect(asking)
        #expect(events.last == .failed("Cancelled") && !events.contains(.tookBack(whole: true)))
    }

    /// An answer that has come keeps its changes: they are his to keep or undo, and a late stop doesn't touch them.
    @Test func aStopAfterTheAnswerTakesNothingBack() async throws {
        let haiku = ScriptedBrain(.haiku, rounds: [[set("n1", "Bench Press")], [.text("In.")]])
        let desk = try helper.rig([.haiku: haiku])
        let events = await helper.collect(desk.run.ask("log bench", to: .training))
        #expect(events.last == .finished("In") && desk.run.cancel() == nil)
        #expect(changes(desk).map(\.state) == [.pending])
    }
}
