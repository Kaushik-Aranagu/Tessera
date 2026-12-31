import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// What Tess keeps between asks (`TessUpkeep`): run digests and the tool paths learned from them, the router that
/// learns where a zoom ends, and the gists, each kept across launches.
@MainActor
struct TessUpkeepTests {
    let helper = TessRunTests()

    func folder() throws -> URL {
        try helper.tempURL().deletingLastPathComponent().appendingPathComponent("upkeep-\(UUID().uuidString)")
    }

    @Test func herRunsAreKeptTeachAToolPathAndShowInHerPast() async throws {
        let open = helper.use("o1", TessOpenTool.name, #"{"handle":"o9","depth":1}"#)
        let haiku = ScriptedBrain(.haiku, rounds: [
            [open], [.text("One.")], [open], [.text("Two.")], [open], [.text("Three.")],
        ])
        let r = try helper.rig([.haiku: haiku])
        let kept = try folder()
        let upkeep = TessUpkeep(engine: r.engine, trace: r.run.trace, folder: kept)
        upkeep.attach(to: r.run)
        for ask in ["first one", "second one", "third one"] {
            _ = await helper.collect(r.run.ask(ask))
            await r.run.settle()
        }
        #expect(upkeep.digests.count == 3)
        #expect(upkeep.digests.allSatisfy { $0.path == [TessOpenTool.name] && $0.answered })
        let hint = try #require(upkeep.procedures.hint(for: "tess-turn"))
        let pack = r.run.pack(about: [], screen: nil, withTools: true, ask: "fourth one")
        #expect(pack.fragments.contains { $0.text == hint })
        #expect(r.run.pyramid().nodes.values.contains { $0.text?.text.contains("using open") == true })
        // The next launch reads the same log.
        #expect(TessUpkeep(engine: r.engine, trace: r.run.trace, folder: kept).digests == upkeep.digests)
    }

    @Test func theRouterLearnsFromAZoomThatAnsweredAndNotAfterAPage() async throws {
        let dated = PyramidRouterTests()
        let pyramid = dated.makePyramid()
        let r = try helper.rig([:])
        r.run.calendar = EvalWorld.calendar
        let now = dated.now
        r.run.now = { now }
        r.run.pyramidSource = { pyramid }
        let kept = try folder()
        let upkeep = TessUpkeep(engine: r.engine, trace: r.run.trace, folder: kept)
        func end(untrusted: Bool) -> TessRunEnd {
            TessRunEnd(runID: UUID(), ask: "how were the workouts in august",
                       reading: RunDigest.Reading(deviceOnly: false, untrusted: untrusted), answered: true,
                       zoomed: "/time/2026/08")
        }
        await upkeep.ran(end(untrusted: true), in: r.run)
        #expect(upkeep.router == PyramidRouter())
        await upkeep.ran(end(untrusted: false), in: r.run)
        #expect(upkeep.router != PyramidRouter())
        let file = kept.appendingPathComponent(PyramidRouter.fileName)
        #expect(PyramidRouter.load(from: file) == upkeep.router)
    }

    @Test func theDaysUpkeepWritesAtMostItsGistsAndKeepsThem() async throws {
        let dated = PyramidRouterTests()
        let pyramid = dated.makePyramid()
        let haiku = ScriptedBrain(.haiku, rounds: [])
        let r = try helper.rig([.haiku: haiku])
        let now = dated.now
        r.run.now = { now }
        r.run.calendar = EvalWorld.calendar
        r.run.pyramidSource = { pyramid }
        let kept = try folder()
        let upkeep = TessUpkeep(engine: r.engine, trace: r.run.trace, folder: kept)
        upkeep.gistsPerDay = 2
        let end = TessRunEnd(runID: UUID(), ask: "hello", reading: .unknown, answered: true)
        await upkeep.ran(end, in: r.run)
        #expect(haiku.streamCount == 2)
        // The same day asks nothing more, also after a relaunch.
        let again = TessUpkeep(engine: r.engine, trace: r.run.trace, folder: kept)
        again.gistsPerDay = 2
        await again.ran(end, in: r.run)
        #expect(haiku.streamCount == 2)
    }

    /// An upkeep over the dated pyramid, on a day in it, with a brain whose replies write no gist.
    func dated(day: Int = 23) throws -> (rig: TessRunTests.Rig, haiku: ScriptedBrain) {
        let pyramid = PyramidRouterTests().makePyramid()
        let now = PyramidRouterTests().date(2026, 10, day, 10)
        let haiku = ScriptedBrain(.haiku, rounds: [])
        let r = try helper.rig([.haiku: haiku])
        r.run.now = { now }
        r.run.calendar = EvalWorld.calendar
        r.run.pyramidSource = { pyramid }
        return (r, haiku)
    }

    var end: TessRunEnd {
        TessRunEnd(runID: UUID(), ask: "hello", reading: .unknown, answered: true)
    }

    func upkeep(_ r: TessRunTests.Rig, in folder: URL, gists: Int = 2) -> TessUpkeep {
        let upkeep = TessUpkeep(engine: r.engine, trace: r.run.trace, folder: folder)
        upkeep.gistsPerDay = gists
        return upkeep
    }

    @Test func aFailedGistWaitsAndTheNewestDaysComeFirst() async throws {
        let (r, haiku) = try dated()
        let kept = try folder()
        await upkeep(r, in: kept).ran(end, in: r.run)
        let first = haiku.requestsSeen.map { String(describing: $0.messages) }
        #expect(first.count == 2 && first[0].contains("/time/2026/10/22") && first[1].contains("/time/2026/10/20"))
        let tomorrow = PyramidRouterTests().date(2026, 10, 24, 10)
        r.run.now = { tomorrow }
        await upkeep(r, in: kept).ran(end, in: r.run)
        let next = haiku.requestsSeen.dropFirst(2).map { String(describing: $0.messages) }
        #expect(next.count == 2 && next[0].contains("/time/2026/10/05") && next[1].contains("/time/2026/10/02"))
    }

    @Test func withNoKeyNothingIsAskedOrMarkedFailed() async throws {
        let (r, haiku) = try dated()
        let kept = try folder()
        let first = upkeep(r, in: kept)
        first.hasKey = { false }
        await first.ran(end, in: r.run)
        #expect(haiku.streamCount == 0)
        // With a key the next day, the newest days are still first in line.
        let tomorrow = PyramidRouterTests().date(2026, 10, 24, 10)
        r.run.now = { tomorrow }
        await upkeep(r, in: kept).ran(end, in: r.run)
        let asked = haiku.requestsSeen.map { String(describing: $0.messages) }
        #expect(asked.count == 2 && asked[0].contains("/time/2026/10/22"))
    }

    @Test func aGistThatTimesOutWaitsAndStopsTheDay() async throws {
        let haiku = ScriptedBrain(.haiku, rounds: [[.failed(.timeout)]])
        let r = try helper.rig([.haiku: haiku])
        let now = PyramidRouterTests().date(2026, 10, 23, 10)
        let pyramid = PyramidRouterTests().makePyramid()
        r.run.now = { now }
        r.run.calendar = EvalWorld.calendar
        r.run.pyramidSource = { pyramid }
        let kept = try folder()
        await upkeep(r, in: kept).ran(end, in: r.run)
        #expect(haiku.streamCount == 1)
        let tomorrow = PyramidRouterTests().date(2026, 10, 24, 10)
        r.run.now = { tomorrow }
        await upkeep(r, in: kept).ran(end, in: r.run)
        let next = haiku.requestsSeen.dropFirst().map { String(describing: $0.messages) }
        #expect(next.count == 2 && !next.contains { $0.contains("/time/2026/10/22") })
    }

    @Test func aFileThatCantBeReadIsLeftAloneAndNothingIsPaidTwice() async throws {
        let (r, haiku) = try dated()
        let kept = try folder()
        await upkeep(r, in: kept).ran(end, in: r.run)
        let log = kept.appendingPathComponent(TessUpkeep.logFileName)
        let before = try Data(contentsOf: log)
        // As on a locked phone: the file is there and can't be read.
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: log.path)
        let launched = upkeep(r, in: kept)
        await launched.ran(end, in: r.run)
        #expect(haiku.streamCount == 2)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: log.path)
        #expect(try Data(contentsOf: log) == before)
        await launched.ran(end, in: r.run)
        #expect(haiku.streamCount == 2)
    }

    @Test func aChangedNodesGistIsDroppedAfterTheNextRun() async throws {
        let (r, _) = try dated()
        let kept = try folder()
        var gists = PyramidGists()
        gists["/time/2026/08", .lab] = PyramidGist(path: "/time/2026/08", hash: 1, policy: .lab, sentences: [],
                                                   dropped: [])
        try FileManager.default.createDirectory(at: kept, withIntermediateDirectories: true)
        let file = kept.appendingPathComponent(TessUpkeep.gistFileName)
        try JSONEncoder().encode(gists).write(to: file)
        await upkeep(r, in: kept, gists: 0).ran(end, in: r.run)
        #expect(try JSONDecoder().decode(PyramidGists.self, from: Data(contentsOf: file)) == PyramidGists())
    }

    @Test func aSummaryCallIsNotWhyAnAskFailed() {
        func span(_ name: String, _ outcome: String) -> TraceSpan {
            TraceSpan(kind: .brain, name: name, at: .now, totalMs: 1, outcome: outcome, runID: nil)
        }
        let spans = [span("tess-turn", "offline"), span(PyramidDistiller.jobName, "works")]
        #expect(TessLive.lastAskSpan(spans)?.outcome == "offline")
    }

    @Test func gistsSurviveARoundTripAndAStaleOneIsDropped() throws {
        let pyramid = PyramidRouterTests().makePyramid()
        let month = "/time/2026/08"
        let node = try #require(pyramid.nodes[month])
        func gist(_ path: String, hash: UInt64) -> PyramidGist {
            PyramidGist(path: path, hash: hash, policy: .lab,
                        sentences: [PyramidSentence(text: "Two push days", cites: [], taint: .claudeSafe)],
                        dropped: [.noCite])
        }
        var gists = PyramidGists()
        gists[month, .lab] = gist(month, hash: node.hash)
        gists["/time/2026/09", .lab] = gist("/time/2026/09", hash: 1)
        var read = try JSONDecoder().decode(PyramidGists.self, from: JSONEncoder().encode(gists))
        #expect(read == gists)
        read.keepFresh(in: pyramid)
        #expect(read[month, .lab] == gists[month, .lab] && read["/time/2026/09", .lab] == nil)
    }
}
