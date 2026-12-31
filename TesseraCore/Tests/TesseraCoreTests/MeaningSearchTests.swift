import Foundation
@testable import TesseraCore
import Testing

/// Search by meaning with a made-up model: what is close, in what order, and which words count.
struct MeaningSearchTests {
    /// Knows a few words by their subject: strength, food, money.
    final class Made: WordVectors {
        static let subjects: [[String]] = [
            ["gym", "weights", "barbell"],
            ["dinner", "soup", "lentils"],
            ["rent", "bill"],
        ]

        func vector(for word: String) -> [Double]? {
            let vector = Self.subjects.map { $0.contains(word) ? 1.0 : 0 }
            return vector.contains(1) ? vector : nil
        }
    }

    func text(_ title: String, _ body: String = "") -> NoteSearch.Text {
        NoteSearch.Text(id: UUID(), title: title, body: body, changed: .distantPast)
    }

    @Test func aNoteIsFoundByWhatItIsAbout() async {
        let shed = text("Shed", "Paint the door\nweights by the wall, barbell above"), soup = text("Lentils")
        let found = await MeaningSearch { Made() }
            .related(to: "what was that idea about the garage gym?", in: [soup, shed])
        #expect(found.map(\.id) == [shed.id])
        #expect(found.first?.line == "weights by the wall, barbell above")
    }

    @Test func aTitleThatFitsShowsNoLine() async {
        let soup = text("Lentils", "Paint")
        let found = await MeaningSearch { Made() }.related(to: "dinner", in: [soup])
        #expect(found == [MeaningSearch.Found(id: soup.id, line: nil, closeness: 1)])
    }

    @Test func everyWordHeAsksWithCounts() async {
        let both = text("Soup bill"), one = text("Soup")
        let found = await MeaningSearch { Made() }.related(to: "rent and dinner", in: [one, both])
        #expect(found.map(\.id) == [both.id, one.id])
        #expect(found.map(\.closeness) == [1, 0.5])
    }

    @Test func aFewAreShownAndNoMore() async {
        let same = (0 ..< 10).map { text("gym \($0)") }
        let found = await MeaningSearch { Made() }.related(to: "barbell", in: same)
        #expect(found.count == MeaningSearch.limit)
    }

    @Test(arguments: ["gym", "what was that", ""])
    func withoutAModelOrASubjectNothingIsFound(said: String) async {
        let shed = text("Shed gym")
        let search = said == "gym" ? MeaningSearch { nil } : MeaningSearch { Made() }
        #expect(await search.related(to: said, in: [shed]).isEmpty)
    }

    @Test(arguments: [
        ("What was that idea about the garage gym?", ["garage", "gym"]), ("find my note on rent", ["rent"]),
        ("garage gym", ["garage", "gym"]), ("what about that", []),
    ])
    func theAskingWordsGo(said: String, subject: [String]) {
        #expect(MeaningSearch.subject(of: said) == subject)
    }

    @Test func aTextIsReadInLines() {
        #expect(MeaningSearch.pieces(of: text("Plan", "Plan\n\n one \ntwo")) == ["Plan", "one", "two"])
        #expect(MeaningSearch.pieces(of: text("", String(repeating: "x", count: 900))).first?.count
            == MeaningSearch.maxLine)
    }
}

#if canImport(NaturalLanguage)
    /// How good Apple's word model is at this, on made-up notes, free and on the machine. Run it on the Mac and read
    /// the lines that start with "MEANING".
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

        @Test func theRightNoteIsAmongTheFirstFour() async {
            let texts = (Self.notes + Self.others)
                .map { NoteSearch.Text(id: UUID(), title: $0, body: $0, changed: .distantPast) }
            let search = MeaningSearch { SystemWordVectors() }
            let clock = ContinuousClock(), start = clock.now
            var first = 0, shown = 0
            for (ask, index) in Self.asks {
                let ranked = await search.related(to: ask, in: texts, limit: texts.count)
                let place = ranked.firstIndex { $0.id == texts[index].id }.map { $0 + 1 } ?? 0
                first += place == 1 ? 1 : 0
                shown += (1 ... MeaningSearch.limit).contains(place) ? 1 : 0
                print("MEANING \(ask): right at \(place); top \(ranked.first?.closeness ?? 0)")
            }
            // Something always comes back for these: why a screen may only say "might be related".
            for ask in Self.nothing {
                let top = await search.related(to: ask, in: texts).first?.closeness ?? 0
                print("MEANING nothing for \(ask): top \(top)")
            }
            print("MEANING of \(Self.asks.count) in \(texts.count) notes: first \(first), in the first "
                + "\(MeaningSearch.limit) \(shown), took \(clock.now - start)")
            // 11 and 15 on a Mac on Dec 30; Apple may change its model.
            #expect(first >= 8)
            #expect(shown >= 13)
        }
    }
#endif
