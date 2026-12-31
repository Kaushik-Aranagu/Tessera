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
