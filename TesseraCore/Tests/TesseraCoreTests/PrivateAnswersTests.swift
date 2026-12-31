import Foundation
@testable import TesseraCore
import Testing

/// The kept answers never change what is private: a new weight, a secret, and a warm-up all read as if judged fresh.
@MainActor
struct PrivateAnswersTests {
    @Test func aNewWeightChangesTheAnswerForANumber() {
        for _ in 0 ..< 2 {
            #expect(!ObjectPrivacy.isPrivateTitle("is 82 good?", lastWeightKg: nil))
            #expect(ObjectPrivacy.isPrivateTitle("is 82 good?", lastWeightKg: 80))
            #expect(!ObjectPrivacy.isPrivateTitle("is 82 good?", lastWeightKg: 60))
            #expect(ObjectPrivacy.isPrivateTitle("therapy at noon", lastWeightKg: 60))
            #expect(!ObjectPrivacy.isPrivateTitle("Buy a lamp", lastWeightKg: 60))
        }
    }

    @Test func aSecretIsNeverKept() {
        let answers = PrivateAnswers()
        var asked = 0
        for _ in 0 ..< 3 {
            #expect(answers.answer("my password is hunter", lastWeightKg: nil) {
                asked += 1
                return true
            })
            #expect(!answers.answer("Buy a lamp", lastWeightKg: 80) {
                asked += 10
                return false
            })
        }
        #expect(asked == 13)
    }

    @Test func warmedLabelsAreTheSameLabels() async throws {
        let store = ObjectStore.open(inMemory: true)
        let classes = try store.prepareCatalog()
        let task = try #require(classes[.task]), note = try #require(classes[.note])
        for title in [
            "Buy a lamp",
            "Take lexapro",
            "Pay rent 2100",
            "Call Dr Lin",
            "is 82 good?",
            "wifi password 4821",
        ] {
            store.create(task, title: title)
            try store.set("body", to: .text(title), on: store.create(note, title: "Note"))
        }
        PrivateAnswers.titles.forgetAll()
        PrivateAnswers.texts.forgetAll()
        let cold = PrivateWords.fullState(in: store.context, store: store, lastKg: nil).final
        PrivateAnswers.titles.forgetAll()
        PrivateAnswers.texts.forgetAll()
        await store.warmPrivateWords()
        #expect(PrivateWords.labels(in: store.context) == cold && cold.count >= 8)
    }

    /// What he writes while the first check runs is judged on its own words, never by the answer to the old ones.
    @Test func wordsWrittenDuringTheWarmUpAreJudgedFresh() async throws {
        let store = ObjectStore.open(inMemory: true)
        let classes = try store.prepareCatalog()
        let engine = ActionEngine(store: store, classes: classes)
        let taskClass = try #require(classes[.task])
        for index in 0 ..< 6000 {
            store.create(taskClass, title: "Buy lamp \(index)")
        }
        let plain = store.create(taskClass, title: "Buy a lamp")
        PrivateAnswers.titles.forgetAll()
        PrivateAnswers.texts.forgetAll()
        #expect(!ObjectPrivacy.isPrivateTitle("Buy a lamp", lastWeightKg: nil))

        var isWarm = false
        let warming = Task {
            await store.warmPrivateWords()
            isWarm = true
        }
        await Task.yield()
        #expect(!isWarm)
        try engine.perform(RenameObject(object: plain.id, title: "Take lexapro"), by: .user)
        let new = store.create(taskClass, title: "Pay rent 2100")
        // Asked in the middle, and again once it is done.
        for _ in 0 ..< 2 {
            #expect(ObjectPrivacy.shownLabel(of: plain, in: store, classes: classes) == "Private task")
            #expect(ObjectPrivacy.shownLabel(of: new, in: store, classes: classes) == "Private task")
            await warming.value
        }
        // Back to plain words: the label goes.
        try engine.perform(RenameObject(object: plain.id, title: "Buy a lamp"), by: .user)
        #expect(ObjectPrivacy.shownLabel(of: plain, in: store, classes: classes) == nil)
    }

    /// A weigh-in turns an old plain number private, and the answers for the weight before it are dropped.
    @Test func aWeighInDuringTheWarmUpCounts() async throws {
        let store = ObjectStore.open(inMemory: true)
        let classes = try store.prepareCatalog()
        let task = try store.create(#require(classes[.task]), title: "is 82 good?")
        func shown() -> String? {
            ObjectPrivacy.shownLabel(of: task, in: store, classes: classes)
        }
        #expect(shown() == nil)
        async let warming: Void = store.warmPrivateWords()
        let note = try store.create(#require(classes[.note]), title: "Weighed 82.4 kg")
        try store.set("isPrivate", to: .bool(true), on: note)
        #expect(BodyWeight.lastKg(in: store) == 82.4 && shown() == "Private task")
        await warming
        #expect(shown() == "Private task")
        // Judged ahead of a new weight, nothing is shown by it until it is written.
        await store.warmPrivateWords(weighing: 60)
        #expect(shown() == "Private task")
        try store.set("isPrivate", to: .bool(false), on: note)
        store.softDelete(note)
        #expect(shown() == nil)
    }

    /// A grocery item keeps the id of the dish it is for, and ids are random: "BF30" is not his body fat, and "78" is
    /// not his weight.
    @Test(arguments: [
        "01A2CBA2-BF2F-74D3-8FED-C9DE17E471F8", "01a2cba2-c4a4-7d20-bf31-1158a237161b",
        "01A2CBA2-0078-7D20-8F31-1158A237161B", "78A2CBA2-C4A4-7D20-8F78-1158A2371678",
    ])
    func anIDIsNeverReadAsHisBody(_ id: String) {
        for weight in [nil, 78.0] {
            #expect(!ObjectPrivacy.isPrivateText(id, lastWeightKg: weight))
            #expect(!ObjectPrivacy.isPrivateText(#"[{"amount":2,"recipe":"\#(id)"}]"#, lastWeightKg: weight))
            // His own words beside one are judged as before.
            #expect(ObjectPrivacy.isPrivateText("weighed 78 kg \(id)", lastWeightKg: weight))
            #expect(ObjectPrivacy.isPrivateText("\(id) bf 14", lastWeightKg: weight))
            #expect(ObjectPrivacy.isPrivateText("paid 40 for gas \(id)", lastWeightKg: weight))
        }
    }
}
