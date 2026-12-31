import Foundation
import Observation
import TesseraCore

/// What he says while an earlier ask is still going waits its turn here, in the order he said it: a second ask never
/// stops the first. An ask has the turn until what it changed has landed (`leave`). Design's ruling "a second ask waits
/// its turn" (tess-built-rooms) says what he sees; docs/ai/harness/direct-talk.md, "Several at once", how it works.
@MainActor @Observable
public final class AskLine {
    /// One ask's place.
    @MainActor
    public final class Place {
        public nonisolated let id = UUID()
        /// As he said it.
        public let text: String
        /// The room expert it is said to, by agent name; nil is Tess.
        public let expert: String?
        /// The same words sent again within `TessRun.sameAskWindow`: it goes along with the first and asks nothing new.
        public let twin: Place?
        /// It was taken out before it ran, so there is nothing to say about it.
        public internal(set) var isOut = false
        /// It has the turn (Claude's); what the phone does by itself never needs one.
        public internal(set) var isRunning = false
        /// Its answer is out and what it changed has landed; it keeps its place only so the answer can be read.
        public internal(set) var isDone = false
        /// Runs in the same moment it leaves `waiting` for its turn, so his line is never off the screen in between.
        public var onTurn: (@MainActor () -> Void)?
        let at: Date
        fileprivate var wake: CheckedContinuation<Void, Never>?
        /// It has asked for its turn and waits for it.
        var isAsleep: Bool {
            wake != nil
        }

        init(text: String, expert: String?, twin: Place?, at: Date) {
            self.text = text
            self.expert = expert
            self.twin = twin
            self.at = at
        }
    }

    /// An ask that isn't done and won't start by itself: he can let it go on.
    public struct Held: Codable, Equatable, Sendable {
        public var text: String
        public var expert: String?
        public var at: Date
    }

    public struct Offer: Equatable, Sendable {
        public enum Why: Equatable, Sendable {
            /// He stopped the one before them.
            case stopped
            /// Claude couldn't be reached: the one that failed is first.
            case unreachable
            /// They were waiting when the app was closed.
            case closed
        }

        public var why: Why
        public var asks: [Held]
    }

    public private(set) var places: [Place] = []
    /// What he can touch "Go on" or "Again" for.
    public private(set) var offer: Offer?
    /// Tess asked him something: what he says next answers her, and what waits goes on waiting.
    public private(set) var expectsReply = false
    /// Where the waiting asks are kept in case the app is closed (his words, on this phone only, never in a backup);
    /// nil
    /// keeps nothing.
    @ObservationIgnored private let url: URL?
    /// The file hasn't been read yet: the phone was locked. Until it is, it is neither written over nor deleted.
    @ObservationIgnored private var unread = true

    public init(url: URL? = nil, now: Date = .now, calendar: Calendar = .current) {
        self.url = url
        if readKept(now: now, calendar: calendar) {
            save()
        }
    }

    /// Takes in what is kept on file, once it can be read, ahead of anything offered since. True when a file was read.
    @discardableResult
    private func readKept(now: Date, calendar: Calendar) -> Bool {
        guard unread, let url else { return false }
        guard let data = try? Data(contentsOf: url) else {
            unread = FileManager.default.fileExists(atPath: url.path)
            return false
        }
        unread = false
        guard let kept = try? JSONDecoder().decode([Held].self, from: data) else { return false }
        // "To six" may mean something else tomorrow.
        let today = kept.filter { calendar.isDate($0.at, inSameDayAs: now) }
        if !today.isEmpty {
            if offer == nil {
                offer = Offer(why: .closed, asks: today)
            } else {
                offer?.asks.insert(contentsOf: today, at: 0)
            }
        }
        return true
    }

    /// Those that were heard and wait for their turn, for the screen.
    public var waiting: [Place] {
        guard let first = places.first(where: { !$0.isOut }), first.isRunning || expectsReply else {
            return Array(places.filter { !$0.isOut && $0.twin == nil }.dropFirst())
        }
        return places.filter { !$0.isOut && $0.twin == nil && !$0.isRunning }
    }

    /// Something he said is still being done.
    public var isBusy: Bool {
        places.contains { !$0.isOut && !$0.isDone }
    }

    func join(_ text: String, expert: String?, at date: Date) -> Place {
        let twin = places.first {
            $0.twin == nil && !$0.isOut && !$0.isDone && $0.text == text && $0.expert == expert
                && date.timeIntervalSince($0.at) < TessRun.sameAskWindow
        }
        let place = Place(text: text, expert: expert, twin: twin, at: date)
        // Something new makes an old offer out of date.
        offer = nil
        if expectsReply {
            expectsReply = false
            places.insert(place, at: 0)
        } else {
            places.append(place)
        }
        save()
        return place
    }

    /// Waits until everything said before it has landed. False when it was taken out while it waited.
    public func turn(_ place: Place) async -> Bool {
        while !place.isOut {
            if place.isRunning {
                return true
            }
            if let twin = place.twin, twin.isOut || twin.isDone || !places.contains(where: { $0 === twin }) {
                // The first one was taken out, or has landed already: nothing is asked twice.
                place.isOut = true
            } else if hasTurn(place.twin ?? place) {
                start(place)
                save()
                return true
            } else {
                await withCheckedContinuation { place.wake = $0 }
            }
        }
        return false
    }

    /// It is finished and what it changed has landed: the next one goes, once its answer has been up for `reading`.
    public func leave(_ place: Place, reading: Duration? = nil) {
        place.isDone = true
        guard let reading, !waiting.isEmpty else {
            places.removeAll { $0 === place }
            return changed()
        }
        Task {
            try? await Task.sleep(for: reading)
            places.removeAll { $0 === place }
            changed()
        }
    }

    /// Her answer asked him something. `false` once he has let it pass.
    public func expectReply(_ expects: Bool) {
        expectsReply = expects && !waiting.isEmpty
        changed()
    }

    /// Nothing that waits starts by itself any more; he is offered it.
    func hold(_ why: Offer.Why, after failed: Place? = nil) {
        let held = waiting
        guard !held.isEmpty else { return }
        for place in held {
            place.isOut = true
        }
        expectsReply = false
        offer = Offer(why: why, asks: ((failed.map { [$0] } ?? []) + held).map {
            Held(text: $0.text, expert: $0.expert, at: $0.at)
        })
        changed()
    }

    /// Claude can't be reached: the ones after `place` aren't tried.
    public func holdUnreachable(_ place: Place) {
        hold(.unreachable, after: place)
    }

    /// He touched it: what to ask now, in order. Or he let it go.
    @discardableResult
    public func takeOffer() -> [Held] {
        defer {
            offer = nil
            save()
        }
        return offer?.asks ?? []
    }

    #if DEBUG
        /// As if the app had been closed with these waiting (a recording on the simulator). Nothing is kept on file.
        public func reopened(with texts: [String]) {
            offer = Offer(why: .closed, asks: texts.map { Held(text: $0, expert: nil, at: .now) })
        }
    #endif

    /// The day has turned: what was kept from yesterday goes.
    public func dropOld(now: Date = .now, calendar: Calendar = .current) {
        // The app is back in front, so the phone is unlocked: what couldn't be read is offered now.
        if readKept(now: now, calendar: calendar) {
            save()
        }
        guard let offer, offer.why == .closed,
              !offer.asks.allSatisfy({ calendar.isDate($0.at, inSameDayAs: now) }) else { return }
        takeOffer()
    }

    func out(_ place: Place) {
        place.isOut = true
        changed()
    }

    private func hasTurn(_ place: Place) -> Bool {
        !expectsReply && places.first { !$0.isOut } === place
            && !places.contains { $0.isRunning && $0 !== place && $0.twin !== place }
    }

    private func start(_ place: Place) {
        guard !place.isRunning else { return }
        place.isRunning = true
        place.onTurn?()
    }

    private func changed() {
        for place in places {
            if place.wake != nil, place.twin == nil, !place.isOut, hasTurn(place) {
                start(place)
            }
            place.wake?.resume()
            place.wake = nil
        }
        save()
    }

    /// Only what hasn't started: one that was being done may have changed something already.
    private func save() {
        guard let url else { return }
        readKept(now: .now, calendar: .current)
        guard !unread else { return }
        var held = waiting.map { Held(text: $0.text, expert: $0.expert, at: $0.at) }
        if let offer, offer.why == .closed {
            held = offer.asks + held
        }
        held.removeAll { looksLikeClaudeKey($0.text) || SecretWords.mentions($0.text) }
        guard !held.isEmpty, let data = try? JSONEncoder().encode(held) else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        #if os(iOS)
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
        #else
            try? data.write(to: url, options: [.atomic])
        #endif
        var file = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? file.setResourceValues(values)
    }
}

/// What he says about the ones before, read on the phone from clear words alone. When it isn't clear the ask waits like
/// any other and Tess, who sees both, puts it right: nothing is lost to a guess.
public enum AskWords {
    /// "Stop", "cancel that", "never mind".
    public static func isStop(_ text: String) -> Bool {
        let lead = /(?:(?:no|ok|okay|please|tess|wait)\s+)*/
        let what = /(?:stop|cancel|never ?mind)(?:\s+(?:it|that|this))?|(?:forget|scratch)\s+(?:it|that|this)/
        var words = plain(text)
        words.trimPrefix(lead)
        return words.replacing(/\s+please$/, with: "").wholeMatch(of: what) != nil
    }

    /// "No, make it eggs", "no, seven", "I meant two": it stands in for the one before.
    public static func isCorrection(_ text: String) -> Bool {
        guard !isStop(text) else { return false }
        let words = plain(text)
        if words.prefixMatch(of: /(?:i meant(?! to\b)|scratch that|change that to)\s+\S/) != nil {
            return true
        }
        guard let lead = words.prefixMatch(of: /(?:(?:no|nope|wait|sorry|oh|actually)\s+)+/) else { return false }
        let rest = words[lead.range.upperBound...]
        if rest.prefixMatch(of: /(?:make (?:it|that)|change (?:it|that) to|i said|i meant(?! to\b)|not)\b/) != nil {
            return true
        }
        // Up to three words after "no," with its comma: "no workouts today" is something else.
        let said = text.lowercased().trimmingCharacters(in: .whitespaces)
        let new: Set = ["also", "and", "too", "add", "thanks", "thank", "wait", "more", "problem", "worries", "idea",
                        "way", "need", "it's", "its", "that's", "thats", "i", "i'm"]
        let short = rest.split(separator: " ").map(String.init)
        return said.prefixMatch(of: /(?:no|nope|sorry),/) != nil && (1 ... 3).contains(short.count)
            && !short.contains(where: new.contains)
    }

    /// "Never mind the gym": the words that name the ask to take out; nil when it is about something else.
    public static func dropped(_ text: String) -> [String]? {
        guard !isStop(text),
              let match = plain(text).wholeMatch(of: /(?:never ?mind|forget)(?: about)? (.+)/) else { return nil }
        let small: Set = ["the", "that", "my", "a", "an", "one", "about", "thing"]
        let named = match.1.split(separator: " ").map(String.init).filter { !small.contains($0) }
        return named.isEmpty ? nil : named
    }

    static func names(_ words: [String], _ text: String) -> Bool {
        let said = Set(plain(text).split(separator: " ").map(String.init))
        return words.allSatisfy(said.contains)
    }

    /// The first waiting ask in a room's small line, without the word that would double: "move the gym to six". Cut
    /// after a whole word, with nothing added.
    public static func small(_ texts: [String], limit: Int = 30) -> String {
        guard var first = texts.first?.trimmingCharacters(in: .whitespacesAndNewlines) else { return "" }
        first.trimPrefix(/(?i)(?:(?:and|then|next)[,\s]+)+/)
        while let last = first.last, ".!?,".contains(last) {
            first.removeLast()
        }
        if first.count > limit {
            var cut = first.prefix(limit + 1)
            cut = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut.prefix(limit)
            first = String(cut)
        }
        // Dictation starts with a capital; in the middle of a line only "I" keeps it.
        let word = first.prefix { $0.isLetter }
        if word.count > 1, word.dropFirst().allSatisfy(\.isLowercase) {
            first = first.prefix(1).lowercased() + first.dropFirst()
        }
        return first + (texts.count > 1 ? ", and \(texts.count - 1) more" : "")
    }

    private static func plain(_ text: String) -> String {
        text.lowercased().replacing("’", with: "'").replacing(/[,.!?…]+/, with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

public extension TessRun {
    /// He said it now, so it gets its place at once. Nil when it only took an earlier one out ("never mind the gym"). A
    /// clear correction stands in for the ask said just before it.
    func lineUp(_ text: String, expert: String? = nil) -> AskLine.Place? {
        let open = line.places.filter { !$0.isOut && !$0.isDone && $0.twin == nil }
        if let words = AskWords.dropped(text), let named = open.last(where: { AskWords.names(words, $0.text) }) {
            if !(named.isRunning && replace(line: { Self.droppedLine(named.text, whole: $0) })) {
                line.out(named)
            }
            return nil
        }
        if AskWords.isCorrection(text), !line.expectsReply, let last = open.last,
           !(last.isRunning && replace(line: { Self.droppedLine(last.text, whole: $0) }))
        {
            // It never reached her, and "make it eggs" means nothing without it.
            _ = conversation.append(role: .user, text: last.text, at: now())
            line.out(last)
        }
        return line.join(text, expert: expert, at: now())
    }

    /// Stops the one being done and takes its changes back. What waits starts nothing by itself: he is offered it.
    /// Returns whether all it had changed was taken back, or nil when it had changed nothing.
    @discardableResult
    func stopCurrent() -> Bool? {
        let running = line.places.first { !$0.isOut && !$0.isDone }
        line.hold(.stopped)
        if !isAsking, let running {
            // The phone is still reading it.
            line.out(running)
        }
        return cancel()
    }

    internal static func droppedLine(_ text: String, whole: Bool?) -> String {
        "Dropped “\(short(text))”" + (whole == false ? ", but not all of it could be taken back" : "")
    }
}

public extension ClaudeFailure {
    /// The next ask would fail the same way.
    var stopsTheNext: Bool {
        switch self {
        case .noKey, .authFailed, .network, .timeout, .capReached, .busy, .paused: true
        case .refused, .other: false
        }
    }
}
