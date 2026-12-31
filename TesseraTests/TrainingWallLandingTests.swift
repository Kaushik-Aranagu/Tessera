import Foundation
@testable import Tessera
import TesseraCore
import Testing
import UIKit

/// The Training landing on the shared kit (landing contract §12): the state line forms and their fit, the foot's
/// word, split colours, wall words and doors from the seeded data, and private routines kept off the wall.
@MainActor
struct TrainingWallLandingTests {
    let container = TesseraSchema.makeContainer(inMemory: true)

    private static let days: [TrainingDay] = [
        .ready(name: "Push A", minutes: 45, lifts: 4),
        .running(name: "Pull B", liftsDone: 2),
        .done(name: "Legs A", next: "Push B"),
        .rest(next: "Pull B", nextDay: Date(timeIntervalSince1970: 1_761_350_400)),
        .rest(next: nil, nextDay: nil),
        .nothing,
    ]

    // MARK: Words and fit

    @Test func stateFormsRunLongestFirstWithNoCounters() {
        for day in Self.days {
            let forms = TrainingWallFacts.stateForms(day)
            #expect(!forms.isEmpty)
            #expect(forms == forms.sorted { $0.count > $1.count }, "\(forms)")
            #expect(forms.allSatisfy { !$0.contains(" of ") && !$0.contains("...") && !$0.contains("…") })
            #expect(forms.allSatisfy { $0.first?.isUppercase == true })
        }
    }

    @Test func restDayNamesTheNextDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        calendar.locale = Locale(identifier: "en_US")
        let saturday = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 31, hour: 9)))
        let forms = TrainingWallFacts.stateForms(.rest(next: "Pull B", nextDay: saturday), calendar: calendar)
        #expect(forms.first == "Rest today. Next is Saturday", "\(forms)")
        #expect(forms.last == "Rest today")
    }

    @Test func longestFormsFitAtDefaultAndShortestAtAX5() throws {
        let width: CGFloat = 354
        for day in Self.days {
            let forms = TrainingWallFacts.stateForms(day)
            for (size, form) in try [(CGFloat(16), #require(forms.first)), (CGFloat(16 * 3.1), #require(forms.last))] {
                let font = UIFont(name: "Figtree-Regular", size: size) ?? .systemFont(ofSize: size)
                let measured = (form as NSString).size(withAttributes: [.font: font]).width
                // FitLine lets the last form step down to 0.8x at the largest sizes.
                let limit = size > 16 ? width / 0.8 : width
                #expect(measured <= limit, "\(form) at \(size) pt is \(measured) pt")
            }
        }
    }

    @Test func footWordFollowsTheDay() {
        // Verb over object, never "Start Push A" in one word (283 v3); a start needs the hold.
        #expect(TrainingWallFacts.actionWord(.ready(name: "Push A", minutes: 45, lifts: 4))
            == TrainingFoot(verb: "Start", object: "Push A", hold: true))
        #expect(TrainingWallFacts.actionWord(.running(name: "Push A", liftsDone: 1))
            == TrainingFoot(verb: "Pick up", object: "Push A"))
        #expect(TrainingWallFacts.actionWord(.rest(next: "Pull B", nextDay: nil)) == TrainingFoot(
            verb: "Log",
            object: "A walk"
        ))
        #expect(TrainingWallFacts.actionWord(.done(name: "Push A", next: nil)) == nil)
        let hidden = TrainingDay.ready(name: ObjectPrivacy.routineLabel, minutes: 30, lifts: 3)
        #expect(TrainingWallFacts.actionWord(hidden)?.object == ObjectPrivacy.routineLabel)
        #expect(TrainingWallFacts.actionWord(hidden)?.verb.contains(" ") == false)
    }

    @Test func dustHandOverIsSeventyGrainsUnderFiveSeconds() {
        #expect(ChalkDustHandOver.grains == 70)
        #expect(ChalkDustHandOver.duration <= 5)
    }

    @Test func splitsTakeTheirColorsByName() {
        #expect(TrainingSplit(name: "Push A") == .push)
        #expect(TrainingSplit(name: "Pull B") == .pull)
        #expect(TrainingSplit(name: "Legs A") == .legs)
        #expect(TrainingSplit(name: "Full body") == nil)
    }

    @Test func wallTargetsRoundTrip() {
        let id = UUID()
        #expect(TrainingWallTarget(id: TrainingWallTarget.exercise(id).id) == .exercise(id))
        #expect(TrainingWallTarget(id: TrainingWallTarget.routine(id).id) == .routine(id))
        #expect(TrainingWallTarget(id: "nonsense") == nil)
    }

    @Test func recentAndBestWeighMost() {
        #expect(TrainingWallFacts.weight(daysSince: 0, bestIsNewest: true) == 1)
        #expect(TrainingWallFacts.weight(daysSince: 1, bestIsNewest: false)
            > TrainingWallFacts.weight(daysSince: 30, bestIsNewest: false))
        #expect(TrainingWallFacts.weight(daysSince: 90, bestIsNewest: false) == 0)
        #expect(TrainingWallFacts.short("Incline Dumbbell Bench Press").count <= 14)
    }

    // MARK: Facts from data

    @Test func seededDataGivesSixDoorsAndAWall() {
        let model = AppModel(context: container.mainContext, launchDefaults: .testSuite())
        DemoData.prepare(model)
        let facts = TrainingWallFacts.load(model)
        // Board r66's five doors, with Muscles after This week; each has a label over its summary.
        #expect(facts.doors.map(\.name) == ["Today", "This week", "Muscles", "Library", "Bests", "Plan"])
        #expect(facts.doors.allSatisfy { $0.label != nil })
        #expect(!facts.words.isEmpty)
        #expect(facts.doors.allSatisfy { $0.lines.count <= 3 })
        #expect(facts.doors.flatMap(\.lines).allSatisfy { !$0.contains(" of ") })
    }

    @Test func privateRoutinesNeverReachTheWall() throws {
        let model = AppModel(context: container.mainContext, launchDefaults: .testSuite())
        DemoData.prepare(model)
        let plan = try #require(model.plan)
        let routine = try #require(model.store.linkedObjects("routines", of: plan).first)
        _ = try model.engine.perform(RenameObject(object: routine.id, title: SecretWords.title), by: .user)
        model.touch()
        let facts = TrainingWallFacts.load(model)
        #expect(!facts.words.contains { $0.id == TrainingWallTarget.routine(routine.id).id })
        #expect(!facts.words.contains { $0.text == ObjectPrivacy.routineLabel })
        let doorWords = facts.doors.flatMap { $0.lines + [$0.label ?? ""] }
        #expect(!doorWords.contains { $0.contains(SecretWords.title) })
    }

    // MARK: Deck (blackboard and scaffold)

    @Test func boardLinesCutOnWholeWords() {
        #expect(TrainingBoard.fitted("Push A today", limit: 18) == "Push A today")
        let cut = TrainingBoard.fitted("Bench Press opens at 80 kg tonight after work", limit: 20)
        #expect(cut.count <= 20)
        #expect(!cut.contains("...") && !cut.contains("…"))
        #expect("Bench Press opens at 80 kg tonight after work".hasPrefix(cut))
    }

    @Test func needsTakeAWholeShortForm() {
        let forms = ["Rest today. Next is Saturday", "Rest today"]
        #expect(TrainingDeckFacts.pick(forms) == "Rest today")
        #expect(TrainingDeckFacts.pick(["Push A today", "Push A"]) == "Push A today")
        #expect(TrainingDeckFacts.pick(["", "Week done"]) == "Week done")
    }

    @Test func weekWordsNeverCount() {
        #expect(TrainingDeckFacts.backLine(LookBack(workouts: 11, sets: 142, more: 2))
            == "Two more than the four before")
        #expect(TrainingDeckFacts.backLine(LookBack(workouts: 9, sets: 120, more: nil)) == "120 sets in all")
        #expect(TrainingDeckFacts.leftWords(done: 2, perWeek: 4) == "2 to go")
        #expect(TrainingDeckFacts.leftWords(done: 4, perWeek: 4) == "Week done")
        #expect(TrainingDeckFacts.leftWords(done: 0, perWeek: 0) == "No plan days")
    }

    @Test func seededDataFillsTheBoardMastheadAndWidget() {
        let model = AppModel(context: container.mainContext, launchDefaults: .testSuite())
        DemoData.prepare(model)
        let wall = TrainingWallFacts.load(model)
        let deck = TrainingDeckFacts.load(model, wall: wall)
        #expect(deck.board.week.count == 7)
        #expect(deck.board.week.filter(\.isToday).count <= 1)
        #expect(deck.board.bests.count <= 3)
        #expect(deck.board.headline.count <= 18)
        #expect(deck.needs.count == TrainingDeckFacts.across.count)
        #expect(deck.needs.allSatisfy { $0.count == 2 })
        #expect(!deck.widget.isEmpty && deck.widget.count <= 2)
        #expect(!deck.widget.contains { $0.id == "today" })
        #expect(deck.widget.allSatisfy { !$0.strikeable })
        // Every Big line wears a colour: Deck blue, or its split's colour (241); never plain ink or rust.
        #expect(deck.widget.allSatisfy { $0.bigColor != nil })
        // Four lines and a picture, as on his phone: a smaller line and the Deck's own letters on every item.
        #expect(deck.widget.allSatisfy { !$0.middle.isEmpty && !$0.small.isEmpty && $0.face == .deck })
        let shown = deck.needs.flatMap(\.self) + deck.widget.flatMap { [$0.big, $0.middle, $0.small] }
            + [deck.board.headline, deck.board.detail]
        #expect(shown.allSatisfy { !$0.contains(" of ") && !$0.contains("...") && !$0.contains("…") }, "\(shown)")
    }

    @Test func aLongLiftHasAShorterTrueName() {
        func short(_ name: String, _ aliases: String) -> String? {
            TrainingDeckFacts.shortName(name, aliases: aliases)
        }
        #expect(short("Close-Grip Bench Press", "CGBP, Close-Grip Bench") == "Close-Grip Bench")
        #expect(short("Dumbbell Lateral Raise", "Side Raise, DB Lateral") == "Side Raise")
        #expect(short("Romanian Deadlift", "RDL, BB RDL") == nil, "it fits as it is")
        #expect(short("Machine Shoulder Press", "Seated Shoulder Press Machine") == nil, "a longer name is no help")
        let hidden = TrainingDeckFacts.shortName("Dumbbell Lateral Raise", aliases: "Side Raise") { _ in true }
        #expect(hidden == nil)
    }

    @Test func theGoingUpLineSaysTheBestSet() {
        #expect(TrainingDeckFacts.bestLine(weight: 82.5, reps: 8) == "\(Format.mass(82.5)) for 8")
        #expect(TrainingDeckFacts.bestLine(weight: 0, reps: 12) == "12 reps")
        #expect(TrainingDeckFacts.bestLine(weight: 0, reps: 1) == "1 rep")
    }

    @Test func privateRoutinesStayOffTheBoardAndSwitcher() throws {
        let model = AppModel(context: container.mainContext, launchDefaults: .testSuite())
        DemoData.prepare(model)
        let plan = try #require(model.plan)
        for routine in model.store.linkedObjects("routines", of: plan) {
            _ = try model.engine.perform(RenameObject(object: routine.id, title: SecretWords.title), by: .user)
        }
        model.touch()
        let deck = TrainingDeckFacts.load(model, wall: TrainingWallFacts.load(model))
        let shown = deck.routineWords + deck.needs.flatMap(\.self) + [deck.board.headline, deck.board.detail]
            + deck.widget.map(\.big)
        #expect(!shown.contains { $0.contains(SecretWords.title) }, "\(shown)")
    }
}
