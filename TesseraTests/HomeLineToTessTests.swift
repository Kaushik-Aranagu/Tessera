import Foundation
@testable import Tessera
import TesseraCore
import TesseraTess
import Testing

/// The whole way from the line on Home to the live Tess: a question typed there reaches her and her answer is shown.
/// Each half had its own tests, and between them every question was kept as a note (Dec 30).
@MainActor
struct HomeLineToTessTests {
    let container = TesseraSchema.makeContainer(inMemory: true)

    /// The app's own wiring, with a made-up key and a brain that says one line. Nothing can leave the Mac.
    private func home(_ brain: TessLayerSavesOnceTests.OneLineBrain,
                      key: String? = "sk-ant-test-not-a-real-key") throws -> (AppModel, BridgeStage)
    {
        let model = AppModel(context: container.mainContext, launchDefaults: .testSuite())
        let capture = try #require(model.runtime.tess as? TessCaptureEngine)
        #expect(!capture.claudeInline, "the app leaves the phone's misses to the live Tess")
        let keys = InMemoryKeychain(key)
        capture.model = nil
        capture.claude = ClaudeTessModel(
            keys: keys,
            ledger: TessUsageLedger(store: model.store, classes: model.classes),
            flags: ClaudeMissFlags()
        ) { true }
        model.tessLive = TessLive(engine: model.engine, keys: keys, asksClaude: { true },
                                  router: BrainRouter(hedgeAfter: .seconds(1), sleep: { _ in
                                      try? await Task.sleep(for: .seconds(3600))
                                  }) { $0 == .haiku ? brain : nil })
        let stage = BridgeStage()
        stage.model = model
        return (model, stage)
    }

    private func isShown(_ text: String, on stage: BridgeStage) async -> Bool {
        for _ in 0 ..< 600 {
            if stage.tessModel.lines.contains(where: { $0.text.contains(text) }) {
                return true
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    private func kept(_ model: AppModel) throws -> Int {
        try model.store.objects(of: #require(model.classDef(.note))).filter { model.store.isKeptToSort($0) }.count
    }

    @Test func aQuestionTypedOnHomeReachesHerAndIsNotKeptAsANote() async throws {
        let brain = TessLayerSavesOnceTests.OneLineBrain("Better than the week before")
        let (model, stage) = try home(brain)
        stage.tessHeard("how did bench go last week")
        #expect(await isShown("Better than the week before", on: stage))
        #expect(brain.requests.count == 1)
        #expect(try kept(model) == 0)
    }

    @Test func whenSheCantBeReachedHisWordsAreKept() async throws {
        let brain = TessLayerSavesOnceTests.OneLineBrain(nil)
        let (model, stage) = try home(brain)
        stage.tessHeard("how did bench go last week")
        #expect(await isShown("kept to sort later", on: stage))
        #expect(try kept(model) == 1)
    }

    @Test func withoutAKeyItIsKeptAndNobodyIsAsked() async throws {
        let brain = TessLayerSavesOnceTests.OneLineBrain("never")
        let (model, stage) = try home(brain, key: nil)
        stage.tessHeard("how did bench go last week")
        #expect(await isShown("kept to sort later", on: stage))
        #expect(brain.requests.isEmpty)
        #expect(try kept(model) == 1)
    }
}
