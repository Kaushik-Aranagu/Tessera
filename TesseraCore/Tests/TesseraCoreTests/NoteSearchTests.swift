import Foundation
@testable import TesseraCore
import Testing

struct NoteSearchTests {
    private let start = Date(timeIntervalSince1970: 1_798_675_200)

    private func texts(_ bodies: [String]) -> [NoteSearch.Text] {
        bodies.enumerated().map { index, body in
            NoteSearch.Text(id: UUID(), title: String(body.split(separator: "\n").first ?? ""), body: body,
                            changed: start.addingTimeInterval(Double(-index) * 86400))
        }
    }

    private func found(_ query: String, _ bodies: [String]) -> [Int] {
        let texts = texts(bodies)
        return NoteSearch.find(query, in: texts).compactMap { match in texts.firstIndex { $0.id == match.id } }
    }

    @Test func caseAccentsOrderAndEndingsDoNotMatter() {
        let bodies = ["Café by the river", "The landlord wants a photo", "Called about the boiler"]
        #expect(found("cafe", bodies) == [0])
        #expect(found("photos landlord", bodies) == [1])
        #expect(found("my note about calling", bodies) == [2])
    }

    @Test func everyWordBeatsSomeAndTheTitleBeatsTheBody() {
        let bodies = ["Garden\nBuy new gloves", "Gloves for the gym", "Gloves\nGarden ones"]
        #expect(found("garden gloves", bodies) == [0, 2], "both have one word in the title, so the newer leads")
        #expect(found("gloves", bodies) == [1, 2, 0])
    }

    @Test func mostOfTheWordsIsEnoughButOneInThreeIsNot() {
        #expect(found("boiler repair", ["The boiler is loud"]) == [0])
        #expect(found("boiler repair number", ["The boiler is loud"]).isEmpty)
        #expect(found("", ["Anything"]).isEmpty && found("zebra", ["Anything"]).isEmpty)
    }

    @Test func aMatchSaysWhetherEveryWordWasFound() {
        let texts = texts(["The boiler is loud"])
        #expect(NoteSearch.find("my boiler", in: texts).map(\.isWhole) == [true])
        #expect(NoteSearch.find("boiler repair", in: texts).map(\.isWhole) == [false])
    }

    @Test func theLineThatSaysItComesWithIt() {
        let match = NoteSearch.find("chalk", in: texts(["Garage gym\nRubber floor\nChalk that stays put"])).first
        #expect(match?.line == "Chalk that stays put")
        #expect(NoteSearch.find("garage", in: texts(["Garage gym\nRubber floor"])).first?.line == nil)
    }

    @Test func shortWordsMustBeWhole() {
        #expect(found("pt", ["Ptarmigan"]).isEmpty && found("pt", ["PT on Monday"]) == [0])
    }
}
