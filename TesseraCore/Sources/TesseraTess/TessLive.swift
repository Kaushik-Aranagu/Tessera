import Foundation
import TesseraCore

/// The live Tess (harness wired into the app): what he says to Tess goes through `TessRun` and the Door, with the
/// Claude key from the phone's Keychain and the on-device model as the other rung. The app builds one of these at
/// launch (never in a demo) and asks it after the phone's own grammar has had its turn; the ledger, the sent log and
/// the trace live in his own store and Application Support, so every call is counted and shown under "What was sent".
///
/// The key is read by the Keychain call inside `ClaudeBrain` and goes into one request's header, never anywhere else.
@MainActor
public final class TessLive {
    /// What an ask turned into: the ghost rows she made (pending, with Undo), her words, a view change the host plays.
    public struct Answer {
        public var records: [OpRecord] = []
        /// The changes asked for that couldn't be made, in a few words each ("zercher squat").
        public var refused: [String] = []
        /// It was stopped after it had changed something: whether all of that was taken back. Nil when it changed
        /// nothing.
        public var tookBack: Bool?
        /// Another ask stopped it before it ended: `line` says so and has to be shown.
        public var replaced = false
        public var line = ""
        public var shell: [ShellIntent] = []
        /// The run could not answer (no key, offline, over the cap): `line` is the phone-made line, never a raw error.
        public var failed = false
        /// Who said `line`: Tess, or the room expert that was talked to.
        public var speaker: TessSpeaker = .tess
        /// Why, when it failed because of Claude (the key, the network, the cap); nil for anything else.
        public var failure: ClaudeFailure?
        /// He stopped it, or what he said next did, so there is no failure of Claude's to look for.
        public var wasStopped = false
        /// Which of its two lines the run saved in the conversation (`TessRun` is the one that saves an ask).
        public var saved = Saved()
    }

    /// What is already in the conversation after an ask: the question, and the line that answered it. Whoever shows
    /// the ask saves only what is missing here.
    public struct Saved: Equatable, Sendable {
        public var question = false
        public var reply = false

        public init(question: Bool = false, reply: Bool = false) {
            self.question = question
            self.reply = reply
        }
    }

    public let run: TessRun
    public let door: Door
    /// What she keeps between asks: the zoom router, the gists and her run memory.
    public let upkeep: TessUpkeep
    private let engine: ActionEngine
    private let keys: any TessKeychain
    /// Why the last ask got no answer from Claude; nil after one that did.
    public private(set) var lastFailure: ClaudeFailure?
    /// The view changes the last ask called for (open this, go back); the host's navigator plays them.
    public private(set) var lastShell: [ShellIntent] = []
    /// What the last ask saved in the conversation.
    public private(set) var lastSaved = Saved()

    /// - keys: where the Claude key lives (`SystemKeychain` in the app, a fake in tests).
    /// - asksClaude: the one switch "Tess asks Claude", read at every call.
    /// - policy: lab (Claude may see everything but the key) or strict.
    /// - folder: where the trace and the unfinished runs are kept (Application Support/Tessera); nil keeps them in
    ///   memory, for a test.
    /// - router: a test passes its own brains; the app leaves it nil and gets Claude and the on-device model.
    public init(engine: ActionEngine, keys: any TessKeychain, asksClaude: @escaping @MainActor () -> Bool,
                policy: @escaping @MainActor () -> DoorPolicy = { .lab }, folder: URL? = nil,
                router: BrainRouter? = nil)
    {
        self.engine = engine
        self.keys = keys
        let store = engine.store
        let ledger = TessUsageLedger(store: store, classes: engine.classes)
        let sentLog = TessSentLog(store: store, classes: engine.classes)
        let trace = RunTrace(url: folder.map { $0.appendingPathComponent("tess-trace.json") })
        let brains = router ?? BrainRouter { id in
            switch id {
            case .haiku: ClaudeBrain(model: .haiku, keys: keys)
            case .sonnet: ClaudeBrain(model: .sonnet, keys: keys)
            case .opus: ClaudeBrain(model: .opus, keys: keys)
            case .appleOnDevice: AppleBrain()
            default: nil
            }
        }
        door = Door(ledger: ledger, sentLog: sentLog, trace: trace, router: brains, policy: policy,
                    asksClaude: asksClaude)
        let runs = TessRunStore(url: folder.map { $0.appendingPathComponent("tess-runs.json") })
        run = TessRun(door: door, engine: engine, conversation: TessConversation(store: store, classes: engine.classes),
                      trace: trace, runs: runs,
                      line: AskLine(url: store.context.url == nil ? nil
                          : folder?.appendingPathComponent("tess-waiting.json")))
        // A store held only in memory (Sample data, a store that couldn't open) is not his: nothing learned from it is
        // written beside his.
        let kept = store.context.url == nil ? nil : folder
        upkeep = TessUpkeep(engine: engine, trace: trace, folder: kept)
        // Summaries of his past cost a little, so only for his own store: Sample data would pay again every launch.
        upkeep.gistsPerDay = kept == nil ? 0 : TessUpkeep.gistsADay
        upkeep.hasKey = { keys.read() != nil }
        upkeep.attach(to: run)
    }

    /// Stops the ask in flight and takes back what it had changed; its answer comes back as "Cancelled". Returns
    /// whether all of it could be taken back, or nil when it had changed nothing.
    @discardableResult
    public func cancel() -> Bool? {
        run.cancel()
    }

    /// Asks Tess and waits for her whole answer. Writes land as ghost rows (pending) she reports in `records`.
    public func ask(_ phrase: String, about: [ObjectRecord] = [], screen: String? = nil) async -> Answer {
        await collect(run.ask(phrase, about: about, screen: screen))
    }

    /// The same from where he is: the frame says what is on screen and what "this" means, so the calls that fit the
    /// screen are offered and a short command about the thing in focus runs with no model.
    public func ask(_ phrase: String, frame: TessFrame) async -> Answer {
        await collect(run.ask(phrase, frame: frame))
    }

    /// What a sentence said in a room he builds came to, and why Claude gave no answer when it didn't.
    public struct RoomAnswer: Sendable {
        public var result: RoomJob.Result
        public var failure: ClaudeFailure?

        public init(result: RoomJob.Result, failure: ClaudeFailure? = nil) {
            self.result = result
            self.failure = failure
        }
    }

    /// A sentence said in the room he builds by talking: something new to keep track of, something that happened, or a
    /// change to the room. It goes through the Door like any other ask (the switch, the key, the cap, the sent log).
    public func tell(_ sentence: String, room: String, picked: String? = nil, now: Date = .now,
                     calendar: Calendar = .current) async -> RoomAnswer
    {
        let brain = DoorBrain(door: door, name: "room")
        let result = await RoomJob.run(sentence: sentence, room: room, picked: picked, brain: brain, engine: engine,
                                       now: now, calendar: calendar)
        guard case .noAnswer = result, !Task.isCancelled else { return RoomAnswer(result: result) }
        let failure = await failure()
        lastFailure = failure
        return RoomAnswer(result: result, failure: failure)
    }

    private func collect(_ events: AsyncStream<TessRunEvent>,
                         onEvent: (TessRunEvent) -> Void = { _ in }) async -> Answer
    {
        // The ask just started is still the run's current one here; a later ask gets its own.
        let turns = run.savedTurns
        var answer = Answer()
        var ghosts: [UUID] = []
        for await event in events {
            onEvent(event)
            switch event {
            case let .ghost(id): ghosts.append(id)
            case let .shell(intent): answer.shell.append(intent)
            case let .tookBack(whole): answer.tookBack = whole
            case .replaced: answer.replaced = true
            case let .refused(names): answer.refused = names
            case let .speaking(speaker):
                if speaker.isTess, !answer.speaker.isTess {
                    // The room passed it on: what it couldn't do is Tess's to do now.
                    answer.refused = []
                }
                answer.speaker = speaker
            case let .finished(text): answer.line = text
            case let .failed(line):
                answer.line = line
                answer.failed = true
            case .waiting, .words: break
            }
        }
        answer.wasStopped = turns.wasStopped
        if answer.failed, !answer.wasStopped {
            // The trace's last call is this ask's only when the ask ran to its end.
            answer.failure = await failure()
        }
        answer.saved = Saved(question: turns.kept.contains(.user), reply: turns.kept.contains(.tess))
        lastSaved = answer.saved
        lastFailure = answer.failure
        lastShell = answer.shell
        // In the order they were made: the line names the first ones, and Undo goes from the last.
        let order = Dictionary(
            ghosts.enumerated().map { ($0.element, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
        answer.records = engine.store.context.all(OpRecord.self).filter { order[$0.id] != nil && $0.state != .undone }
            .sorted { (order[$0.id] ?? 0) < (order[$1.id] ?? 0) }
        return answer
    }

    /// Why the last call to Claude failed, from the trace's last rung and whether a key is saved (presence only: the
    /// key's text is read by the Keychain call and dropped, never kept).
    private func failure() async -> ClaudeFailure? {
        if keys.read() == nil {
            return .noKey
        }
        guard let last = await Self.lastAskSpan(door.trace.all()) else { return door.asksClaude() ? nil : nil }
        return ClaudeFailure(outcome: last.outcome.split(separator: " ").first.map(String.init) ?? last.outcome)
    }

    /// The last call to Claude made for an ask. A summary written in the background says nothing about why an ask
    /// failed.
    static func lastAskSpan(_ spans: [TraceSpan]) -> TraceSpan? {
        spans.last { $0.kind == .brain && $0.name != PyramidDistiller.jobName }
    }

    /// Who a sentence is said to, and the words left once the address is gone. The host asks before the phone's own
    /// grammar has its turn, and gives the grammar `text`.
    public func address(_ sentence: String, frame: TessFrame?) -> RoomAddress {
        run.address(sentence, frame: frame)
    }

    /// The expert whose room this is, when it can be talked to ("deck"): there it needs no name.
    public func expert(inRoom room: String) -> TessSpeaker? {
        run.experts.first { $0.title.lowercased() == room.lowercased() }.map(TessSpeaker.init)
    }

    /// He is talking to Tess again ("Back to Tess", or a touch on the word beside her): the next thing said needs no
    /// name to reach her. The expert's memory of the talk stays.
    public func backToTess() {
        run.talkingTo = nil
    }

    /// Says it to whoever `address` named: a room's expert answers as itself, anything else goes to Tess as before.
    /// `onEvent` sees each event as it comes, so the screen can show who is speaking and the words as they arrive.
    public func ask(_ address: RoomAddress, frame: TessFrame?,
                    onEvent: (TessRunEvent) -> Void = { _ in }) async -> Answer
    {
        if let expert = address.expert {
            return await collect(run.ask(address.text, to: expert, frame: frame), onEvent: onEvent)
        }
        guard let frame else { return await ask(address.text) }
        return await ask(address.text, frame: frame)
    }

    /// As a capture the Ask bar already lands: ghost rows dry, the line is shown, Undo takes them back.
    public func capture(_ phrase: String, about: [ObjectRecord] = [], screen: String? = nil) async -> TessCapture {
        let answer = await ask(phrase, about: about, screen: screen)
        return TessCapture(records: answer.records, line: answer.line, source: .claude)
    }

    /// A capture from the frame; with no frame (something covers the shell) it is a plain ask.
    public func capture(_ phrase: String, frame: TessFrame?) async -> TessCapture {
        guard let frame else { return await capture(phrase) }
        let answer = await ask(phrase, frame: frame)
        return TessCapture(records: answer.records, line: answer.line, source: .claude)
    }
}
