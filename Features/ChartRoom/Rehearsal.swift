import Foundation
import TesseraCore
import TesseraTess

/// `-rehearse coffee` (simulator only): the Chart room types two sentences by itself and a script answers in her
/// place, so the whole way from his words to a new thing can be recorded with nothing sent to Claude. The answers go
/// through the real room job, so what lands on screen is the engine's own work. The store is a fresh one in memory.
@MainActor
enum Rehearsal {
    nonisolated static let flag = "-rehearse"

    nonisolated static var isOn: Bool {
        LaunchFlags.value(after: flag) == "coffee"
    }

    struct Line {
        let sentence: String
        let tool: String
        let input: String
    }

    static let coffee = [
        Line(sentence: "Track my coffee, how many cups and what kind", tool: "startTracking", input: """
        {"kind": "Coffee", "title": "Coffee", "shape": "entries", "first": [], "glyph": "", "color": "", "fields": [
        {"name": "Cups", "kind": "number", "unit": "", "options": [], "reads": "total", "word": "cups"},
        {"name": "Kind", "kind": "text", "unit": "", "options": [], "reads": "none", "word": "kind"}]}
        """),
        Line(sentence: "Two flat whites", tool: "logThing", input: """
        {"kind": "Coffee", "thing": "", "values": [
        {"field": "Cups", "value": "2"}, {"field": "Kind", "value": "Flat white"}]}
        """),
    ]

    /// Her part: the script's answer to a sentence it knows, about as fast as she is; words it doesn't know get no
    /// answer.
    private struct Script: Brain {
        let id = BrainID.rules
        let line: Line?
        let wait: Duration

        var isAvailable: Bool {
            get async { true }
        }

        func stream(_: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
            AsyncThrowingStream { continuation in
                let work = Task {
                    try? await Task.sleep(for: wait)
                    if let line, !Task.isCancelled {
                        continuation.yield(.toolUse(id: "rehearsal", name: line.tool, input: Data(line.input.utf8)))
                    }
                    continuation.yield(.done(BrainUsage(), stop: "end_turn"))
                    continuation.finish()
                }
                continuation.onTermination = { _ in work.cancel() }
            }
        }

        func warm(_: BrainRequest) async -> BrainWarm? {
            nil
        }
    }

    static func answer(_ sentence: String, room: String, picked: String?, engine: ActionEngine,
                       wait: Duration = .seconds(1.6)) async -> TessLive.RoomAnswer
    {
        let line = coffee.first { $0.sentence.caseInsensitiveCompare(sentence) == .orderedSame }
        return await .init(result: RoomJob.run(sentence: sentence, room: room, picked: picked,
                                               brain: Script(line: line, wait: wait), engine: engine))
    }

    private static var hasPlayed = false

    /// Types each sentence as he would, sends it, and lets what it made be read before the next.
    static func play(in chart: ChartRoomModel) {
        guard isOn, !hasPlayed else { return }
        hasPlayed = true
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            for line in coffee {
                chart.type()
                try? await Task.sleep(for: .seconds(0.9))
                for letter in line.sentence {
                    chart.typed?.append(letter)
                    try? await Task.sleep(for: .milliseconds(55))
                }
                try? await Task.sleep(for: .seconds(0.7))
                chart.go()
                await chart.told()
                while chart.pending != nil {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }
}
