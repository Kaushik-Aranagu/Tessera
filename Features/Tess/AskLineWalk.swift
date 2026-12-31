#if DEBUG
    import SwiftUI
    import TesseraCore
    import TesseraTess
    import UIKit

    /// `-talkWalk burst|burststop|homeburst|homeagain|homeagainundo`: two things said quickly, through the app's real
    /// line, with a made-up brain in Claude's place. No key is read and nothing is sent. Simulator only
    /// (`LaunchFlags`), on demo data.
    ///
    /// - burst: in the Deck, the second waits at the foot ("Stop, then ...") and is answered after the first
    /// - burststop: the same, he stops the first, "Go on" stands for a while, and he touches it
    /// - homeburst: in Tess's layer on Home, "Next, ..." under the first
    /// - homeagain: Home after the app was closed with one waiting: "Go on" at the foot, and he touches it
    /// - homeagainundo: the same with a change just made: its line and Undo stand beside Tess, next to "Go on"
    @MainActor
    enum AskLineWalk {
        static func plays(_ scene: String) -> Bool {
            ["burst", "burststop", "homeburst", "homeagain", "homeagainundo"].contains(scene)
        }

        static func play(_ scene: String, _ model: AppModel, stage: BridgeStage) async {
            let stops = scene == "burststop"
            let brain = MadeUpBrain(scene.hasPrefix("homeagain") ? [(2.5, "The gym is at six now")] : [
                (stops ? 30 : 6, "Better than the week before, 80 kg for 8"),
                (2.5, "Squats, 3 sets of 5 at 100 kg, then rows"),
            ])
            model.tessLive = TessLive(engine: model.engine, keys: NoKey(), asksClaude: { true },
                                      router: BrainRouter { _ in brain })
            // What the phone can't read goes to Tess only while Claude is there, and a demo has no Claude step. This
            // one is never asked: it is off inside the capture, its key is made up and its session reaches nothing.
            if let capture = model.runtime.tess as? TessCaptureEngine {
                let ledger = TessUsageLedger(store: model.store, classes: model.classes)
                capture.claude = ClaudeTessModel(keys: InMemoryKeychain("made-up"), ledger: ledger,
                                                 flags: ClaudeMissFlags(), session: NoNetwork.session()) { true }
                capture.claudeInline = false
            }
            let asks = ["how did bench go last week", "what should I lift after that"]
            if scene.hasPrefix("homeagain") {
                if scene == "homeagainundo" {
                    UndoWalk.add(model)
                }
                model.askLine?.reopened(with: ["move the gym to six"])
                // A change just made (the demo's own seeding too) keeps its Undo there first.
                for _ in 0 ..< 60 where model.askFoot(in: BridgeRoomContent.room) == nil {
                    await wait(0.2)
                }
                await wait(5)
                stage.goesOn()
                return
            }
            if scene == "homeburst" {
                await write("ask the Deck \(asks[0])", stage)
                await wait(1.5)
                await write("ask the Deck \(asks[1])", stage)
                return
            }
            Task { await model.sayBesideTess(model.asked(asks[0])) }
            await wait(1.5)
            // His second one, written in her surface, so its way to the foot can be seen.
            model.commandDraft = asks[1]
            model.isCommandExpanded = true
            await wait(1.2)
            model.commandDraft = ""
            Task { await model.sayBesideTess(model.asked(asks[1])) }
            withTesseraAnimation(Theme.Motion.house, reduceMotion: UIAccessibility.isReduceMotionEnabled) {
                model.isCommandExpanded = false
            }
            if stops {
                await wait(2.5)
                model.stopAsk()
                await wait(4)
                model.goOn()
            }
        }

        private static func write(_ text: String, _ stage: BridgeStage) async {
            stage.tessModel.draft = text
            await wait(0.8)
            stage.tessHeard(text)
        }

        private static func wait(_ seconds: Double) async {
            try? await Task.sleep(for: .seconds(seconds))
        }
    }

    /// `-talkWalk homedone|homeundo|backundo`: a change's line with Undo beside Tess on Home. The changes are real ones
    /// in the demo store.
    ///
    /// - homedone: the task in Home's one-thing place is finished there, and stays finished
    /// - homeundo: the same, and he touches Undo after 4 s
    /// - backundo: a task added in the Deck, then back to Home within its 10 s
    @MainActor
    enum UndoWalk {
        static func plays(_ scene: String) -> Bool {
            ["homedone", "homeundo", "backundo"].contains(scene)
        }

        static func add(_ model: AppModel) {
            let done = try? model.engine.perform(CreateTask(title: "Call the dentist"), by: .user)
            model.touch()
            Tessera.TessVoice.shared.say("Call the dentist, added", undo: done?.record)
        }

        static func play(_ scene: String, _ model: AppModel, stage: BridgeStage) async {
            if scene == "backundo" {
                add(model)
                try? await Task.sleep(for: .seconds(2))
                model.tessScreen.answer([TesseraTess.ShellIntent(call: "goBack")], on: model.tessScreen.read?())
                return
            }
            guard let thing = stage.things.first(where: { $0.taskID != nil }), stage.finishThing(thing),
                  scene == "homeundo" else { return }
            try? await Task.sleep(for: .seconds(4))
            let voice = Tessera.TessVoice.shared
            if let note = voice.note, note.canUndo {
                voice.undo(note, in: model, reduceMotion: UIAccessibility.isReduceMotionEnabled)
            }
        }
    }

    /// Every request fails before it leaves the phone.
    private final class NoNetwork: URLProtocol {
        static func session() -> URLSession {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [NoNetwork.self]
            return URLSession(configuration: configuration)
        }

        override static func canInit(with _: URLRequest) -> Bool {
            true
        }

        override static func canonicalRequest(for request: URLRequest) -> URLRequest {
            request
        }

        override func startLoading() {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
        }

        override func stopLoading() {}
    }

    private struct NoKey: TessKeychain {
        func read() -> String? {
            nil
        }

        func save(_: String) -> Bool {
            false
        }

        func delete() {}
    }

    /// Says its lines in order, each after a wait, a word at a time.
    private final class MadeUpBrain: Brain, @unchecked Sendable {
        let id = BrainID.haiku
        private let lock = NSLock()
        private var lines: [(wait: Double, text: String)]

        init(_ lines: [(wait: Double, text: String)]) {
            self.lines = lines
        }

        var isAvailable: Bool {
            get async { true }
        }

        func warm(_: BrainRequest) async -> BrainWarm? {
            nil
        }

        func stream(_: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
            let line = lock.withLock { lines.isEmpty ? (wait: 1, text: "Done") : lines.removeFirst() }
            return AsyncThrowingStream { continuation in
                let work = Task {
                    try? await Task.sleep(for: .seconds(line.wait))
                    guard !Task.isCancelled else { return continuation.finish() }
                    continuation.yield(.status(200))
                    for word in line.text.split(separator: " ") {
                        continuation.yield(.text("\(word) "))
                        try? await Task.sleep(for: .milliseconds(50))
                    }
                    continuation.yield(.done(BrainUsage(), stop: "end_turn"))
                    continuation.finish()
                }
                continuation.onTermination = { _ in work.cancel() }
            }
        }
    }
#endif
