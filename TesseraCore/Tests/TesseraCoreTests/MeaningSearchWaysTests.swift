import Foundation
@testable import TesseraCore
import Testing

#if canImport(NaturalLanguage) && canImport(FoundationModels)
    import FoundationModels
    import NaturalLanguage

    /// Which way of searching by meaning is worth having, on made-up notes, free and on the machine: Apple's sentence
    /// model as it is, the same with what all notes share taken away, word by word, and Apple's language model naming
    /// words to search for. Nothing here is used by the app: run it on a Mac (`swift test --filter MeaningSearchWays`)
    /// and read the lines that start with "WAYS".
    struct MeaningSearchWaysTests {
        /// Notes about none of the questions, so finding one is as hard as in a real pile.
        static let others = [
            "Call the bank about the new card", "Haircut every five weeks looks right", "The blue mug has a chip",
            "Ana starts her new job in March", "Try the corner table at the cafe", "Umbrella left at the office",
            "Backup of the photos is on the small drive", "Window seat on the left for the view",
            "Ask Leo about the board game night", "The printer needs the black cartridge",
            "Good podcast on the history of maps", "Shoes size 43 in that brand", "Wifi name is on the back of the box",
            "Return the drill to the neighbour upstairs", "Candles for the shelf, not the table",
            "Museum is free on the first Sunday", "Vacuum behind the sofa", "Email the form before Friday",
            "The song from the ending credits", "Keep the receipt for the lamp", "Coffee after two keeps me up",
            "Ideas for the slide on pricing", "The key sticks, turn it left first", "Paint the birdhouse with the kids",
        ]

        typealias Score = (_ ask: String, _ notes: [String]) async -> [Double]

        static func unit(_ vector: [Double]?) -> [Double]? {
            guard let vector else { return nil }
            let length = vector.reduce(0) { $0 + $1 * $1 }.squareRoot()
            return length > 0 ? vector.map { $0 / length } : nil
        }

        static func dot(_ one: [Double], _ two: [Double]) -> Double {
            zip(one, two).reduce(0) { $0 + $1.0 * $1.1 }
        }

        static func sentences(_ ask: String, _ notes: [String]) -> [Double] {
            guard let model = NLEmbedding.sentenceEmbedding(for: .english),
                  let asked = unit(model.vector(for: ask.lowercased())) else { return notes.map { _ in 0 } }
            return notes.map { note in unit(model.vector(for: note.lowercased())).map { dot(asked, $0) } ?? 0 }
        }

        /// Sentence vectors all lean the same way; without that lean, what is left is what each is about.
        static func centered(_ ask: String, _ notes: [String]) -> [Double] {
            guard let model = NLEmbedding.sentenceEmbedding(for: .english),
                  let asked = unit(model.vector(for: ask.lowercased())) else { return notes.map { _ in 0 } }
            let vectors = notes.map { unit(model.vector(for: $0.lowercased())) }
            let known = vectors.compactMap(\.self)
            guard !known.isEmpty else { return notes.map { _ in 0 } }
            let mean = asked.indices.map { index in known.reduce(0) { $0 + $1[index] } / Double(known.count) }
            func off(_ vector: [Double]) -> [Double]? {
                unit(zip(vector, mean).map { $0 - $1 })
            }
            guard let ask = off(asked) else { return notes.map { _ in 0 } }
            return vectors.map { $0.flatMap(off).map { dot(ask, $0) } ?? 0 }
        }

        private static let small: Set = [
            "a", "about", "after", "all", "am", "an", "and", "are", "as", "at", "be", "by", "did", "do", "for", "from",
            "get", "had", "has", "he", "her", "his", "how", "i", "in", "is", "it", "me", "more", "my", "needs", "next",
            "not", "of", "off", "on", "or", "out", "said", "she", "so", "that", "the", "there", "this", "time", "to",
            "too", "want", "was", "what", "when", "while", "with", "without",
        ]

        static func content(_ text: String) -> [String] {
            text.lowercased().split { !$0.isLetter }.map(String.init).filter { !small.contains($0) }
        }

        /// Each word he asks with against the nearest word of the note, averaged.
        static func words(_ ask: String, _ notes: [String]) -> [Double] {
            guard let model = NLEmbedding.wordEmbedding(for: .english) else { return notes.map { _ in 0 } }
            let asked = content(ask).compactMap { unit(model.vector(for: $0)) }
            guard !asked.isEmpty else { return notes.map { _ in 0 } }
            return notes.map { note in
                let said = content(note).compactMap { unit(model.vector(for: $0)) }
                guard !said.isEmpty else { return 0 }
                return asked.reduce(0) { sum, word in sum + (said.map { dot(word, $0) }.max() ?? 0) }
                    / Double(asked.count)
            }
        }

        static func both(_ ask: String, _ notes: [String]) -> [Double] {
            zip(centered(ask, notes), words(ask, notes)).map { $0 + $1 }
        }

        /// Apple's language model names words such a note might hold; then it is a plain search for them.
        static func named(_ ask: String, _ notes: [String]) async -> [Double] {
            let session = LanguageModelSession(instructions: """
            Someone looks for a short note they wrote. Name 12 single words the note might contain: the thing itself, \
            its parts, and what one does with it. Only the words, separated by commas.
            """)
            guard let reply = try? await session.respond(to: ask).content else { return notes.map { _ in 0 } }
            let wanted = Set((content(reply) + content(ask)).map(stem))
            return notes.map { note in Double(Set(content(note).map(stem)).intersection(wanted).count) }
        }

        private static func stem(_ word: String) -> String {
            for ending in ["ing", "es", "s", "ed"] where word.count > ending.count + 3 && word.hasSuffix(ending) {
                return String(word.dropLast(ending.count))
            }
            return word
        }

        @Test func whichWayFindsTheRightNote() async {
            let notes = MeaningSearchQualityTests.notes + Self.others
            var ways: [(String, Score)] = [("sentences", Self.sentences), ("centered", Self.centered),
                                           ("words", Self.words), ("centered+words", Self.both)]
            if case .available = SystemLanguageModel.default.availability {
                ways.append(("named", Self.named))
            } else {
                print("WAYS named: Apple's language model isn't available here")
            }
            for (name, score) in ways {
                let clock = ContinuousClock(), start = clock.now
                var first = 0, four = 0, right: [Double] = [], none: [Double] = []
                for (ask, index) in MeaningSearchQualityTests.asks {
                    let scores = await score(ask, notes)
                    // Ties count against it.
                    let place = scores[index] <= 0 ? 99
                        : scores.indices.count { $0 != index && scores[$0] >= scores[index] } + 1
                    first += place == 1 ? 1 : 0
                    four += place <= 4 ? 1 : 0
                    right.append(scores[index])
                    print("WAYS \(name) | \(ask): right at \(place), \(scores[index]); top \(scores.max() ?? 0)")
                }
                for ask in MeaningSearchQualityTests.nothing {
                    let top = await score(ask, notes).max() ?? 0
                    none.append(top)
                    print("WAYS \(name) | nothing for \(ask): top \(top)")
                }
                // How many right notes stand above everything a question without an answer finds.
                let bar = none.max() ?? 0
                print("WAYS \(name) of \(right.count) in \(notes.count) notes: first \(first), in the top 4 \(four), "
                    + "above every wrong answer \(right.count { $0 > bar }), took \(clock.now - start)")
            }
        }
    }
#endif
