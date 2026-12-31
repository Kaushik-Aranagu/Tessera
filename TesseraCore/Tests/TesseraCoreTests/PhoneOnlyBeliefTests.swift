import Foundation
import GRDB
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// A belief marked "on this phone only" is marked by code, never by him, so Tess and her experts read it (his Oct 27
/// call: Claude sees everything). It still never reaches a shared copy, a log or a widget.
@MainActor
struct PhoneOnlyBeliefTests {
    let helper = TessRunTests()
    let words = "Your knee hates deep quokkasquats"

    func keep(_ engine: ActionEngine) throws -> ObjectRecord {
        let task = try engine.perform(CreateTask(title: "Water the plants"), by: .user).output
        return try engine.perform(RecordBelief(words: words, key: .avoids, source: .told, evidence: [task.id]),
                                  by: .user).output
    }

    func index(_ engine: ActionEngine, _ policy: DoorPolicy) -> MemoryIndex {
        MemoryIndex(engine: engine, scope: MemoryScope(.tess, policy: policy))
    }

    @Test func sheReadsItUnlessTheOldWallsAreUp() throws {
        let store = ObjectStore.open(inMemory: true)
        let engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        let belief = try keep(engine)
        #expect(TessBeliefStore(engine: engine).belief(belief.id)?.isPrivate == true)
        let lab = index(engine, .lab)
        let entry = try #require(lab.entries.values.first { $0.id == belief.id })
        #expect(entry.digest == words)
        #expect(TessRecallTools.historyLines(entry, engine: engine, policy: .lab, calendar: .current).count == 1)
        #expect(TessRecallTools.historyLines(entry, engine: engine, policy: .strict, calendar: .current).isEmpty)
        #expect(index(engine, .strict).path(of: belief.id) == nil)
        ClaudeSees.$everything.withValue(false) {
            #expect(index(engine, .lab).path(of: belief.id) == nil)
        }
    }

    @Test func itNeverReachesASharedCopyOrAWidget() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ObjectStore.open(inMemory: true)
        let engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        _ = try keep(engine)
        let export = try String(decoding: TesseraExport(context: store.context).encoded(), as: UTF8.self)
        #expect(!export.contains("quokka"))
        let shared = folder.appendingPathComponent("icloud.sqlite")
        try TesseraBackup.write(from: store.context, to: shared, leavingOutPrivate: true)
        let bytes = try Data(contentsOf: shared)
        #expect(bytes.range(of: Data("quokka".utf8)) == nil)
        // The widgets draw Home's sentence, and nothing else of his.
        let sentence = HomeSentence.compose(HomeSentence.inputs(engine: engine, plan: nil, now: .now))
        #expect(!sentence.contains { $0.text.contains("quokka") })
    }

    @Test func aRunThatReadsItLogsNoneOfIt() async throws {
        // An open question ("should ...") starts with Sonnet.
        let sonnet = ScriptedBrain(.sonnet, rounds: [
            [helper.use("r1", TessRecallTools.recall, #"{"query":"quokkasquats","kinds":"beliefs","limit":5}"#)],
            [.text("Noted.")],
        ])
        let r = try helper.rig([.sonnet: sonnet])
        _ = try keep(r.engine)
        _ = await helper.collect(r.run.ask("what should I avoid when I squat?"))
        await r.run.settle()
        #expect(helper.sentResults(sonnet)["r1"]?.text.contains(words) == true)
        let spans = try await JSONEncoder().encode(r.rig.trace.all())
        #expect(!String(decoding: spans, as: UTF8.self).contains("quokka"))
        let digests = TessRunStore(url: r.url).all().compactMap { try? JSONEncoder().encode($0) }
        #expect(!digests.contains { String(decoding: $0, as: UTF8.self).contains("quokka") })
    }
}
