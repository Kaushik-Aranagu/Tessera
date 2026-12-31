import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// "Undo", said or typed to Tess, does what a tap on Undo does and is never kept as a note.
@MainActor
struct SaidUndoTests {
    let store = ObjectStore.open(inMemory: true)
    let engine: ActionEngine

    init() throws {
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
    }

    @Test(arguments: [
        "undo", "Undo.", "undo that", "Undo it please", "undo the last one", "take that back", "Take it back!",
        "take back that", "put it back", "reverse that", "Hey Tess, undo that", "no, undo", "oops, take that back",
        "can you undo that?",
    ])
    func theseAreAnUndo(_ words: String) {
        #expect(SaidUndo.isSaid(words))
    }

    @Test(arguments: [
        "undo the bench set", "undo that and add milk", "take back the library books", "put the milk back", "undone",
        "did you undo that", "how do I undo", "take the bins back", "cancel that", "no", "please", ""
    ])
    func theseAreNot(_ words: String) {
        #expect(!SaidUndo.isSaid(words))
    }

    private func say(_ words: String) async -> TessCapture {
        let tess = TessCaptureEngine(engine: engine)
        return await tess.capture(words, context: TessContext(commitImmediately: true))
    }

    @Test func itTakesBackTheLastChangeAndThenSaysThereIsNone() async throws {
        let first = try engine.perform(CreateTask(title: "Mail forms"), by: .user).record
        let second = try engine.perform(CreateTask(title: "Call the bank"), by: .user).record
        let notes = try store.objects(of: #require(engine.classes[.note])).count
        #expect(await say("undo").line.hasSuffix(", taken back"))
        #expect(second.state == .undone && first.state == .committed)
        _ = await say("take that back")
        #expect(first.state == .undone)
        let none = await say("undo that")
        #expect(none.line == "Nothing to undo" && none.records.isEmpty)
        #expect(try store.objects(of: #require(engine.classes[.note])).count == notes)
    }

    @Test func aPaymentReadsReversedWithNoNameOrAmount() throws {
        let bill = try engine.perform(AddBill(name: "Rent", amount: "900", day: 3), by: .user).output
        let paid = try engine.perform(PayBill(bill: bill.id), by: .user).record
        let done = try #require(SaidUndo.takeBack(engine: engine))
        #expect(done.isBack && done.line == "Bill paid, reversed" && paid.state == .undone)
    }

    @Test func theThingComesFirst() {
        func line(_ sentence: String) -> String {
            SaidUndo.line(for: UndoEntry(id: UUID(), sentence: sentence, at: .now, isRecent: true, isMoney: false))
        }
        #expect(line("Tacos, 7 added") == "Tacos, taken back")
        #expect(line("Moved Limes to To get") == "Moved Limes to To get, taken back")
    }
}
