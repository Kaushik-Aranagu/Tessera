#if DEBUG
    import Foundation
    import TesseraCore
    import TesseraTess

    /// `-talkWalk burst|burststop|homeburst`: two things said quickly, through the app's real line, with a made-up
    /// brain in Claude's place. No key is read and nothing is sent. Simulator only (`LaunchFlags`), on demo data.
    ///
    /// - burst: in the Deck, the second waits at the foot ("Stop, then ...") and is answered after the first
    /// - burststop: the same, he stops the first, "Go on" stands for a while, and he touches it
    /// - homeburst: in Tess's layer on Home, "Next, ..." under the first
    @MainActor
    enum AskLineWalk {
        static func plays(_ scene: String) -> Bool {
            ["burst", "burststop", "homeburst"].contains(scene)
        }

        static func play(_ scene: String, _ model: AppModel, stage: BridgeStage) async {
            let stops = scene == "burststop"
            let brain = MadeUpBrain([
                (stops ? 30 : 6, "Better than the week before, 80 kg for 8"),
                (2.5, "Squats, 3 sets of 5 at 100 kg, then rows"),
            ])
            model.tessLive = TessLive(engine: model.engine, keys: NoKey(), asksClaude: { true },
                                      router: BrainRouter { _ in brain })
            let asks = ["how did bench go last week", "what should I lift after that"]
            if scene == "homeburst" {
                stage.tessHeard("ask the Deck \(asks[0])")
                await wait(2)
                stage.tessHeard("ask the Deck \(asks[1])")
                return
            }
            Task { await model.asked(asks[0]) }
            await wait(2)
            Task { await model.asked(asks[1]) }
            if stops {
                await wait(2.5)
                model.stopAsk()
                await wait(4)
                model.goOn()
            }
        }

        private static func wait(_ seconds: Double) async {
            try? await Task.sleep(for: .seconds(seconds))
        }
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
