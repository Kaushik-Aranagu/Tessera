import Foundation
@testable import TesseraCore
import Testing

/// Search by meaning with a made-up model: what is close, what stays out, and how it joins the word search.
struct MeaningSearchTests {
    /// Knows a few words by their subject: strength, food, money.
    final class Made: SentenceVectors {
        static let subjects: [[String]] = [
            ["gym", "weights", "barbell"],
            ["dinner", "soup", "lentils"],
            ["rent", "bill"],
        ]

        func vector(for text: String) -> [Double]? {
            let words = Set(text.split { !$0.isLetter }.map(String.init))
            let vector = Self.subjects.map { subject in Double(subject.count { words.contains($0) }) }
            return vector.contains { $0 > 0 } ? vector : nil
        }
    }

    func text(_ title: String, _ body: String = "") -> NoteSearch.Text {
        NoteSearch.Text(id: UUID(), title: title, body: body, changed: .distantPast)
    }

    @Test func aNoteIsFoundByWhatItIsAbout() async {
        let shed = text("Shed", "Paint the door\nweights by the wall, barbell above"), soup = text("Lentils")
        let found = await MeaningSearch { Made() }.find("what was that idea about the garage gym?", in: [soup, shed])
        #expect(found.map(\.id) == [shed.id])
        #expect(found.first?.line == "weights by the wall, barbell above")
    }

    @Test func aTitleThatFitsShowsNoLine() async {
        let soup = text("Lentils", "Paint")
        let found = await MeaningSearch { Made() }.find("dinner", in: [soup])
        #expect(found == [MeaningSearch.Found(id: soup.id, line: nil, closeness: 1)])
    }

    @Test func withoutAModelNothingIsFoundAndWordsStand() async {
        let shed = text("Shed gym")
        let found = await MeaningSearch { nil }.find("gym", in: [shed])
        #expect(found.isEmpty)
        #expect(MeaningSearch.joined(NoteSearch.find("gym", in: [shed]), with: found).map(\.id) == [shed.id])
    }

    @Test func whenEverythingIsAsCloseNothingStandsOut() async {
        let same = (0 ..< 10).map { text("gym \($0)") }
        let found = await MeaningSearch { Made() }.find("barbell", in: same)
        #expect(found.count <= MeaningSearch.limit)
    }

    @Test func wholeMatchesComeFirstThenMeaningThenPartOnes() {
        let whole = UUID(), part = UUID(), close = UUID()
        let words = [NoteSearch.Match(id: whole, line: nil, isWhole: true),
                     NoteSearch.Match(id: part, line: nil, isWhole: false)]
        let meaning = [close, whole].map { MeaningSearch.Found(id: $0, line: nil, closeness: 0.8) }
        #expect(MeaningSearch.joined(words, with: meaning).map(\.id) == [whole, close, part])
    }

    @Test(arguments: [
        ("What was that idea about the garage gym?", "garage gym"), ("find my note on rent", "rent"),
        ("garage gym", "garage gym"), ("what about that", "what about that"),
    ])
    func theAskingWordsGo(said: String, subject: String) {
        #expect(MeaningSearch.subject(of: said) == subject)
    }

    @Test func aTextIsReadInLines() {
        #expect(MeaningSearch.pieces(of: text("Plan", "Plan\n\n one \ntwo")) == ["Plan", "one", "two"])
        #expect(MeaningSearch.pieces(of: text("", String(repeating: "x", count: 900))).first?.count
            == MeaningSearch.maxLine)
    }
}

#if canImport(NaturalLanguage)
    /// How good Apple's model is at this, on made-up notes, free: words alone against words and meaning. Run it on the
    /// Mac and read the printed lines; `MeaningSearch.floor` is set from them.
    struct MeaningSearchQualityTests {
        static let notes = [
            "Put the weights in the shed, rubber mats on the floor", "Lentil soup needs more lemon next time",
            "Ask the landlord about the leaking tap", "Passport runs out in spring", "Stretch hips before squats",
            "Blue paint for the hallway", "Mum likes the ceramic teapot", "Bike tyre is flat again",
            "Cancel the streaming subscription", "Book on habits, chapter four was good",
            "Dentist said to floss more", "Tomatoes want more sun, move the pots", "Take the train, parking is awful",
            "Try sleeping without the phone in the room", "Learn three chords on the guitar",
            "Neighbour offered to feed the cat",
        ]
        /// What he might say, and the note he means. None shares its key words with the note.
        static let asks = [
            ("garage gym", 0), ("that dinner recipe that was too bland", 1), ("plumbing problem in the apartment", 2),
            ("travel documents", 3), ("warm up for leg day", 4), ("decorating the corridor", 5),
            ("gift for my mother", 6), ("bicycle repair", 7), ("monthly payments to stop", 8),
            ("what I was reading", 9), ("teeth", 10), ("gardening", 11), ("how to get there without driving", 12),
            ("better rest at night", 13), ("practice music", 14), ("pet sitter while away", 15),
        ]
        /// Asks no note answers.
        static let nothing = ["tax return", "swimming lessons", "laptop battery", "wedding speech"]

        @Test func meaningFindsWhatWordsMiss() async {
            let texts = Self.notes.map { NoteSearch.Text(id: UUID(), title: $0, body: $0, changed: .distantPast) }
            let search = MeaningSearch { SystemSentenceVectors() }
            var words = 0, first = 0, shown = 0
            for (ask, index) in Self.asks {
                let right = texts[index].id
                let ranked = await search.rank(ask, in: texts)
                let found = await search.find(ask, in: texts)
                let typed = NoteSearch.find(ask, in: texts)
                words += typed.prefix(3).contains { $0.id == right } ? 1 : 0
                first += ranked.first?.id == right ? 1 : 0
                shown += MeaningSearch.joined(typed, with: found).prefix(3).contains { $0.id == right } ? 1 : 0
                let place = ranked.firstIndex { $0.id == right }.map { $0 + 1 } ?? 0
                print("MEANING \(ask): right at \(place), \(ranked.first { $0.id == right }?.closeness ?? 0); "
                    + "top \(ranked.first?.closeness ?? 0)")
            }
            var wrong = 0
            for ask in Self.nothing {
                let found = await search.find(ask, in: texts), ranked = await search.rank(ask, in: texts)
                wrong += found.isEmpty ? 0 : 1
                print("MEANING nothing for \(ask): shows \(found.count), top \(ranked.first?.closeness ?? 0)")
            }
            print("MEANING of \(Self.asks.count): words \(words), first by meaning \(first), shown \(shown); "
                + "of \(Self.nothing.count) with no answer, \(wrong) show something")
            #expect(first > words, "meaning puts more of them first than words do")
            #expect(wrong == 0, "a question no note answers shows nothing")
            // Measured on a Mac on Dec 30: 6 of 16 first, and wrong notes come as close as right ones, so the bar hides
            // them all. No screen uses this yet; the test says so when that changes.
            withKnownIssue("Apple's sentence model doesn't tell right from wrong well enough to show") {
                #expect(shown > words)
            }
        }
    }
#endif
