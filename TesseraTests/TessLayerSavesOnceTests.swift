import Foundation
@testable import Tessera
import TesseraCore
import TesseraTess
import Testing

/// Something said in Tess's layer is stored once, whoever answered it: the engine saves an ask that reached it, and
/// the layer saves only what the engine didn't.
@MainActor
struct TessLayerSavesOnceTests {
    /// Answers every request with one line, or breaks, and keeps what it was sent.
    final class OneLineBrain: Brain, @unchecked Sendable {
        let id = BrainID.haiku
        let line: String?
        private let lock = NSLock()
        private var sent: [BrainRequest] = []

        init(_ line: String?) {
            self.line = line
        }

        var isAvailable: Bool {
            get async { true }
        }

        var requests: [BrainRequest] {
            lock.withLock { sent }
        }

        func warm(_: BrainRequest) async -> BrainWarm? {
            nil
        }

        func stream(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, any Error> {
            lock.withLock { sent.append(request) }
            return AsyncThrowingStream { continuation in
                if let line {
                    continuation.yield(.text(line))
                    continuation.finish()
                } else {
                    continuation.finish(throwing: URLError(.notConnectedToInternet))
                }
            }
        }
    }

    let store = ObjectStore.open(inMemory: true)
    let classes: [SystemCatalog.Key: ClassDef]
    let engine: ActionEngine

    init() throws {
        classes = try store.prepareCatalog()
        engine = ActionEngine(store: store, classes: classes)
    }

    func live(_ brain: OneLineBrain) -> TessLive {
        TessLive(engine: engine, keys: InMemoryKeychain("sk-ant-test-not-a-real-key"), asksClaude: { true },
                 router: BrainRouter(hedgeAfter: .seconds(1), sleep: { _ in
                     try? await Task.sleep(for: .seconds(3600))
                 }) { $0 == .haiku ? brain : nil })
    }

    /// What Bridge does with typed or spoken words.
    func say(_ words: String, in layer: TessLayerModel, to live: TessLive) async {
        let asked = Date()
        layer.hear(words, at: asked, stored: false)
        let answer = await live.ask(words)
        layer.answer(answer.line, to: words, at: asked, saved: answer.saved, by: .claude)
    }

    func reopened(_ layer: TessLayerModel) -> [String] {
        layer.close()
        layer.open(engine: engine, classes: classes, facts: nil)
        return layer.lines.map(\.text)
    }

    @Test func anAnsweredAskIsStoredOnceAndSentOnce() async {
        let brain = OneLineBrain("You did 3 sets")
        let live = live(brain)
        let layer = TessLayerModel()
        layer.open(engine: engine, classes: classes, facts: nil)
        await say("how many sets today", in: layer, to: live)
        #expect(reopened(layer) == ["how many sets today", "You did 3 sets"])
        // The next ask carries the first one once.
        await say("and yesterday", in: layer, to: live)
        let texts = (brain.requests.last?.messages ?? []).map { String(describing: $0) }
        #expect(texts.count(where: { $0.contains("how many sets today") }) == 1)
        #expect(texts.count(where: { $0.contains("and yesterday") }) == 1)
        #expect(reopened(layer).count == 4)
    }

    @Test func aFailedAskKeepsBothLinesOnce() async {
        let live = live(OneLineBrain(nil))
        let layer = TessLayerModel()
        layer.open(engine: engine, classes: classes, facts: nil)
        await say("how many sets today", in: layer, to: live)
        #expect(live.lastSaved == TessLive.Saved(question: true, reply: false))
        let lines = reopened(layer)
        #expect(lines.count == 2 && lines.first == "how many sets today")
    }

    @Test func whatThePhoneAnsweredByItselfIsStoredByTheLayer() {
        let layer = TessLayerModel()
        layer.open(engine: engine, classes: classes, facts: nil)
        let asked = Date()
        layer.hear("oat milk", at: asked, stored: false)
        layer.answer("Oat milk, on Groceries", to: "oat milk", at: asked, saved: TessLive.Saved(), by: .phone)
        #expect(reopened(layer) == ["oat milk", "Oat milk, on Groceries"])
    }
}
