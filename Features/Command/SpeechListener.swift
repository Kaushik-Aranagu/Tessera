import AVFoundation
import Observation
import Speech
import TesseraTess

/// Tess's ears (docs/design/speak.md, Research's speak-first-use.md). On-device only: `requiresOnDeviceRecognition`
/// is always set, so the purpose strings stay true, and a language without on-device speech says so instead of
/// sending audio anywhere. Words stream into `heard`; a 1.2 s pause, a tap on the bloom, 60 s, or letting go of a
/// hold ends it. Nothing in the first 5 s ends it with nothing.
@MainActor @Observable
final class SpeechListener {
    enum State: Equatable {
        case idle
        /// Waiting on the system mic or speech alert.
        case asking
        case listening
    }

    /// Why listening can't start, each with Tess's one line (speak.md's table).
    enum Refusal: Equatable {
        case micOff, speechOff, noLanguage, busy

        var line: String {
            switch self {
            case .micOff: "Mic is off for Tessera"
            case .speechOff: "Speech is off for Tessera"
            case .noLanguage: "Voice isn't available in this language yet"
            case .busy: "The mic is busy with a call"
            }
        }

        /// The ink word after the line: Open Settings, or Write.
        var action: String {
            switch self {
            case .micOff, .speechOff: "Open Settings"
            case .noLanguage, .busy: "Write"
            }
        }
    }

    private(set) var state = State.idle
    /// The words so far, as the transcriber has them.
    private(set) var heard = ""
    /// Mic level, 0 … 1, for the bloom's breath.
    private(set) var level: Double = 0

    /// Called once when listening ends: the transcript, or nil when cancelled or nothing came.
    var onFinish: ((String?) -> Void)?
    /// What the screen shows right now: it primes the recogniser and pulls the transcript onto real names. The
    /// caller sets it before `start`; empty means plain dictation.
    var lexicon = VoiceLexicon()
    /// Whether the last listen ended because no word came in the first 5 s.
    private(set) var endedInSilence = false

    /// How long it waits: after the last word, for a first one, and in all.
    struct Pace: Equatable {
        var pause: Duration
        var firstWord: Duration
        var limit: Duration

        static let talk = Pace(pause: .milliseconds(1200), firstWord: .seconds(5), limit: .seconds(60))
        /// One set in the full-screen workout (sheet 413).
        static let set = Pace(pause: .milliseconds(700), firstWord: .seconds(4), limit: .seconds(8))
    }

    private var pace = Pace.talk
    /// When his last word came: the rest after a said set starts here, not when the listening ends.
    private(set) var lastWordAt: Date?

    private enum ListenError: Error { case noInput }

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var timer: Task<Void, Never>?
    private var cap: Task<Void, Never>?
    private var holdMode = false
    /// The streaming SpeechAnalyzer listen, when the on-device model is installed; nil falls back to the older path.
    private var live: TessLiveSpeech?
    /// Bumped by every stop, so a start that was waiting on a system prompt knows it was cancelled.
    private var attempt = 0

    /// The system prompts, swappable in tests: the mic, then speech recognition.
    var askMic: @MainActor () async -> Bool = { await AVAudioApplication.requestRecordPermission() }
    var askSpeech: @MainActor () async -> Bool = {
        await withCheckedContinuation { continuation in
            // Speech calls back on its own queue: the handler must not be main-actor (QA S2).
            SFSpeechRecognizer.requestAuthorization { @Sendable status in continuation.resume(returning: status) }
        } == .authorized
    }

    /// Whether the mic can be used without asking (for the Speak word's state).
    static var micDenied: Bool {
        AVAudioApplication.shared.recordPermission == .denied
    }

    /// Starts listening, asking for the mic, then speech, the first time. Returns a refusal when it can't.
    /// After each system prompt it checks it wasn't cancelled meanwhile (Kitchen hunt 27, ruled): a stop during the
    /// first mic or speech prompt can never leave a live listen.
    func start(hold: Bool, pace: Pace = .talk) async -> Refusal? {
        guard state == .idle else { return nil }
        // The scripted talk scenes (simulator only) use no microphone, so iOS never asks over a recording.
        guard !LaunchFlags.has("-talkWalk") else { return nil }
        holdMode = hold
        self.pace = pace
        state = .asking
        attempt += 1
        let mine = attempt
        let mic = await askMic()
        guard stillMine(mine) else { return nil }
        guard mic else {
            state = .idle
            return .micOff
        }
        let speech = await askSpeech()
        guard stillMine(mine) else { return nil }
        guard speech else {
            state = .idle
            return .speechOff
        }
        defer { Task.detached(priority: .utility) { await TessLiveSpeech.installModelIfNeeded() } }
        if let streaming = await TessLiveSpeech(onWords: { [weak self] words in
            Task { @MainActor in self?.hear(words) }
        }) {
            guard stillMine(mine) else {
                await streaming.cancel()
                return nil
            }
            do {
                await streaming.prime(with: lexicon.contextualStrings())
                try await streaming.start()
                try beginLive(streaming)
                return nil
            } catch {
                await streaming.cancel()
                stopAudio()
                state = .idle
                return .busy
            }
        }
        guard let recognizer = SFSpeechRecognizer(locale: .current) ?? SFSpeechRecognizer(),
              recognizer.supportsOnDeviceRecognition, recognizer.isAvailable
        else {
            state = .idle
            return .noLanguage
        }
        do {
            try begin(with: recognizer)
        } catch {
            stopAudio()
            state = .idle
            return .busy
        }
        return nil
    }

    /// Whether this start is still the live one: still asking, and no stop since.
    private func stillMine(_ mine: Int) -> Bool {
        attempt == mine && state == .asking
    }

    /// Ends listening. `send` false drops what was heard (a veil tap, a drag off the soul).
    func stop(send: Bool) {
        guard state == .listening || state == .asking else { return }
        attempt += 1
        let words = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        stopAudio()
        state = .idle
        let finish = onFinish
        onFinish = nil
        finish?(send && !words.isEmpty ? lexicon.resolve(words) : nil)
    }

    /// Words from the streaming listen, volatile then settled.
    private func hear(_ words: String) {
        guard state == .listening, words != heard else { return }
        heard = words
        armPause()
    }

    private func beginLive(_ streaming: TessLiveSpeech) throws {
        heard = ""
        lastWordAt = nil
        endedInSilence = false
        let session = try ListeningAudio.begin()
        guard session.isInputAvailable else { throw ListenError.noInput }
        live = streaming
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            streaming.append(buffer)
            let rms = Self.rms(buffer)
            Task { @MainActor [weak self] in self?.level = rms }
        }
        engine.prepare()
        try engine.start()
        state = .listening
        timer = Task { @MainActor [weak self, pace] in
            try? await Task.sleep(for: pace.firstWord)
            guard let self, !Task.isCancelled, heard.isEmpty, !self.holdMode else { return }
            endedInSilence = true
            stop(send: false)
        }
        cap = Task { @MainActor [weak self, pace] in
            try? await Task.sleep(for: pace.limit)
            guard !Task.isCancelled else { return }
            self?.stop(send: true)
        }
    }

    private func begin(with recognizer: SFSpeechRecognizer) throws {
        heard = ""
        lastWordAt = nil
        endedInSilence = false
        let session = try ListeningAudio.begin()
        // Touching inputNode with no input route aborts inside Core Audio (seen on the Simulator), so ask first.
        guard session.isInputAvailable else { throw ListenError.noInput }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        request.addsPunctuation = true
        request.contextualStrings = lexicon.contextualStrings()
        self.request = request
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format,
                         block: Self.tap(appendingTo: request) { [weak self] rms in
                             Task { @MainActor in self?.level = rms }
                         })
        engine.prepare()
        try engine.start()
        state = .listening
        task = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            // Called on Speech's queue: take what's needed here, then hop to the main actor.
            let text = result?.bestTranscription.formattedString
            let done = error != nil || (result?.isFinal ?? false)
            Task { @MainActor in
                guard let self, self.state == .listening else { return }
                if let text, text != self.heard {
                    self.heard = text
                    self.armPause()
                }
                if done {
                    self.stop(send: true)
                }
            }
        }
        // No first word in time ends it with nothing; any listen ends at its limit and sends (`Pace`).
        timer = Task { @MainActor [weak self, pace] in
            try? await Task.sleep(for: pace.firstWord)
            guard let self, !Task.isCancelled, heard.isEmpty, !self.holdMode else { return }
            endedInSilence = true
            stop(send: false)
        }
        cap = Task { @MainActor [weak self, pace] in
            try? await Task.sleep(for: pace.limit)
            guard !Task.isCancelled else { return }
            self?.stop(send: true)
        }
    }

    /// A pause after the last word (`Pace`) ends a tap-started listen (a hold ends on release).
    private func armPause() {
        lastWordAt = AppClock.now
        timer?.cancel()
        guard !holdMode else { return }
        timer = Task { @MainActor [weak self, pace] in
            try? await Task.sleep(for: pace.pause)
            guard !Task.isCancelled else { return }
            self?.stop(send: true)
        }
    }

    private func stopAudio() {
        timer?.cancel()
        cap?.cancel()
        if engine.isRunning {
            engine.stop()
        }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        if let live {
            self.live = nil
            Task { await live.cancel() }
        }
        task?.cancel()
        request = nil
        task = nil
        level = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// The tap runs on the audio thread, so it's built outside the main actor (QA S2).
    private nonisolated static func tap(appendingTo request: SFSpeechAudioBufferRecognitionRequest,
                                        level: @escaping @Sendable (Double) -> Void) -> AVAudioNodeTapBlock
    {
        { buffer, _ in
            request.append(buffer)
            level(rms(buffer))
        }
    }

    private nonisolated static func rms(_ buffer: AVAudioPCMBuffer) -> Double {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for index in 0 ..< Int(buffer.frameLength) {
            sum += data[index] * data[index]
        }
        let rms = sqrt(sum / Float(buffer.frameLength))
        return Double(min(max(rms * 12, 0), 1))
    }

    #if DEBUG
        /// `-speakScript` (read through LaunchFlags, so simulator only): plays words in as if heard, for recordings.
        func playScript(_ words: [String]) {
            state = .listening
            heard = ""
            Task { @MainActor in
                for word in words {
                    try? await Task.sleep(for: .milliseconds(380))
                    heard = heard.isEmpty ? word : heard + " " + word
                    level = Double.random(in: 0.3 ... 0.9)
                }
                try? await Task.sleep(for: self.pace.pause)
                state = .listening
                stop(send: true)
            }
        }
    #endif
}

/// What Tess does with a transcript before it's a capture: fillers squeezed out, spoken numbers made digits, and the
/// whole phrase "undo" or "take that back" recognised as UNDO.
enum SpokenPhrase {
    /// Not "like": "I'd like to" is a phrase (QA U1).
    static let fillers: Set<String> = ["um", "uh", "erm", "er", "hmm"]

    static func clean(_ heard: String) -> String {
        let words = heard.split(separator: " ").filter {
            !fillers.contains($0.lowercased().trimmingCharacters(in: .punctuationCharacters))
        }
        return words.joined(separator: " ")
    }

    static func isUndo(_ heard: String) -> Bool {
        let phrase = heard.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        return phrase == "undo" || phrase == "take that back"
    }
}
