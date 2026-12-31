import Foundation
@testable import TesseraCore
import Testing

struct RoutineCueTests {
    @Test(arguments: [("Read after Journal", "Read", "Journal"), ("Walk, after dinner.", "Walk", "dinner"),
                      ("Stretch After I wake up", "Stretch", "I wake up"),
                      ("Look after plants after lunch", "Look after plants", "lunch"),
                      ("Read after looking after plants", "Read", "looking after plants"),
                      ("Take vitamins after lunch", "Take vitamins", "lunch"),
                      ("Clean up after dinner", "Clean up", "dinner")])
    func aNameSaysWhatItComesAfter(_ typed: String, _ name: String, _ after: String) {
        let cue = RoutineCue.split(typed)
        #expect(cue?.name == name && cue?.after == after)
    }

    @Test(arguments: ["Journal", "after dinner", "Walk after ", "Afternoon walk", "Thereafter"])
    func otherNamesStayWhole(_ typed: String) {
        #expect(RoutineCue.split(typed) == nil)
    }

    @Test(arguments: ["Look after plants", "Looking after Mum", "look After the garden", "Take after photo",
                      "Clean up after the dog"])
    func afterThatBelongsToTheVerbStaysWhole(_ typed: String) {
        #expect(RoutineCue.split(typed) == nil)
    }

    @Test func itMatchesOneRoutineOnly() {
        let titles = [(1, "Journal"), (2, "Read"), (3, "read")].map { (id: $0.0, title: $0.1) }
        #expect(RoutineCue.match("journal", in: titles) == 1)
        #expect(RoutineCue.match("Read", in: titles) == nil && RoutineCue.match("dinner", in: titles) == nil)
    }
}
