import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// How he is ("I'm tired today") is talk for Tess, never a task; a plan said the same way still is one.
@MainActor
struct TalkNotTaskTests {
    let store = ObjectStore.open(inMemory: true)
    let engine: ActionEngine
    let now = Date(timeIntervalSince1970: 1_792_000_000)

    init() throws {
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
    }

    func read(_ phrase: String) -> TessGrammar.Parse? {
        TessGrammar(store: store, classes: engine.classes).parse(phrase, context: TessContext(now: now))
    }

    func isTask(_ phrase: String) -> Bool {
        if case .task = read(phrase) {
            true
        } else {
            false
        }
    }

    /// The small model on the phone, eager to file anything as a task.
    struct EagerPhoneModel: TessModel {
        var route: OpRoute = .onDevice
        var modelName: String? = "apple-on-device"
        func isAvailable(for use: TessUse) -> Bool {
            use == .capture
        }

        func run(_ request: TessRequest, engine: ActionEngine) async -> TessResult {
            guard let record = try? engine.perform(CreateTask(title: request.text), by: .tess, pending: true).record
            else { return .missed }
            return .handled(TessCapture(records: [record], line: "Added", source: .model))
        }
    }

    @Test(arguments: ["I'm away until Sunday", "I\u{2019}m away until Sunday", "I'm tired today", "i am so tired today",
                      "I'm off work tomorrow", "I'm in Boston until friday", "I feel great today",
                      "I'm travelling on Friday", "we're away until sunday"])
    func howHeIsIsNoTask(_ phrase: String) {
        #expect(TessGrammar.isTalk(phrase) && read(phrase) == nil)
    }

    @Test(arguments: ["I'm meeting Dana friday", "I'm due at the dentist monday", "I'm at the dentist friday 3pm",
                      "call mum sunday", "remind me I'm away until sunday"])
    func aPlanStaysATask(_ phrase: String) {
        #expect(!TessGrammar.isTalk(phrase) && isTask(phrase))
    }

    /// The day after "until" is when it ends, so it is never a task that day called "Hold the mail until".
    @Test func aTitleNeverStopsAtUntil() {
        #expect(!isTask("hold the mail until friday"))
    }

    /// With the live Tess behind the router, talk is left for her: nothing is made or kept, so she is asked.
    @Test func talkIsLeftForTheLiveTess() async {
        let tess = TessCaptureEngine(engine: engine)
        var router = TessRouter(engine: engine, models: [GrammarTessModel(capture: tess), EagerPhoneModel()])
        router.tessIsNext = true
        for phrase in ["I'm tired today", "I'm away until Sunday"] {
            let request = TessRequest(text: phrase, context: TessContext(now: now), use: .capture)
            let talk = await router.run(request)
            #expect(talk.source == .none && talk.records.isEmpty && !talk.keptToSort)
        }
        #expect(engine.pendingRecords().isEmpty)
    }

    @Test func thePhoneModelNeverFilesTalk() async throws {
        let tess = TessCaptureEngine(engine: engine)
        let router = TessRouter(engine: engine, models: [GrammarTessModel(capture: tess), EagerPhoneModel()])
        let context = TessContext(now: now)
        let talk = await router.run(TessRequest(text: "I'm tired today", context: context, use: .capture))
        let taskClass = try #require(engine.classes[.task])
        #expect(store.objects(of: taskClass).isEmpty && talk.keptToSort)
        _ = await router.run(TessRequest(text: "ring the gym about chalk", context: context, use: .capture))
        #expect(store.objects(of: taskClass).count == 1)
    }
}
