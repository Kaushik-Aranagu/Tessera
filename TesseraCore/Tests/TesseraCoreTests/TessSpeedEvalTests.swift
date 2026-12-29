import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// How long Tess's main chat takes to start answering, call by call, and how much of each call came from Claude's
/// cache:
/// a few lookups over the made-up test world, asked from a screen as the phone asks them. It does nothing unless
/// `TESSERA_SPEED_EVAL=1` (scripts/ai/chat-speed.sh sets it). A dry run asks a scripted brain and sends nothing.
///
/// Money: this run stops for good at `TESSERA_SPEED_CENTS`. The test store's ledger starts with everything above that
/// already spent, so the Door refuses the call that could pass it before it is sent.
@MainActor
struct TessSpeedEvalTests {
    /// Three plain lookups, one sum, and four that need more than one look or a second turn.
    static let ids = [
        "lookUp/best-bench-5",
        "count/workouts-sep",
        "when/first-140-deadlift",
        "math/groceries-sep-vs-aug",
        "twoSteps/dinner-before-best-squat",
        "acrossRooms/shortest-sleep-week",
        "acrossRooms/sleep-best-squat-week",
        "followUp/turkey-chili-sep",
    ]

    struct Call: Codable {
        var brain: String
        var outcome: String
        var firstMs: Int?
        var totalMs: Int
        var input: Int
        var cacheRead: Int
        var cacheWrite: Int
        var output: Int
        var costNano: Int64
        /// Dry only: what a live call would send, in bytes, and its tools.
        var bytes: Int?
        var tools: [String]?
    }

    struct Row: Codable {
        var id: String
        var pass: Int
        var reply: String
        var isRight: Bool?
        var firstWordMs: Int?
        var totalMs: Int
        var tools: [String]
        var calls: [Call]
    }

    @Test func speed() async throws {
        let env = ProcessInfo.processInfo.environment
        guard env["TESSERA_SPEED_EVAL"] == "1" else { return }
        let isDry = env["TESSERA_SPEED_DRY"] == "1"
        let out = try #require(env["TESSERA_SPEED_OUT"])
        let cents = try #require(env["TESSERA_SPEED_CENTS"].flatMap(Double.init))
        try #require(cents > 0 && cents <= 100)
        let month = TessSpendFile.monthKey(.now, calendar: .current)
        var allowance = Int64(cents * 10_000_000)
        if !isDry {
            try #require(env["TESSERA_SPEED_YES"]?.hasPrefix("cmsg_") == true, "a live run needs his yes")
            let phone = try #require(env["TESSERA_SPEED_PHONE_SPENT"].flatMap(Double.init))
            allowance = min(allowance, TessLiveEvalTests.allowanceNano(
                phoneSpentDollars: phone,
                runnerSpentNano: TessLiveEvalTests.readLedger(TessLiveEvalTests.ledgerURL)[month] ?? 0
            ))
            try #require(allowance > 0)
        }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tess-speed-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let storeURL = folder.appendingPathComponent("tessera.sqlite")
        let store = try ObjectStore(context: TesseraContext(url: storeURL))
        let classes = try store.prepareCatalog()
        let engine = ActionEngine(store: store, classes: classes)
        let world = EvalWorld.make(.small)
        try EvalWorldSeeder.seed(world, into: engine)
        try #require(TestStore.allowsClaude(store))
        let ledger = TessUsageLedger(store: store, classes: classes)
        ledger.record(use: .question, model: "claude-haiku-5-5", input: 0, output: 0,
                      costNano: TessUsageLedger.capNano - allowance, latency: 0, outcome: "works", requestID: nil)
        let moment = EvalWorld.now
        let before = ledger.monthTotal(now: moment)

        let trace = RunTrace(url: TestStoreFiles.trace(of: storeURL))
        let keys = TessUsageLedgerKeys.make()
        // Dry: two looks at the data and then words, for each ask, which is about what a live ask does.
        let look = Data(#"{"from":"set","limit":5}"#.utf8)
        let scripted = ScriptedBrain(.haiku, rounds: (0 ..< 60).map { round in
            round % 3 == 2 ? [.text("Done")] : [.toolUse(id: "t\(round)", name: "query", input: look),
                                                .done(BrainUsage(), stop: "tool_use")]
        })
        let router = BrainRouter { id in
            if isDry {
                return id == .haiku || id == .sonnet ? scripted : nil
            }
            switch id {
            case .haiku: return ClaudeBrain(model: .haiku, keys: keys)
            case .sonnet: return ClaudeBrain(model: .sonnet, keys: keys)
            // No Opus: this measures speed, and it is the dearest.
            default: return nil
            }
        }
        let door = Door(ledger: ledger, sentLog: TessSentLog(store: store, classes: classes), trace: trace,
                        router: router, policy: { .lab }, asksClaude: { true })
        door.now = { moment }
        engine.now = { moment }
        engine.zone = { EvalWorld.calendar.timeZone }
        let conversation = TessConversation(store: store, classes: classes)
        let run = TessRun(door: door, engine: engine, conversation: conversation,
                          runs: TessRunStore(url: folder.appendingPathComponent("runs.json")))
        run.now = { moment }

        let key = EvalWorldKey(world)
        let all = Dictionary(key.questions().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let questions = try Self.ids.map { try #require(all[$0], "\($0) isn't in the world") }
        var rows: [Row] = [], recorded: Int64 = 0
        // Twice: the second time is what he feels once the day has started.
        for pass in 1 ... 2 {
            for question in questions {
                guard ledger.monthTotal(now: moment) - before < allowance else { break }
                _ = conversation.clear()
                await trace.clear()
                let sentBefore = scripted.requestsSeen.count
                var reply = "", first: Int?
                let clock = ContinuousClock(), started = clock.now
                for turn in question.turns {
                    let frame = TessFrame(room: "bridge", now: moment)
                    for await event in run.ask(turn, frame: frame) {
                        switch event {
                        case .words: first = first ?? TessLiveEvalTests.milliseconds(clock.now - started)
                        case let .finished(text), let .failed(text): reply = text
                        default: break
                        }
                    }
                }
                let total = TessLiveEvalTests.milliseconds(clock.now - started)
                let spans = await trace.all()
                let tools: [String] = spans.filter { $0.kind == .tool }.map(\.name)
                var calls = spans.filter { $0.kind == .brain }.map {
                    Call(brain: $0.brain ?? "", outcome: $0.outcome, firstMs: $0.ttftMs, totalMs: $0.totalMs,
                         input: $0.inTokens, cacheRead: $0.cacheReadTokens, cacheWrite: $0.cacheWriteTokens,
                         output: $0.outTokens, costNano: $0.costNano)
                }
                if isDry {
                    for (index, sent) in scripted.requestsSeen.dropFirst(sentBefore).enumerated()
                        where index < calls.count
                    {
                        calls[index].bytes = try ClaudeBrain.body(for: sent, model: .haiku, stream: true).count
                        calls[index].tools = sent.tools.map(\.name)
                    }
                }
                rows.append(Row(id: question.id, pass: pass, reply: reply,
                                isRight: isDry ? nil : key.score(question, reply: reply, toolsCalled: tools).passed,
                                firstWordMs: first, totalMs: total, tools: tools, calls: calls))
                if !isDry {
                    recorded = try TessLiveEvalTests.addToLedger(
                        TessLiveEvalTests.ledgerURL, month: month,
                        spent: max(0, ledger.monthTotal(now: moment) - before), recorded: recorded
                    )
                }
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(rows)
        try #require(!looksLikeClaudeKey(String(decoding: data, as: UTF8.self)))
        try data.write(to: URL(fileURLWithPath: out), options: .atomic)
        print("CHAT-SPEED \(rows.count) asks, spent \(max(0, ledger.monthTotal(now: moment) - before)) nano")
    }
}
