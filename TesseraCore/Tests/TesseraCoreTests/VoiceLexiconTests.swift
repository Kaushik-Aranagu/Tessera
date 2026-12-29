import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

@Suite("Voice lexicon")
@MainActor
struct VoiceLexiconTests {
    /// Every exercise the app knows, as if he used them all: the hardest case for leaving his words alone.
    static func everything() -> VoiceLexicon {
        var out = VoiceLexicon()
        for seed in ExerciseLibrary.seeds {
            out.add(seed.name, boost: 8, kind: .exercise)
            for name in [seed.name] + seed.aliases {
                out.knows(exercise: name)
            }
        }
        for food in ["Milk", "Oat milk", "Grapes", "Corn flakes", "Buttermilk", "Green beans", "Chicken breast", "Rice",
                     "Lime juice", "Beef stock", "Sweet potatoes", "Eggs", "Yogurt"]
        {
            out.add(food, boost: 6, kind: .food)
        }
        for made in ["Coffee", "Everyday", "Plants"] {
            out.add(made, boost: 5)
        }
        return out
    }

    @Test(arguments: [
        ("log romanian dead lift", "log Romanian Deadlift"),
        ("log romanian dead left", "log Romanian Deadlift"),
        ("Goblet squad, three sets of ten.", "Goblet Squat, three sets of ten."),
        ("lap pulldown 60 for 10", "Lat Pulldown 60 for 10"),
        ("do hip trust next", "do Hip Thrust next"),
        ("add cornflakes and butter milk", "add Corn flakes and Buttermilk"),
    ])
    func aNameHeardWrongIsPutRight(said: String, right: String) {
        #expect(Self.everything().resolve(said) == right)
    }

    /// Ordinary sentences, other foods, plurals, numbers and other exercises: not one word may change.
    @Test(arguments: [
        "add grape jelly and a green bean salad", "buy red beets and goat milk", "lemon juice, not lime",
        "chicken breasts for dinner", "a sweet potato", "move the barbell now", "eighty for eight",
        "I bench pressed 80 today",
        "how was my week", "log goblet squats", "calf raised", "front squat, back squat",
        "every day I drink coffee", "open the deck", "remind me to call Ravi at two", "squash for five people",
        "press the shirt", "roll the dough", "drop to seventy for ten", "add silk to the list", "leg day tomorrow",
        "pull up the recipe", "I need to sit up straight", "step up my game", "wake me at 6:45", "", "  two  spaces ",
        "dumbbell. Row the boat", "beef steak and rice", "no, make it eggs", "plank of wood", "dip the bread in oil",
        "my back hurts a bit", "note bar felt heavy", "same again", "82.5 for 6", "yoghurt and rye bread",
    ])
    func whatHeSaidStays(sentence: String) {
        #expect(Self.everything().resolve(sentence) == sentence)
    }

    /// No exercise turns into another, said by any of its names, in the singular or the plural.
    @Test func noExerciseBecomesAnother() {
        let lexicon = Self.everything()
        for name in ExerciseLibrary.seeds.flatMap({ [$0.name] + $0.aliases }) {
            for said in [name, name.lowercased(), name.lowercased() + "s"] {
                #expect(lexicon.resolve(said) == said)
            }
        }
    }

    /// One he uses is close to one he doesn't: "back squat" stays, though only Hack Squat is his.
    @Test func anExerciseHeDoesNotUseIsStillWhatHeSaid() {
        var lexicon = VoiceLexicon()
        lexicon.add("Hack Squat", boost: 8, kind: .exercise)
        #expect(lexicon.resolve("back squat") == "Hack Squat", "nothing says that it is an exercise")
        lexicon.knows(exercise: "Back Squat")
        #expect(lexicon.resolve("back squat") == "back squat")
    }

    @Test func aNameOnScreenIsOnlyAHint() {
        let lexicon = VoiceLexicon(names: [("Every day notes", 5), ("Call Mum", 2)])
        #expect(lexicon.resolve("everyday notes") == "everyday notes" && lexicon.resolve("call mom") == "call mom")
        #expect(lexicon.contextualStrings(limit: 1) == ["Every day notes"])
    }

    @Test func theHintsKeepToApplesLimit() {
        let names = (0 ..< 150).map { (name: "Name \($0)", boost: Double($0)) }
        let hints = VoiceLexicon(names: names + [("a much longer name than anybody says", 999)]).contextualStrings()
        #expect(hints.count == 100 && hints.first == "Name 149")
        #expect(VoiceLexicon(names: names).contextualStrings(limit: 500).count == 100)
    }

    @Test func moneyNamesNeverReachTheRecogniser() {
        let frame = TessFrame(room: "purse", elements: [
            ElementMeaning(place: .page, items: [
                ElementItem(kind: "spend", name: "Rent", taint: .deviceOnly),
                ElementItem(kind: "note", name: "Groceries"),
            ]),
        ])
        let strings = frame.vocabulary.contextualStrings()
        #expect(strings.contains("Groceries"))
        #expect(!strings.contains("Rent"))
    }

    /// His own names go in from anywhere in the app, what is on screen first, and nothing private.
    @Test func hisOwnNamesAreHeardFromAnyScreen() throws {
        let store = try ObjectStore(context: TesseraContext(url: nil))
        let engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        for name in ["Goblet Squat", "Romanian Deadlift"] {
            let exercise = try #require(TessGrammar(store: store, classes: engine.classes).resolveExercise(name))
            try engine.perform(LogExercise(exercise: exercise.id, weight: 40, reps: 8, sets: 1), by: .user)
        }
        for food in ["Oat milk", "Ozempic"] {
            try engine.perform(AddGroceries(lines: [food]), by: .user)
        }
        let frame = TessFrame(room: "bridge", elements: [
            ElementMeaning(place: .page, items: [ElementItem(kind: "task", name: "Call the dentist")]),
        ])
        let lexicon = VoiceLexicon(engine: engine, frame: frame, experts: ["Deck"])
        let hints = lexicon.contextualStrings()
        #expect(hints.first == "Call the dentist")
        #expect(Set(hints).isSuperset(of: ["Goblet Squat", "Romanian Deadlift", "Oat milk", "Deck"]))
        #expect(!hints.contains("Ozempic") && hints.count <= 100)
        #expect(lexicon.resolve("log goblet squad 3 sets of 8") == "log Goblet Squat 3 sets of 8")
        #expect(lexicon.resolve("log back squat") == "log back squat")
    }
}
