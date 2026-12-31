import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// What is tried to bring her first word sooner, and that nothing changes while it is off.
@MainActor
struct TessPaceTests {
    let helper = TessRunTests()
    let frame = ElementLooksTests().deckFrame()
    static let plainAsks = [
        "how many sets did I do last week",
        "what did I bench on friday",
        "what is first on my list",
    ]

    private func collect(_ events: AsyncStream<TessRunEvent>) async {
        for await _ in events {}
    }

    private func run(_ asks: [String], pace: TessPace) async throws -> [BrainRequest] {
        let haiku = ScriptedBrain(.haiku, rounds: [])
        let rig = try helper.rig([.haiku: haiku])
        rig.run.pace = pace
        for ask in asks {
            await collect(rig.run.ask(ask, frame: frame))
        }
        return haiku.requestsSeen
    }

    private func says(_ request: BrainRequest, _ line: String) -> Bool {
        "\(request.messages)".contains(line.prefix(40))
    }

    @Test func offChangesNothing() async throws {
        let sent = try await run(Self.plainAsks, pace: TessPace())
        try #require(sent.count == 3)
        #expect(sent.allSatisfy { $0.effort == .medium && !says($0, TessPace.atOnceLine) })
        for (ask, request) in zip(Self.plainAsks, sent) {
            #expect(request.tools.map(\.name) == ToolPicker.pick(ask, frame: frame, agent: .tess).tools)
        }
    }

    @Test func steadyToolsAreTheSameForEveryPlainAsk() async throws {
        let sent = try await run(Self.plainAsks, pace: TessPace(steadyTools: true))
        try #require(sent.count == 3)
        #expect(Set(sent.map { $0.tools.map(\.name) }).count == 1)
        let names = sent[0].tools.map(\.name)
        #expect(names.count <= ToolPicker.maxTools && names.contains(TessZoomTool.name))
        #expect(ToolPicker.reads.allSatisfy(names.contains))
        // How paths look goes along only when the ask is about his past.
        #expect(says(sent[0], TessZoomTool.contentsLine) && !says(sent[2], TessZoomTool.contentsLine))
    }

    /// The calls his words name, and the asks with tools of their own, never lose them to the one set.
    @Test func steadyToolsNeverDropWhatHeNamed() {
        for ask in ["how do I start a workout from here", "start the workout and tell me what is first",
                    "I don't like this dial, what would be better here", "move all my tasks to friday"]
        {
            let usual = ToolPicker.pick(ask, frame: frame, agent: .tess)
            let steady = ToolPicker.pick(ask, frame: frame, agent: .tess, steady: true)
            #expect(steady.matched == usual.matched && steady.bound == usual.bound && steady.plan == usual.plan)
            let owned = Set(usual.tools).intersection(LookWords.calls.union([TessGuide.name, RehearseFlags.tool])
                .union(usual.matched))
            #expect(owned.isSubset(of: steady.tools), "\(ask): \(steady.tools)")
        }
    }

    @Test func sheIsToldToLookEverythingUpAtOnce() async throws {
        let sent = try await run([Self.plainAsks[0]], pace: TessPace(looksUpAtOnce: true))
        let request = try #require(sent.first)
        #expect(says(request, TessPace.atOnceLine))
        // It rides with the ask, so the kept start stays the same.
        #expect(!"\(request.system)".contains("ask for all of them together"))
    }

    @Test func aPlainAskRunsAtLowEffortFromFirstCallToLast() async throws {
        let look = [BrainEvent.toolUse(id: "t1", name: "query", input: Data(#"{"from":"set","limit":5}"#.utf8)),
                    .done(BrainUsage(), stop: "tool_use")]
        let haiku = ScriptedBrain(.haiku, rounds: [look, [.text("Four sets")]])
        let rig = try helper.rig([.haiku: haiku])
        rig.run.pace = TessPace(thinksLess: true)
        await collect(rig.run.ask(Self.plainAsks[0], frame: frame))
        #expect(haiku.requestsSeen.map(\.effort) == [.low, .low])
        // An open question keeps its effort, and so does a call that is only confirmed.
        #expect(rig.run.pace.plan(.open) == .open)
        #expect(rig.run.pace.plan(ToolPicker.forced("completeTask")).effort == .medium)
    }

    /// The warm-up is worth its price only when his next ask starts the very same way.
    @Test(arguments: [TessPace(), TessPace(steadyTools: true, looksUpAtOnce: true, thinksLess: true)])
    func theWarmUpStartsLikeHisNextAsk(pace: TessPace) async throws {
        let haiku = ScriptedBrain(.haiku, rounds: [])
        let rig = try helper.rig([.haiku: haiku])
        rig.run.pace = pace
        #expect(await rig.run.warmUp(.layerOpened, frame: frame, lowPower: false) != nil)
        await collect(rig.run.ask("what is first on my list", frame: frame))
        let warm = try #require(haiku.warmSeen.first), asked = try #require(haiku.requestsSeen.first)
        #expect(warm.tools == asked.tools && warm.system == asked.system && warm.effort == asked.effort)
        #expect(warm.toolChoice == asked.toolChoice && warm.thinking == asked.thinking)
        #expect("\(warm.cacheAfter)" == "\(asked.cacheAfter)")
        // The same start again is not paid for twice; without a frame the tools are others, so that one is.
        #expect(await rig.run.warmUp(.layerOpened, frame: frame, lowPower: false) == nil)
        #expect(await rig.run.warmUp(.layerOpened, lowPower: false) != nil && haiku.warmCount == 2)
    }
}
