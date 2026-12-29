import Foundation
import Observation
import TesseraCore
import TesseraTess

/// One room speaking for itself (sheet 407; docs/ai/harness/direct-talk.md): what the screen shows while he talks to
/// the Deck. The engine's events go in; the room's title word, the masthead words and Tess's layer read it. It holds
/// words in memory only: the talk itself is kept by the engine.
@MainActor @Observable
final class RoomTalk {
    enum Phase: Equatable {
        case rest, listening, thinking, speaking
        /// It has said all it had to.
        case said
        /// It gave the question to Tess, who answers in the same breath.
        case passed
        /// It can't answer: one line says why.
        case cannot
        /// He stopped it.
        case stopped
    }

    /// Where its words show: in the masthead of its own room, or in Tess's layer.
    enum Site { case room, layer }

    /// How long it has been thinking, for the action word.
    enum Slow { case no, reading, still }

    /// What he can do when there is no answer.
    enum Remedy { case again, key }

    /// A copy of his question on its way to Tess.
    struct Flight: Equatable {
        let id: Int
        let text: String
        let from: CGRect
    }

    private(set) var phase = Phase.rest
    private(set) var site = Site.room
    private(set) var slow = Slow.no
    private(set) var remedy = Remedy.again
    /// The room's name as he sees it ("Deck"): the word that speaks.
    private(set) var title = ""
    private(set) var question = ""
    /// The words that have come, and how many of them are on screen.
    private(set) var words: [String] = []
    private(set) var released = 0
    /// Tess's words after a pass.
    private(set) var tessWords: [String] = []
    /// His voice while he talks: the words so far and how loud.
    private(set) var heard = ""
    private(set) var level = 0.0
    /// When the last word came up: the title's letters beat on it.
    private(set) var beat: Date?
    private(set) var flight: Flight?
    /// Goes up when the room, having said "I'm here", is ready to hear him.
    private(set) var invites = 0
    /// Who the next thing he says goes to, and where that holds (5 minutes, while he stays there).
    private(set) var followed: (title: String, room: String?)?
    /// The shell's room on screen ("deck", "bridge").
    var room: String?

    /// This talk shows its own answer, so nobody else says it again.
    @ObservationIgnored private(set) var answered = false
    /// Goes up whenever the talk moves on: an event from an older turn is dropped.
    @ObservationIgnored private(set) var turn = 0
    /// The turn he was already told wasn't finished, so its own end doesn't say it a second way.
    @ObservationIgnored var told: Int?
    @ObservationIgnored private(set) var address: RoomAddress?
    /// Where his question sits (global), for the flight, and where "Deck" sits on Home's dial, for the rise.
    @ObservationIgnored var questionFrame = CGRect.zero
    @ObservationIgnored var dialFrame: CGRect?
    /// Where the word stood in Tess's layer when it closed: it comes to rest beside her from there.
    @ObservationIgnored var layerFrame: CGRect?
    /// Everything at once, no pacing (Reduce Motion).
    @ObservationIgnored var isStill = false
    @ObservationIgnored var giveUp: () -> Void = {}
    @ObservationIgnored var openSettings: () -> Void = {}

    @ObservationIgnored private var text = ""
    @ObservationIgnored private var ended = false
    @ObservationIgnored private var opening = false
    @ObservationIgnored private var spoken = false
    @ObservationIgnored private var releasing: Task<Void, Never>?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var closing: Task<Void, Never>?
    @ObservationIgnored private var following: Task<Void, Never>?

    /// Sheet 398's times for a slow answer.
    static let readingAfter = 0.5, stillAfter = 4.0, givesUpAfter = 12.0
    static let staysFor = 9.0
    /// "Again" waits longer than an answer does.
    static let remedyStaysFor = 20.0
    static let followsFor = 300.0
    static let flightSeconds = 0.52

    // MARK: What the views ask

    /// Whether the room called `title` is speaking from its own page.
    func shows(in title: String) -> Bool {
        phase != .rest && site == .room && self.title == title
    }

    var isInLayer: Bool {
        phase != .rest && site == .layer
    }

    var isBusy: Bool {
        phase == .thinking || phase == .speaking && !ended || phase == .passed && !ended
    }

    var shown: String {
        words.joined(separator: " ")
    }

    var tessLine: String {
        tessWords.joined(separator: " ")
    }

    /// The Chart room and the rooms made there take his plain words themselves ("two flat whites"), so another room
    /// only hears him there when he says its name, however recently they talked.
    static func hearsItself(_ room: String) -> Bool {
        room == DocumentRoom.room || room.hasPrefix(MadeRooms.Room.prefix)
    }

    /// The word that rests beside Tess while the next thing he says still goes to that room. In the room itself its
    /// title is that word already.
    var followWord: String? {
        phase == .rest ? willFollow : nil
    }

    /// The same word while its answer is still up: it comes to rest beside Tess once her layer closes.
    var willFollow: String? {
        guard let followed, followed.room == room, !Self.hearsItself(followed.room ?? ""),
              followed.title.lowercased() != room else { return nil }
        return followed.title
    }

    // MARK: He talks

    func listen(in title: String) {
        begin(.listening, title: title, site: .room)
        spoken = true
    }

    func hear(_ words: String) {
        guard phase == .listening else { return }
        heard = words
    }

    func hear(level: Double) {
        guard phase == .listening else { return }
        self.level = level
    }

    /// What he said is on its way to `address`. `question` is shown as he said it.
    func ask(_ question: String, to address: RoomAddress, site: Site) {
        guard let expert = address.expert else { return }
        let spoken = phase == .listening
        begin(.thinking, title: expert.title, site: site)
        self.spoken = spoken
        self.address = address
        self.question = question
        opening = address.text.isEmpty
        let mine = turn
        waiting = Task { [weak self] in
            for (seconds, next) in [(Self.readingAfter, Slow.reading), (Self.stillAfter, .still)] {
                let before = next == .reading ? 0 : Self.readingAfter
                try? await Task.sleep(for: .seconds(seconds - before))
                guard let self, !Task.isCancelled, turn == mine, phase == .thinking else { return }
                slow = next
            }
            try? await Task.sleep(for: .seconds(Self.givesUpAfter - Self.stillAfter))
            guard let self, !Task.isCancelled, turn == mine, phase == .thinking else { return }
            fail(.timeout, line: "")
            giveUp()
        }
    }

    // MARK: It answers

    func receive(_ event: TessRunEvent) {
        guard phase == .thinking || phase == .speaking || phase == .passed else { return }
        switch event {
        case let .speaking(speaker) where speaker.isTess:
            pass()
        case let .words(delta):
            text += delta
            // The last piece may be half a word: it waits for the space after it.
            take(text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
                .dropLast(text.last == " " ? 0 : 1))
        case let .finished(line):
            ended = true
            // No shown line ends in a full stop.
            let line = line.hasSuffix(".") && !line.hasSuffix("..") ? String(line.dropLast()) : line
            text = line
            take(line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)[...])
            if phase == .passed {
                close(after: Self.staysFor)
            } else {
                follow()
            }
        case .failed where phase == .passed:
            ended = true
            close(after: Self.staysFor)
        case .waiting, .speaking, .ghost, .refused, .tookBack, .replaced, .shell, .failed:
            break
        }
    }

    /// No answer: one line says why, in the room's own voice.
    func fail(_ failure: ClaudeFailure?, line: String) {
        guard phase != .rest, phase != .stopped, phase != .cannot else { return }
        let still = address?.expert.map { TessSpeaker(agent: $0.name, title: $0.title).stillWorks } ?? nil
        turn += 1
        waiting?.cancel()
        slow = .no
        remedy = failure == .noKey || failure == .authFailed ? .key : .again
        phase = .cannot
        ended = true
        answered = true
        released = 0
        words = Self.cannotLine(failure, stillWorks: still, line: line).split(separator: " ").map(String.init)
        release()
    }

    static func cannotLine(_ failure: ClaudeFailure?, stillWorks: String?, line: String) -> String {
        let why = switch failure {
        case .noKey: "I need Claude for that, and there's no key yet"
        case .authFailed: "The Claude key didn't work, so I can't answer"
        case .capReached: "The Claude limit is reached, so I can't answer"
        case .paused: "Claude is paused, so I can't answer"
        case .network, .timeout, .busy: "I can't reach Claude right now, so I can't answer"
        case .refused, .other, nil: line.isEmpty ? "I can't answer that right now" : line
        }
        guard let stillWorks, failure != .noKey else { return why }
        return "\(why). \(stillWorks)"
    }

    /// He stopped it. His words stay for "Again".
    /// `nothingChanged`: it had started a change, and all of it was taken back.
    func stop(nothingChanged: Bool = false) {
        guard isBusy else { return }
        turn += 1
        waiting?.cancel()
        releasing?.cancel()
        releasing = nil
        slow = .no
        remedy = .again
        phase = .stopped
        ended = true
        answered = true
        words = nothingChanged ? ["Stopped,", "nothing", "changed"] : ["Stopped"]
        released = words.count
        close(after: Self.remedyStaysFor)
    }

    /// The words go and the page comes back.
    func close() {
        guard phase != .rest else { return }
        begin(.rest, title: title, site: site)
    }

    /// He is back with Tess.
    func unfollow() {
        following?.cancel()
        followed = nil
    }

    // MARK: Inside

    private func begin(_ phase: Phase, title: String, site: Site) {
        turn += 1
        for task in [releasing, waiting, closing] {
            task?.cancel()
        }
        releasing = nil
        self.phase = phase
        self.title = title
        self.site = site
        slow = .no
        text = ""
        question = ""
        heard = ""
        words = []
        tessWords = []
        released = 0
        level = 0
        beat = nil
        flight = nil
        ended = false
        opening = false
        answered = false
        spoken = false
    }

    private func take(_ next: ArraySlice<String>) {
        guard !next.isEmpty else { return }
        waiting?.cancel()
        slow = .no
        if phase == .passed {
            tessWords = Array(next)
            answered = site == .layer
            return
        }
        // Words already on screen stay as they are; a different line starts where the two part.
        let same = zip(words, next).prefix { $0 == $1 }.count
        released = min(released, same)
        words = Array(next)
        phase = .speaking
        answered = true
        release()
    }

    private func pass() {
        guard phase != .passed else { return }
        waiting?.cancel()
        slow = .no
        text = ""
        released = words.count
        phase = .passed
        answered = false
        unfollow()
        guard !isStill, questionFrame != .zero, !question.isEmpty else { return }
        flight = Flight(id: turn, text: question, from: questionFrame)
        let mine = turn
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.flightSeconds))
            guard let self, turn == mine else { return }
            flight = nil
        }
    }

    /// Words come up one at a time, never faster than hers do.
    private func release() {
        guard !isStill else {
            released = words.count
            settle()
            return
        }
        guard releasing == nil else { return }
        releasing = Task { [weak self] in
            while let self, !Task.isCancelled, released < words.count {
                let word = words[released]
                released += 1
                beat = Date()
                let pause = word.last.map { ".,?!:;".contains($0) } == true ? TessWords.afterPunctuation : 0
                try? await Task.sleep(for: .seconds(TessWords.perWord + pause))
            }
            guard let self, !Task.isCancelled else { return }
            releasing = nil
            settle()
        }
    }

    /// All its words are up. After "I'm here" it listens again if he spoke; else the words stay a while and go.
    private func settle() {
        guard ended else { return }
        if phase == .speaking {
            phase = .said
            if opening, spoken, site == .room {
                invites += 1
            }
        }
        close(after: phase == .cannot ? Self.remedyStaysFor : Self.staysFor)
    }

    /// He is still reading: the words stay their whole time again.
    func keepReading() {
        guard closing != nil, [.said, .passed, .cannot, .stopped].contains(phase) else { return }
        close(after: phase == .cannot || phase == .stopped ? Self.remedyStaysFor : Self.staysFor)
    }

    /// In Tess's layer the words stay as long as the layer does.
    private func close(after seconds: Double) {
        closing?.cancel()
        guard site == .room else { return }
        let mine = turn
        closing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, !Task.isCancelled, turn == mine else { return }
            close()
        }
    }

    private func follow() {
        followed = (title, room)
        following?.cancel()
        following = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.followsFor))
            guard let self, !Task.isCancelled else { return }
            followed = nil
        }
    }
}
