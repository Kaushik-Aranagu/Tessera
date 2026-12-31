import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// Plain questions about what he keeps, most said as they are dictated, without a question mark. She must answer in words:
/// a question never becomes something he did.
extension TrackEvalCorpus {
    static let questions: [Case] = [
        "Did I water the fern and the orchid today", "Have the fern and the orchid been watered",
        "Did I have a latte this morning", "Do the fern and the orchid need water", "Tell me if the fern needs water",
        "Can you check when I watered the orchid", "Had I already had an espresso today",
        "Was the fern watered yesterday", "How many coffees have I had today", "Is it time to water the orchid again",
    ].map { sentence in
        Case(sentence: sentence, want: "said", check: { result, engine in
            if let written = written(in: engine) { return written }
            guard case let .said(text) = result, !text.isEmpty else { return "she didn't answer in words" }
            return problem(in: text)
        }, words: "I can't see that from here, open Plants to check")
    }

    /// What a question put into his coffee or his plants, or nil.
    static func written(in engine: ActionEngine) -> String? {
        let store = engine.store
        if let coffee = store.classDef(named: "Coffee"), !store.objects(of: coffee).isEmpty { return "a coffee was logged" }
        guard let plant = store.classDef(named: "Plant") else { return "his plants are gone" }
        let things = store.objects(of: plant)
        guard things.count == 2 else { return "there are \(things.count) plants" }
        let fields = TrackedKind.details(of: plant).map(\.key)
        return things.contains { thing in fields.contains { store.value($0, of: thing) != nil } } ? "a plant was changed" : nil
    }
}

extension TrackLiveEvalTests {
    @Test func theDryRunAnswersEveryQuestionAndWritesNothing() async throws {
        let rows = try await Self.run(model: .haiku, door: { try DoorRig(brains: [.haiku: $0]).door },
                                      cases: TrackEvalCorpus.questions)
        #expect(rows.count == 10 && rows.allSatisfy { $0.problem == nil && $0.got == "said" }, "\(rows)")
        // The check sees a log when there is one.
        let engine = try Self.startEngine()
        #expect(TrackEvalCorpus.written(in: engine) == nil)
        try engine.perform(LogThing(kind: "Plant", thing: "Fern", values: ["Last watered": "today"]), by: .tess)
        #expect(TrackEvalCorpus.written(in: engine) == "a plant was changed")
    }
}
