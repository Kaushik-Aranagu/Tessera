import Foundation

/// Turns a sentence into numbers, so sentences about the same thing lie close together. Apple's on the phone, a made-up
/// one in tests.
public protocol SentenceVectors: AnyObject {
    func vector(for text: String) -> [Double]?
}

/// Finds things by what they are about when the words differ ("garage gym" finds "weights in the shed"): one search
/// for every app and for Tess. The word search (`NoteSearch`) answers first; this adds what it missed.
///
/// It runs on the phone alone. What it knows of a text is kept in memory only and never saved, so note text reaches no
/// backup, log or widget through here. Private things are the caller's to leave out before it asks.
///
/// An actor, because Apple's model can crash when two tasks use one instance at once.
public actor MeaningSearch {
    public static let shared = MeaningSearch { SystemSentenceVectors() }

    public struct Found: Equatable, Sendable {
        public let id: UUID
        /// The line that fits best, when that isn't the title.
        public let line: String?
        /// 1 is the same sentence, 0 has nothing to do with it.
        public let closeness: Double
    }

    /// How close a line must be. On a Mac (Dec 30, 16 made-up questions) the right note came first in 6 and reached
    /// 0.53 at most, and wrong ones came as close, so this shows nothing: not ready for a screen.
    public static let floor = 0.55
    /// Among many texts a match must also stand out from the rest by this many standard deviations.
    static let standsOut = 1.5
    static let enoughToCompare = 8
    public static let limit = 3
    /// The most of one text that is read, and the longest piece of it.
    static let maxLines = 40
    static let maxLine = 240
    /// The most lines kept in memory.
    static let maxKept = 6000

    private let make: @Sendable () -> (any SentenceVectors)?
    private var model: (any SentenceVectors)?
    private var isMade = false
    private var kept: [String: [Double]] = [:]

    public init(_ make: @escaping @Sendable () -> (any SentenceVectors)?) {
        self.make = make
    }

    /// The things closest in meaning, closest first; none when the phone has no model for it.
    public func find(_ sentence: String, in texts: [NoteSearch.Text], limit: Int = MeaningSearch.limit,
                     floor: Double = MeaningSearch.floor) -> [Found]
    {
        let ranked = rank(sentence, in: texts)
        guard !ranked.isEmpty else { return [] }
        var bar = floor
        if ranked.count >= Self.enoughToCompare {
            let mean = ranked.reduce(0) { $0 + $1.closeness } / Double(ranked.count)
            let spread = (ranked.reduce(0) { $0 + pow($1.closeness - mean, 2) } / Double(ranked.count)).squareRoot()
            bar = max(bar, mean + Self.standsOut * spread)
        }
        return Array(ranked.filter { $0.closeness >= bar }.prefix(limit))
    }

    /// Every text with how close it comes, closest first.
    func rank(_ sentence: String, in texts: [NoteSearch.Text]) -> [Found] {
        let asked = Self.subject(of: sentence)
        guard !asked.isEmpty, let ask = unit(asked) else { return [] }
        if kept.count > Self.maxKept {
            kept = [:]
        }
        var found: [Found] = []
        for text in texts {
            // He typed something else meanwhile: nobody waits for this one.
            guard !Task.isCancelled else { return [] }
            var best: (line: String?, closeness: Double)?
            for piece in Self.pieces(of: text) {
                guard let vector = unit(piece) else { continue }
                let closeness = zip(ask, vector).reduce(0) { $0 + $1.0 * $1.1 }
                if best.map({ closeness > $0.closeness }) ?? true {
                    best = (piece == text.title ? nil : piece, closeness)
                }
            }
            if let best {
                found.append(Found(id: text.id, line: best.line, closeness: best.closeness))
            }
        }
        return found.sorted { ($0.closeness, $0.id.uuidString) > ($1.closeness, $1.id.uuidString) }
    }

    /// Word matches with every word first, then what is close in meaning, then the partial word matches; each once.
    public nonisolated static func joined(_ words: [NoteSearch.Match], with meaning: [Found]) -> [NoteSearch.Match] {
        let whole = words.filter(\.isWhole)
        let close = meaning.map { NoteSearch.Match(id: $0.id, line: $0.line, isWhole: false) }
        var seen = Set<UUID>()
        return (whole + close + words.filter { !$0.isWhole }).filter { seen.insert($0.id).inserted }
    }

    // MARK: Text

    /// The title, then the lines, cut to a length one meaning fits in.
    nonisolated static func pieces(of text: NoteSearch.Text) -> [String] {
        let lines = text.body.split(whereSeparator: \.isNewline).prefix(maxLines)
        var seen = Set<String>()
        return ([text.title] + lines.map(String.init))
            .map { String($0.trimmingCharacters(in: .whitespaces).prefix(maxLine)) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// What he asks about, without the words for asking: "what was that idea about the garage gym" is "garage gym".
    nonisolated static func subject(of sentence: String) -> String {
        let text = sentence.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "?.!")))
        let asking: Set = ["what", "was", "that", "the", "a", "an", "my", "did", "do", "i", "note", "notes", "idea",
                           "thing", "find", "show", "me", "where", "is", "about", "on", "wrote", "write", "down",
                           "said", "say", "something", "anything", "of", "for", "to", "please", "which", "one"]
        let rest = text.split(separator: " ").drop { asking.contains($0.lowercased()) }.joined(separator: " ")
        return rest.isEmpty ? text : rest
    }

    // MARK: Vectors

    /// The text's vector at length 1.
    private func unit(_ text: String) -> [Double]? {
        let key = text.lowercased()
        if let known = kept[key] {
            return known.isEmpty ? nil : known
        }
        if !isMade {
            model = make()
            isMade = true
        }
        guard let model else { return nil }
        let raw = model.vector(for: key) ?? []
        let length = raw.reduce(0) { $0 + $1 * $1 }.squareRoot()
        let vector = length > 0 ? raw.map { $0 / length } : []
        kept[key] = vector
        return vector.isEmpty ? nil : vector
    }
}
