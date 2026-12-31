import Foundation

/// Turns a word into numbers, so words about the same thing lie close together. Apple's on the phone, a made-up one in
/// tests.
public protocol WordVectors: AnyObject {
    func vector(for word: String) -> [Double]?
}

/// Finds things by what they are about when the words differ ("garage gym" finds "weights in the shed"): one search
/// for every app and for Tess. Each word he asks with is held against the nearest word of a line.
///
/// It can't tell that nothing fits: on a Mac (Dec 30, 16 made-up questions in 40 one-line notes) the right note was
/// first for 11 and in the first 4 for 15, but a question no note answers scored as high as right ones. So what it
/// finds is a guess: ask it only when `NoteSearch` finds nothing, and say on the screen that these may be related.
/// Comparing whole sentences instead put only 7 in the first 4.
///
/// It runs on the phone alone. What it knows of a word is kept in memory only and never saved, so note text reaches no
/// backup, log or widget through here. Private things are the caller's to leave out before it asks.
///
/// An actor, because Apple's model can crash when two tasks use one instance at once.
public actor MeaningSearch {
    public static let shared = MeaningSearch { SystemWordVectors() }

    public struct Found: Equatable, Sendable {
        public let id: UUID
        /// The line that fits best, when that isn't the title.
        public let line: String?
        /// 1 has the same words. Only good for the order: a wrong text can come as close as a right one.
        public let closeness: Double
    }

    public static let limit = 4
    /// The most of one text that is read, and the longest piece of it.
    static let maxLines = 40
    static let maxLine = 240
    /// The most words kept in memory.
    static let maxKept = 6000

    private let make: @Sendable () -> (any WordVectors)?
    private var model: (any WordVectors)?
    private var isMade = false
    private var kept: [String: [Double]] = [:]

    public init(_ make: @escaping @Sendable () -> (any WordVectors)?) {
        self.make = make
    }

    /// The things closest in meaning, closest first; none when the phone has no model for it.
    public func related(to sentence: String, in texts: [NoteSearch.Text], limit: Int = MeaningSearch.limit) -> [Found] {
        if kept.count > Self.maxKept {
            kept = [:]
        }
        let asked = Self.subject(of: sentence).compactMap { unit($0) }
        guard !asked.isEmpty else { return [] }
        var found: [Found] = []
        for text in texts {
            // He typed something else meanwhile: nobody waits for this one.
            guard !Task.isCancelled else { return [] }
            var best: (line: String?, closeness: Double)?
            for piece in Self.pieces(of: text) {
                let closeness = closeness(of: asked, to: piece)
                if closeness > best?.closeness ?? 0 {
                    best = (piece == text.title ? nil : piece, closeness)
                }
            }
            if let best {
                found.append(Found(id: text.id, line: best.line, closeness: best.closeness))
            }
        }
        found.sort { ($0.closeness, $0.id.uuidString) > ($1.closeness, $1.id.uuidString) }
        return Array(found.prefix(limit))
    }

    /// Each asked word against the nearest word of the line, averaged.
    private func closeness(of asked: [[Double]], to line: String) -> Double {
        let said = Self.words(of: line).compactMap { unit($0) }
        guard !said.isEmpty else { return 0 }
        let nearest = asked.map { word in
            said.map { zip(word, $0).reduce(0) { $0 + $1.0 * $1.1 } }.max() ?? 0
        }
        return nearest.reduce(0, +) / Double(asked.count)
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

    /// The words that carry meaning.
    nonisolated static func words(of text: String) -> [String] {
        text.lowercased().split { !$0.isLetter }.map(String.init).filter { $0.count > 1 && !small.contains($0) }
    }

    /// What he asks about, without the words for asking: "what was that idea about the garage gym" is garage and gym.
    nonisolated static func subject(of sentence: String) -> [String] {
        words(of: sentence).filter { !asking.contains($0) }
    }

    private static let small: Set = [
        "about", "after", "all", "am", "an", "and", "are", "as", "at", "be", "by", "did", "do", "for", "from", "get",
        "had", "has", "he", "her", "his", "how", "in", "is", "it", "me", "more", "my", "needs", "next", "not", "of",
        "off", "on", "or", "out", "said", "she", "so", "that", "the", "there", "this", "time", "to", "too", "want",
        "was", "what", "when", "while", "with", "without",
    ]

    private static let asking: Set = [
        "anything", "down", "find", "idea", "note", "notes", "one", "please", "say", "show", "something", "thing",
        "where", "which", "write", "wrote",
    ]

    // MARK: Vectors

    /// The word's vector at length 1.
    private func unit(_ word: String) -> [Double]? {
        if let known = kept[word] {
            return known.isEmpty ? nil : known
        }
        if !isMade {
            model = make()
            isMade = true
        }
        guard let model else { return nil }
        let raw = model.vector(for: word) ?? []
        let length = raw.reduce(0) { $0 + $1 * $1 }.squareRoot()
        let vector = length > 0 ? raw.map { $0 / length } : []
        kept[word] = vector
        return vector.isEmpty ? nil : vector
    }
}
