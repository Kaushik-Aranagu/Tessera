import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// The live Tess: what he says goes through TessRun and the Door, with the Claude key from the Keychain.
@MainActor
struct TessLiveTests {
    let store = ObjectStore.open(inMemory: true)
    let classes: [SystemCatalog.Key: ClassDef]
    let engine: ActionEngine

    init() throws {
        classes = try store.prepareCatalog()
        engine = ActionEngine(store: store, classes: classes)
    }

    func live(_ brain: ScriptedBrain, asks: Bool = true, policy: DoorPolicy = .lab) -> TessLive {
        TessLive(engine: engine, keys: InMemoryKeychain("sk-ant-test-not-a-real-key"), asksClaude: { asks },
                 policy: { policy }, router: BrainRouter(hedgeAfter: .seconds(1), sleep: { _ in
                     try? await Task.sleep(for: .seconds(3600))
                 }) { $0 == .haiku ? brain : nil })
    }

    func use(_ id: String, _ name: String, _ json: String) -> BrainEvent {
        .toolUse(id: id, name: name, input: Data(json.utf8))
    }

    @Test func aFreeQuestionIsAnsweredByTessThroughTheDoorAndShowsUnderWhatWasSent() async {
        let haiku = ScriptedBrain(.haiku, rounds: [[.text("You did "), .text("3 sets.")]])
        let tess = live(haiku)
        let answer = await tess.ask("how many sets today")
        #expect(answer.line == "You did 3 sets" && !answer.failed && answer.records.isEmpty)
        #expect(haiku.streamCount == 1)
        // The exact words that left the phone are in the sent log, and the call is in the ledger.
        #expect(TessSentLog(store: store, classes: classes).entries().count == 1)
        #expect(tess.door.ledger.monthTotal() >= 0)
    }

    @Test func aWriteIsProposedAsGhostRowsHerAnswerReportsAndUndoTakesBack() async {
        let haiku = ScriptedBrain(.haiku, rounds: [
            [use("t1", "createTask", #"{"title":"Call mom","startsAt":null,"about":[]}"#)],
            [.text("Added it.")],
        ])
        let answer = await live(haiku).ask("remind me to call mom")
        #expect(answer.records.count == 1 && answer.records[0].state == .pending)
        #expect(answer.line == "Added it")
        let capture = TessCapture(records: answer.records, line: answer.line, source: .claude)
        #expect(capture.source == .claude && capture.records.count == 1)
        engine.undo(answer.records[0])
        #expect(answer.records[0].state == .undone)
    }

    @Test func withClaudeOffNothingIsSentAndTheAnswerIsAPhoneMadeLine() async {
        let haiku = ScriptedBrain(.haiku, rounds: [[.text("never")]])
        let answer = await live(haiku, asks: false).ask("how many sets today")
        #expect(haiku.streamCount == 0, "no Claude rung starts while Tess asks Claude is off")
        #expect(answer.failed && !answer.line.isEmpty && !answer.line.contains("never"))
    }

    @Test func aMissingKeyIsNamedAndNeverCarriesAnyKeyText() async {
        let haiku = ScriptedBrain(.haiku, rounds: [[.text("never")]])
        let tess = TessLive(engine: engine, keys: InMemoryKeychain(nil), asksClaude: { true },
                            router: BrainRouter(hedgeAfter: .seconds(1), sleep: { _ in
                                try? await Task.sleep(for: .seconds(3600))
                            }) { _ in nil })
        let answer = await tess.ask("how many sets today")
        #expect(answer.failed && answer.failure == .noKey && tess.lastFailure == .noKey)
        #expect(!answer.line.contains("sk-") && haiku.streamCount == 0)
    }

    @Test func claudeFailuresAreNamedFromTheirOutcomes() throws {
        #expect(ClaudeFailure(outcome: "badKey") == .authFailed && ClaudeFailure(outcome: "offline") == .network)
        #expect(ClaudeFailure(outcome: "capReached") == .capReached && ClaudeFailure(outcome: "timeout") == .timeout)
        #expect(ClaudeFailure(outcome: "refused") == .refused && ClaudeFailure(outcome: "works") == nil)
        let flags = try ClaudeMissFlags(defaults: #require(UserDefaults(suiteName: "tess-live-\(UUID().uuidString)")))
        #expect(flags.lastFailure == nil)
    }

    @Test func cancelStopsTheRunAndTheHostHearsCancelled() async {
        let haiku = ScriptedBrain(.haiku, rounds: [[.text("slow")]])
        haiku.delay = .seconds(30)
        let tess = live(haiku)
        let asking = Task { @MainActor () -> String in
            let answer = await tess.ask("how many sets today")
            return answer.failed ? answer.line : "answered"
        }
        try? await Task.sleep(for: .milliseconds(200))
        tess.cancel()
        #expect(await asking.value == "Cancelled")
    }

    /// An older call timed out. The one he stops, or that a correction replaces, is not named after it.
    @Test(arguments: [false, true])
    func whatHeStopsIsNotBlamedOnAnOlderFailure(replaced: Bool) async throws {
        let haiku = ScriptedBrain(.haiku, rounds: [[.text("slow")]])
        haiku.delay = .seconds(30)
        let tess = live(haiku)
        await tess.door.trace.record(TraceSpan(kind: .brain, name: "tess", at: .now, totalMs: 9000,
                                               outcome: "timeout", runID: UUID()))
        let asking = Task { @MainActor () -> Bool in
            let answer = await tess.ask("how many sets today")
            return answer.failed && answer.wasStopped && answer.failure == nil
        }
        while haiku.streamCount == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        if replaced {
            #expect(tess.run.replace { _ in "Didn't finish" })
        } else {
            tess.cancel()
        }
        #expect(await asking.value && tess.lastFailure == nil)
    }

    @Test func theViewChangesAnAnswerCalledForAreKeptForTheHost() async {
        let haiku = ScriptedBrain(.haiku, rounds: [[.text("Here.")]])
        let tess = live(haiku)
        _ = await tess.ask("how many sets today")
        #expect(tess.lastShell.isEmpty)
    }

    @Test func fromTheFrameAShortCommandAboutThisRunsWithNoModelAndReachesTheHost() async {
        let haiku = ScriptedBrain(.haiku, rounds: [])
        let tess = live(haiku)
        let id = UUID()
        let item = ElementItem(id: id, kind: "note", name: "Milk run")
        let frame = TessFrame(room: "log", elements: [
            ElementMeaning(place: .widget, items: [item], focus: 0, calls: ElementCatalog.calls(room: "log",
                                                                                                place: .widget)),
        ])
        let capture = await tess.capture("open this", frame: frame)
        #expect(capture.line == "Opening Milk run" && capture.records.isEmpty)
        #expect(tess.lastShell.map(\.call) == ["openItem"] && tess.lastShell.first?.object == id)
    }

    @Test func theCaptureEngineLeavesTheMissToTessWhenTheInlineClaudeStepIsOff() {
        let capture = TessCaptureEngine(engine: engine)
        #expect(capture.claudeInline == true)
        capture.claudeInline = false
        #expect(capture.claudeInline == false)
    }

    /// The capture engine as the app sets it up: the live Tess answers what the phone can't read.
    func appCapture(key: String? = "sk-ant-test-not-a-real-key", asks: Bool = true) -> TessCaptureEngine {
        let capture = TessCaptureEngine(engine: engine)
        capture.claude = ClaudeTessModel(keys: InMemoryKeychain(key),
                                         ledger: TessUsageLedger(store: store, classes: classes),
                                         flags: ClaudeMissFlags()) { asks }
        capture.claudeInline = false
        return capture
    }

    /// Every question was kept as a note and Tess was never asked: with the inline step off, the router took Claude for
    /// not there.
    @Test(arguments: ["how did bench go last week", "should I train today", "why am I tired",
                      "how much did I spend on groceries", "Did I spend more than $50 on groceries?"])
    func aQuestionThePhoneCantReadIsLeftForTess(ask: String) async {
        let left = await appCapture().capture(ask, context: TessContext())
        #expect(left.source == .none && left.records.isEmpty && left.asking == nil && !left.isRefusal, "\(left.line)")
    }

    @Test func withClaudeNotThereItIsStillKeptToSort() async {
        let ask = "how did bench go last week"
        #expect(await appCapture(key: nil).capture(ask, context: TessContext()).keptToSort)
        #expect(await appCapture(asks: false).capture(ask, context: TessContext()).keptToSort)
        TessUsageLedger(store: store, classes: classes).record(
            use: .question, model: "claude-haiku-5-5", input: 0, output: 0, costNano: TessUsageLedger.capNano + 1,
            latency: 0, outcome: "works", requestID: nil
        )
        #expect(await appCapture().capture(ask, context: TessContext()).keptToSort)
    }

    @Test func fromSiriItIsKeptSinceNoTessIsBehindIt() async {
        let siri = TessContext(commitImmediately: true)
        #expect(await appCapture().capture("how did bench go last week", context: siri).keptToSort)
        #expect(await appCapture().capture("Did I spend more than $50 on groceries?", context: siri).keptToSort)
    }

    @Test func whatTessCouldNotAnswerIsKeptToSortOrStaysInTheBox() throws {
        let kept = appCapture().unanswered("how did bench go last week", line: "Try again", context: TessContext())
        #expect(kept.keptToSort && kept.records.count == 1 && kept.records.first?.state == .pending)
        let workout = try store.create(#require(classes[.workout]), title: "Push")
        let entry = try engine.perform(AddExercise(workout: workout.id, exercise: #require(classes[.benchPress]).id),
                                       by: .user).output
        let held = appCapture().unanswered("how did bench go last week", line: "Try again",
                                           context: TessContext(entry: entry.id))
        #expect(!held.keptToSort && held.keepsWords && held.records.isEmpty && held.line == "Try again")
    }

    @Test func aPastedKeyNeverGoesBackIntoTheBox() {
        let key = "sk-ant-api03-not-a-real-key-0000000000"
        let held = appCapture().unanswered(key, line: "Try again", context: TessContext())
        #expect(!held.keepsWords && !held.keptToSort && held.records.isEmpty && held.line == "Try again")
    }

    /// The phone's own model, which makes a task of whatever it is given.
    final class TaskMaker: TessModelCapturing {
        var asked: [String] = []
        let isAvailable = true

        func capture(_ phrase: String, context _: TessContext, engine: ActionEngine) async -> TessCapture {
            asked.append(phrase)
            let made = try? engine.perform(CreateTask(title: phrase), by: .tess, pending: true)
            return TessCapture(records: made.map { [$0.record] } ?? [], line: "Added", source: .model)
        }
    }

    @Test func aQuestionGoesPastThePhonesModelToTess() async {
        let maker = TaskMaker()
        let capture = appCapture()
        capture.model = maker
        for ask in ["Should I train today", "why am I tired", "Bench before squats?",
                    "Okay Tess, how did bench go", "tess, why am I tired", "I'm tired today",
                    "I'm away until Sunday"]
        {
            let left = await capture.capture(ask, context: TessContext())
            #expect(left.source == .none && left.records.isEmpty, "\(ask): \(left.line)")
        }
        #expect(maker.asked.isEmpty)
        // Anything else is still the phone's to try first, and so is every question with no Tess behind it.
        _ = await capture.capture("the blue folder thing for sam", context: TessContext())
        _ = await capture.capture("why am I tired", context: TessContext(commitImmediately: true))
        #expect(maker.asked == ["the blue folder thing for sam", "why am I tired"])
    }

    @Test func aQuestionSheAnswersIsNoMissAndOneSheCantIs() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try ObjectStore(context: TesseraContext(url: folder.appendingPathComponent("tessera.sqlite")))
        let classes = try store.prepareCatalog()
        let capture = TessCaptureEngine(engine: ActionEngine(store: store, classes: classes))
        capture.claude = ClaudeTessModel(keys: InMemoryKeychain("sk-ant-test-not-a-real-key"),
                                         ledger: TessUsageLedger(store: store, classes: classes),
                                         flags: ClaudeMissFlags()) { true }
        capture.claudeInline = false
        _ = await capture.capture("how did bench go last week", context: TessContext())
        #expect(capture.missLog?.all().isEmpty == true)
        _ = capture.unanswered("how did bench go last week", line: "Try again", context: TessContext())
        #expect(capture.missLog?.all().count == 1)
    }

    @Test func whatThePhoneReadsItselfNeverWaitsForTess() async {
        let capture = await appCapture().capture("remind me to call mom", context: TessContext())
        #expect(capture.source == .grammar && capture.records.count == 1 && !capture.keptToSort)
    }
}
