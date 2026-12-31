import Observation
import SwiftUI
import TesseraTess

/// Touch the number and say it (sheet 413): her ear on the full-screen workout. It listens only when he touches, or for
/// a few seconds after she asked something, and hands his words back; the screen decides what they do.
@MainActor @Observable
final class WorkoutTalk {
    /// What she asks him that isn't "80 for 8?".
    enum Prompt: Equatable {
        case finish
        /// "Skip press" fits two of them.
        case skipWhich([Pick])
    }

    struct Pick: Equatable {
        var id: String
        var name: String
    }

    private(set) var isListening = false
    /// His words as they come.
    private(set) var words = ""
    /// The parts of the set that are known already.
    private(set) var soFar = WorkoutEar.SoFar()
    /// Her one line where his words were: an answer, or "Didn't catch that, touch again".
    private(set) var note: String?
    private(set) var refusal: SpeechListener.Refusal?
    var prompt: Prompt?
    /// He said no to her numbers: "Say it again" until his first word.
    var isAgain = false

    @ObservationIgnored let listener = SpeechListener()
    @ObservationIgnored private var fading: Task<Void, Never>?
    /// Bumped with every listen, so a late end of an earlier one does nothing.
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var heard: ((String, Date) -> Void)?
    @ObservationIgnored private var reading: ((String) -> WorkoutEar.SoFar)?

    static let missed = "Didn't catch that, touch again"
    /// What stands where his words will be, until the first one.
    var waiting: String {
        isAgain ? "Say it again" : "Listening"
    }

    static let hint = "Touch the number and say it"
    /// How long her line stays: a miss, and an answer to a question of his.
    static let missStays = 6.0
    static let answerStays = 9.0

    private static let triesKey = "workoutMode.saidSets"
    /// He has said this many sets here; the hint goes after three.
    private(set) var tries = UserDefaults.standard.integer(forKey: triesKey)

    var showsHint: Bool {
        tries < 3
    }

    func countSaidSet() {
        tries += 1
        UserDefaults.standard.set(tries, forKey: Self.triesKey)
    }

    /// Starts listening. `reading` is what is known of the set so far; `heard` gets the finished words and when the
    /// last one came. Silence just ends it.
    func listen(names: VoiceLexicon, isAnswer: Bool = false, reading: @escaping (String) -> WorkoutEar.SoFar,
                heard: @escaping (String, Date) -> Void)
    {
        guard !isListening else { return }
        turn += 1
        let mine = turn
        quiet()
        isAgain = false
        refusal = nil
        words = ""
        soFar = WorkoutEar.SoFar()
        isListening = true
        self.reading = reading
        self.heard = heard
        listener.lexicon = names
        listener.onFinish = { [weak self] text in
            guard let self, turn == mine else { return }
            end(text, at: listener.lastWordAt ?? AppClock.now)
        }
        Task {
            let refused = await listener.start(hold: false, pace: isAnswer ? .answer : .set)
            guard turn == mine, isListening, let refused else { return }
            isListening = false
            // She only asked: he can still tap Yes or No.
            if !isAnswer {
                refusal = refused
                note = refused.line
            }
        }
    }

    /// His words so far, off the microphone or from the scripted walk.
    func hear(_ text: String) {
        guard isListening, text != words else { return }
        words = text
        guard let known = reading?(text) else { return }
        // The transcriber takes words back and gives them again: a number on the board waits for the next one.
        soFar = WorkoutEar.SoFar(weight: known.weight ?? soFar.weight, reps: known.reps ?? soFar.reps)
    }

    /// Stop, or a second touch: what he has said so far counts.
    func stop() {
        guard isListening else { return }
        if listener.state == .idle {
            end(words.isEmpty ? nil : words, at: AppClock.now)
        } else {
            listener.stop(send: true)
        }
    }

    /// Put away: nothing he said counts.
    func drop() {
        turn += 1
        listener.stop(send: false)
        isListening = false
        clear()
    }

    func end(_ text: String?, at moment: Date) {
        guard isListening else { return }
        isListening = false
        let heard = heard
        self.heard = nil
        reading = nil
        guard let text, !text.isEmpty else { return clear() }
        heard?(text, moment)
        // Listening again already (she asked something): those words are the new ones.
        if !isListening {
            clear()
        }
    }

    private func clear() {
        words = ""
        soFar = WorkoutEar.SoFar()
    }

    func say(_ line: String, for seconds: Double) {
        fading?.cancel()
        note = line
        fading = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.note = nil
        }
    }

    func quiet() {
        fading?.cancel()
        note = nil
    }
}

extension SpeechListener.Pace {
    /// She asked "80 for 8?" and waits for a yes from the floor.
    static let answer = Self(pause: .milliseconds(700), firstWord: .seconds(5), limit: .seconds(8))
}

/// Carries the microphone into the talk and his voice into the bar. A view of its own, so the level, many times a
/// second, never draws the board again.
struct WorkoutTalkFeed: View {
    let talk: WorkoutTalk
    let lean: (Double) -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onChange(of: talk.listener.heard) { _, words in talk.hear(words) }
            .onChange(of: talk.listener.level) { _, level in lean(talk.isListening ? level : 0) }
            .onChange(of: talk.isListening) { _, listening in
                if !listening {
                    lean(0)
                }
            }
            .accessibilityHidden(true)
    }
}
