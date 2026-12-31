import Foundation
@testable import Tessera
import TesseraCore
import Testing

/// Sample data: example content on its own store, his own untouched.
@MainActor
struct SampleDataTests {
    @Test func theRowIsLiveOffByDefaultOnShown() throws {
        let row = try #require(ReviewChoices.all.first { $0.id == SampleData.choiceID })
        #expect(row.defaultValue == "Off" && row.readiness == .live && !row.needsClaude)
        let shown = try #require(ReviewChoices.facets.first { $0.word == "Shown" })
        #expect(shown.ids.contains(SampleData.choiceID))
    }

    @Test func theSampleFillsItsOwnStoreAndLeavesHisAlone() throws {
        let real = AppModel(context: TesseraSchema.makeContainer(inMemory: true).mainContext,
                            launchDefaults: .testSuite())
        let before = try real.store.objects(of: #require(real.classes[.task])).count
        let sample = AppModel(context: TesseraSchema.makeContainer(inMemory: true).mainContext,
                              launchDefaults: .testSuite())
        DemoData.prepareSample(sample)
        #expect(try real.store.objects(of: #require(real.classes[.task])).count == before)
        #expect(!sample.objects(of: .spend).isEmpty)
        #expect(sample.objects(of: .task).contains { $0.title == "Pay the utility bill" })
        #expect(!NoteList(store: sample.store, classes: sample.classes).recent().isEmpty)
        #expect(!RecipeBook(store: sample.store, classes: sample.classes).recipes().isEmpty)
    }

    /// The Deck's bar and the workout it opens never disagree: every sample lift, on each routine and on tonight's.
    @Test func theBarShowsWhatEachLiftOpensAt() throws {
        let sample = AppModel(context: TesseraSchema.makeContainer(inMemory: true).mainContext,
                              launchDefaults: .testSuite())
        DemoData.prepareSample(sample)
        func opens(_ workout: ObjectRecord) -> [Double?] {
            workout.orderedChildren.map { entry in
                guard let exercise = sample.store.linkedClass("exercise", of: entry) else { return nil }
                return sample.ledger.prefill(for: entry).weight.map(sample.store.weightDial(for: exercise).snap)
            }
        }
        let tonight = try #require(sample.tonightWorkout())
        let lifts = sample.ledger.tonightLifts(of: tonight, unit: .kilograms)
        #expect(lifts.count == tonight.orderedChildren.count && lifts.map(\.planned) == opens(tonight))
        // Overhead Press: 47.5 on the plan, 50 last time.
        #expect(lifts.first { $0.name == "Overhead Press" }?.planned == 50)
        let routines = sample.objects(of: .routine).filter { !$0.orderedChildren.isEmpty }
        #expect(!routines.isEmpty)
        for routine in routines {
            let onRoutine = sample.ledger.tonightLifts(of: routine, unit: .kilograms).map(\.planned)
            let started = try sample.engine.perform(StartRoutine(routine: routine.id), by: .user)
            #expect(onRoutine == opens(started.output), "\(routine.title)")
            sample.engine.undo(started.record)
        }
    }

    @Test func theSampleHasTendedRoutinesAndAFullPurse() throws {
        let sample = AppModel(context: TesseraSchema.makeContainer(inMemory: true).mainContext,
                              launchDefaults: .testSuite())
        DemoData.prepareSample(sample)
        let now = AppClock.now
        let histories = RoutineHistories(store: sample.store, classes: sample.classes).all(now: now)
        for name in ["Journal", "Read", "Stretch", "Tidy"] {
            let routine = try #require(sample.objects(of: .routine).first { $0.title == name })
            let history = try #require(histories[routine.id])
            #expect(history.days.count >= 7 && history.runs.allSatisfy { $0.end <= now }, "\(name)")
        }
        let plan = MoneyPlan(store: sample.store, classes: sample.classes, now: now)
        #expect(plan.mainCurrency() == "USD")
        #expect(Set(plan.nextDrops().map(\.name)).isSuperset(of: ["Rent", "Phone"]))
        let japan = try #require(plan.savings().first)
        #expect(plan.savings().map(\.name) == ["Japan", "Rainy day"] && japan.isOnPlan == true)
        #expect(plan.debts().map(\.name) == ["Car loan", "India loan", "Card"])
        #expect(plan.indices().map(\.name) == ["India", "Badminton"])
        #expect(plan.indices().allSatisfy { ($0.usual ?? 0) > 0 })
        // Money in comes on the 1st, so from then on the month has a close, and it stays above zero.
        if let closing = plan.closing() {
            #expect(closing.closesAt > 0 && closing.forecast.last == closing.closesAt)
        }
    }

    @Test func eachWorkoutIsThereOnceAndMostWereDoneThisWeek() throws {
        let sample = AppModel(context: TesseraSchema.makeContainer(inMemory: true).mainContext,
                              launchDefaults: .testSuite())
        DemoData.prepareSample(sample)
        let now = AppClock.now
        let titles = sample.objects(of: .routine).map(\.title)
        #expect(Set(titles) == [
            "Chest and arms",
            "Back and biceps",
            "Heavy legs",
            "Press day",
            "Upper back",
            "Deadlifts and legs",
            "Journal",
            "Read",
            "Stretch",
            "Tidy",
        ] && titles.count == 10)
        #expect(sample.objects(of: .plan).count == 1)
        let histories = RoutineHistories(store: sample.store, classes: sample.classes).all(now: now)
        var waiting: [String] = []
        for routine in sample.objects(of: .routine) {
            let last = try #require(histories[routine.id]?.lastDone, "\(routine.title) has a last time")
            #expect(last <= now)
            if last < now.addingTimeInterval(-10 * 86400) {
                waiting.append(routine.title)
            }
        }
        #expect(waiting == ["Upper back"])
        #expect(sample.tonightWorkout(around: now)?.title == "Chest and arms")
        // Past workouts carry the same names, and nothing is left for Tess to rename once the screen is drawn.
        #expect(sample.objects(of: .workout).allSatisfy { SampleLife.dayNames.values.contains($0.title) })
        #expect(!sample.objects(of: .routine).contains { DayNames.needsName($0, store: sample.store) })
    }

    @Test func everySampleRecipeHasItsTime() {
        let sample = AppModel(context: TesseraSchema.makeContainer(inMemory: true).mainContext,
                              launchDefaults: .testSuite())
        DemoData.prepareSample(sample)
        let book = RecipeBook(store: sample.store, classes: sample.classes)
        #expect(book.recipes().allSatisfy { book.totalMinutes($0) != nil && !book.lines(of: $0).isEmpty })
        // The tacos say what they need, so their row is never blank.
        let board = RecipesRoomBoard(store: sample.store, classes: sample.classes, now: AppClock.now)
        let tacos = board.items.first { $0.name == "Black bean tacos" }
        #expect(tacos?.minutes == 20 && tacos?.shorts == ["avocado", "lime"])
    }

    @Test func theSampleHasShopsToBuyAgainFrom() {
        let sample = AppModel(context: TesseraSchema.makeContainer(inMemory: true).mainContext,
                              launchDefaults: .testSuite())
        DemoData.prepareSample(sample)
        let groceries = Groceries(store: sample.store, classes: sample.classes)
        func daysAgo(_ name: String) -> [Int] {
            groceries.shopClears().filter { $0.ingredient.title.lowercased() == name }
                .map { Int((AppClock.now.timeIntervalSince($0.at) / 86400).rounded()) }.sorted()
        }
        #expect(daysAgo("milk") == [4, 13, 22] && daysAgo("coffee beans") == [13, 22, 31])
        // Neither waits on the list, which would hide it from what to buy again.
        let waiting = groceries.aisles().flatMap(\.items).map { $0.text.lowercased() }
        #expect(!waiting.contains { $0.contains("milk") || $0.contains("coffee") })
    }

    @Test func backupsAndCopiesRefuseTheSample() async throws {
        let real = AppModel(context: TesseraSchema.makeContainer(inMemory: true).mainContext,
                            launchDefaults: .testSuite())
        let sample = SampleData.shared.model(over: real, on: true)
        defer { SampleData.shared.release() }
        #expect(SampleData.shared.holds(sample.context) && !SampleData.shared.holds(real.context))
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(throws: BackupKeeper.SampleRefused.self) {
            try BackupKeeper.pick(folder, context: sample.context, engine: sample.engine)
        }
        await #expect(throws: BackupKeeper.SampleRefused.self) {
            _ = try await BackupKeeper.savedCopy(sample.context)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
        // A sample "Forget" has no log file to reach, and the sample never counts as his settings.
        #expect(sample.isSample && sample.forgetLogURL == nil && !sample.settingsAreReal)
        #expect(!real.isSample)
    }

    @Test func spendsAreInDollars() {
        #expect(SampleText.notes.allSatisfy { !$0.contains("€") && !$0.contains("£") })
    }
}
