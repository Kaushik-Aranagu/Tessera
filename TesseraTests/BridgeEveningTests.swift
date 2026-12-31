import Foundation
@testable import Tessera
import TesseraCore
import Testing

/// Sheet 407: the evening in the Bridge's mosaic. The hours, the lit windows, the finger, and every face still there.
@MainActor
struct BridgeEveningTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    static func at(_ hour: Int, _ minute: Int = 0, day: Int = 29) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    /// Training at 6:30, a cook at 7:45, a stretch at 9 and a walk at 7 the next morning.
    static func facts(_ now: Date = at(17, 10), night: LookoutNight? = nil) -> EveningFacts {
        EveningFacts(now: now, sunrise: at(7, 24), sunset: at(17), things: [
            ("training", at(18, 30)), ("task-cook", at(19, 45)), ("routine", at(21)), ("task-walk", at(7, day: 30)),
        ], night: night, calendar: calendar)
    }

    private func evening() -> BridgeEvening {
        let evening = BridgeEvening()
        evening.show(Self.facts())
        return evening
    }

    /// Runs its clock until it is still.
    private func rest(_ evening: BridgeEvening, from start: TimeInterval = 100) {
        var time = start
        repeat {
            evening.step(to: time, calm: false)
            time += 1.0 / 60
        } while evening.isMoving && time < start + 20
    }

    /// Waits for something that happens a moment later, however busy the other tests keep the main thread.
    private func until(_ done: () -> Bool) async throws {
        for _ in 0 ..< 400 where !done() {
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    // MARK: Facts

    @Test func theHoursRunFromNowToTheNextMorning() {
        let facts = Self.facts()
        #expect(facts.hours.first == Self.at(17, 10) && facts.hours[1] == Self.at(18))
        #expect(facts.hours.last == Self.at(9, day: 30))
        #expect(facts.nearest(to: facts.offset(4)) == 4)
        let noon = Self.facts(Self.at(12))
        #expect(noon.hours[1] == Self.at(13) && noon.span == 18)
    }

    @Test func withoutAForecastTheEveningKeepsItsHoursAndWindows() {
        let now = Self.at(17, 10)
        let empty = Self.facts(night: LookoutNight(
            .empty(.forecast, now: now, fahrenheit: true),
            calendar: Self.calendar
        ))
        let plain = Self.facts()
        #expect(empty.hours == plain.hours && empty.things == plain.things && empty.ahead(at: 0) == plain.ahead(at: 0))
        #expect(stride(from: 0, through: empty.span, by: 0.5).allSatisfy { empty.rain(at: $0) == 0 })
    }

    @Test func aWindowGoesDarkWhenItsThingStarts() {
        let facts = Self.facts()
        func lit(_ hour: Int, _ minute: Int = 0) -> Int {
            facts.ahead(at: facts.offset(of: Self.at(hour, minute)))
        }
        #expect(facts.ahead(at: 0) == 3, "tomorrow's walk is not tonight's")
        #expect(lit(18, 40) == 2 && lit(20) == 1 && lit(21) == 1 && lit(22) == 0)
    }

    @Test func theCaptionNamesTheHourAndWhatIsAhead() {
        let facts = Self.facts()
        func said(_ date: Date) -> String {
            facts.caption(facts.hours.firstIndex(of: date) ?? 0)
        }
        #expect(facts.caption(0) == "Now, three things still ahead")
        #expect(said(Self.at(19)) == "7 pm, two things still ahead")
        #expect(said(Self.at(21)) == "9 pm, one thing still ahead")
        #expect(said(Self.at(22)) == "10 pm, nothing left tonight")
        #expect(said(Self.at(0, day: 30)) == "Midnight, nothing left tonight")
        #expect(said(Self.at(6, day: 30)) == "Tomorrow, 6 am, one thing ahead")
        #expect(said(Self.at(8, day: 30)) == "Tomorrow, 8 am, nothing timed yet")
        #expect(facts.hint == "Drag across for the rest of the evening")
        #expect(Self.facts(Self.at(9)).hint == "Drag across for the rest of the day")
        let early = Self.facts(Self.at(1, 30))
        #expect(early.hint == "Drag across for the rest of the night")
        #expect(early.caption(1) == "2 am, nothing left tonight")
    }

    @Test func theThingBelowIsTheHoursOwn() {
        let facts = Self.facts()
        func thing(_ hour: Int, _ minute: Int = 0, day: Int = 29) -> String? {
            facts.thing(at: facts.offset(of: Self.at(hour, minute, day: day)))
        }
        #expect(thing(18) == "training" && thing(18, 45) == "task-cook", "the line above no longer counts training")
        #expect(thing(19) == "task-cook" && thing(21) == "routine")
        #expect(thing(23) == "task-walk" && thing(9, day: 30) == nil)
    }

    @Test func afterTheLastThingTheHourIsFree() {
        let facts = EveningFacts(now: Self.at(18, 10), sunrise: Self.at(7, 24), sunset: Self.at(17),
                                 things: [("read", Self.at(21, 10))], calendar: Self.calendar)
        for index in facts.hours.indices {
            let offset = facts.offset(index)
            #expect((facts.thing(at: offset) == nil) == facts.caption(index).contains("nothing"), "the two agree")
            #expect((facts.free(at: offset) == nil) == (facts.thing(at: offset) != nil))
        }
        let late = facts.free(at: facts.offset(of: Self.at(2, day: 30)))
        #expect(late == EveningFacts.Free(part: "Tonight", day: "today", last: Self.at(21, 10)))
        #expect(facts.free(at: facts.offset(of: Self.at(8, day: 30)))?.part == "Tomorrow")
        #expect(late.map { HomeThing($0) }?.taskID == nil, "a hold has nothing to finish")
    }

    // MARK: Finger

    @Test func aFingerMovesTheHourAndItComesBackToNow() async throws {
        let evening = evening()
        #expect(evening.line == "Drag across for the rest of the evening" && evening.thing == nil)
        #expect(evening.takes(20) && !evening.takes(-20), "to the left from now are the other faces")
        evening.pull(100)
        #expect(abs(evening.hour.target - 4.2) < 0.001)
        #expect(evening.line == "9 pm, one thing still ahead" && evening.thing == "routine")
        #expect(evening.cue.count == 1)
        rest(evening)
        evening.release()
        #expect(evening.isPulling(), "the lift is not a tap")
        #expect(
            try abs(evening.hour.target - #require(evening.facts?.offset(4))) < 0.001,
            "it rests on the hour it names"
        )
        #expect(evening.takes(-20), "and can be pulled back from there")
        try await until { !evening.isAway }
        #expect(!evening.isAway && evening.index == 0 && evening.hour.target == 0)
        rest(evening)
        #expect(evening.hour.value == 0 && !evening.isMoving, "at rest it costs no more than the mosaic did")
    }

    private func stack() -> MosaicFaceModel {
        let model = MosaicFaceModel()
        model.update(MosaicFaceInputs(evening: Self.facts(), scenery: .beach,
                                      weather: MosaicWeatherReading(temperature: 75, fahrenheit: true,
                                                                    condition: .clear, week: [], isSample: true)),
                     sequence: [.beach], on: { $0 != .workout })
        return model
    }

    /// A finger's drag as the page tells it: through the tracker, whose first word is always 0.
    private func drag(_ model: MosaicFaceModel, by travel: Double, velocity: CGFloat = 0) {
        var tracker = SwipeTracker()
        for step in 1 ... 20 {
            let moved = travel * Double(step) / 20
            if let pull = tracker.update(startX: 200, dx: moved, dy: 0, sides: .both, limit: 600) {
                model.dragged(travel: CGFloat(pull))
            }
        }
        model.released(travel: CGFloat(tracker.pull), velocity: velocity)
    }

    @Test func aRealDragToTheRightMovesTheHoursAndNotThePictures() {
        let model = stack()
        #expect(model.current?.kind == .evening)
        model.dragged(travel: 0)
        #expect(!model.evening.isAway && !model.drag.isActive, "nothing is known before it moves")
        model.dragged(travel: 20)
        model.dragged(travel: 100)
        #expect(model.evening.isAway && model.evening.index == 4 && !model.drag.isActive)
        model.released(travel: 100, velocity: 0)
        #expect(model.evening.pulls == 1)
        model.evening.goBack()
        drag(model, by: 200)
        #expect(model.evening.pulls == 2 && model.evening.index > 0)
        #expect(!model.drag.isActive && model.impacts == 0 && model.current?.kind == .evening)
        drag(model, by: -120)
        #expect(!model.drag.isActive && model.impacts == 0, "from another hour the way back is the hours' too")
    }

    @Test func aRealDragToTheLeftFromNowBringsTheNextPicture() async throws {
        let model = stack()
        drag(model, by: -220)
        #expect(!model.evening.isAway && model.evening.pulls == 0 && model.impacts == 1)
        try await until { model.current?.kind != .evening }
        #expect(model.current?.kind == .gallery)
        drag(model, by: 220)
        try await until { model.current?.kind == .evening }
        #expect(model.current?.kind == .evening && !model.evening.isAway, "and to the right it comes back")
    }

    @Test func aTouchThatNeverMovedTurnsNothing() {
        let model = stack()
        model.dragged(travel: 0)
        model.released(travel: 0, velocity: 900)
        #expect(!model.evening.isAway && !model.drag.isActive && model.impacts == 0)
    }

    @Test func itNeverGoesBeforeNowOrPastTheMorning() {
        let evening = evening()
        evening.pull(2000)
        #expect(evening.hour.target == evening.facts?.span)
        evening.pull(-500)
        #expect(evening.hour.target == 0 && evening.index == 0)
    }

    @Test func aNewMinuteKeepsTheHourHeIsLookingAt() {
        let evening = evening()
        evening.turn(by: 1)
        evening.turn(by: 1)
        #expect(evening.line == "7 pm, two things still ahead")
        evening.show(Self.facts(Self.at(17, 11)))
        #expect(evening.line == "7 pm, two things still ahead")
        evening.show(Self.facts(Self.at(18, 0)))
        #expect(evening.index == 1 && evening.line == "7 pm, two things still ahead")
        evening.turn(by: -1)
        #expect(!evening.isAway)
    }

    @Test func calmGoesStraightThere() {
        let evening = evening()
        evening.pull(100)
        evening.step(to: 1, calm: true)
        #expect(abs(evening.hour.value - 4.2) < 0.001)
    }

    @Test func sunsetIsShownOnlyWhileItIsAhead() {
        let evening = BridgeEvening()
        evening.show(Self.facts(Self.at(15)))
        #expect(evening.look(at: Self.at(17), for: 5) && abs(evening.hour.target - 2) < 0.001)
        #expect(!self.evening().look(at: Self.at(17), for: 5))
    }

    // MARK: The faces

    private func faces() -> MosaicFaceModel {
        let model = MosaicFaceModel()
        model.update(MosaicFaceInputs(evening: Self.facts(), scenery: .beach), sequence: [.beach], on: { _ in true })
        return model
    }

    @Test func theEveningLeadsAndEveryOtherFaceIsStillThere() {
        let model = faces()
        #expect(model.faces.map(\.kind) == [.evening, .gallery] && model.current?.kind == .evening)
        // The board's news joins the stack without pushing the evening aside; a workout takes the front.
        var inputs = MosaicFaceInputs(evening: Self.facts(), scenery: .beach,
                                      announcement: .init(kind: .rain, opens: .today))
        model.update(inputs, sequence: [.beach], on: { _ in true })
        #expect(model.faces.map(\.kind) == [.evening, .now, .gallery] && model.current?.kind == .evening)
        inputs.workout = MosaicWorkoutReading(startedAt: Self.at(17), restEndsAt: nil, restTotal: 90)
        model.update(inputs, sequence: [.beach], on: { _ in true })
        #expect(model.current?.kind == .workout)
        model.goHome()
        #expect(model.current?.kind == .workout, "coming back never hides a workout")
        model.update(inputs, sequence: [.beach], on: { $0 != .evening })
        #expect(!model.faces.contains { $0.kind == .evening }, "his switch takes it out")
    }

    @Test func toTheRightAreTheHoursAndToTheLeftTheFaces() async throws {
        let model = faces()
        model.dragged(travel: 60)
        model.dragged(travel: -30)
        #expect(model.evening.isAway && !model.drag.isActive, "one drag is one or the other")
        model.released(travel: -30, velocity: -900)
        #expect(model.impacts == 0 && model.current?.kind == .evening)
        model.evening.goBack()
        model.dragged(travel: -200)
        #expect(!model.evening.isAway && model.drag.isSliding)
        model.released(travel: -200, velocity: -300)
        try await until { model.current?.kind == .gallery }
        #expect(model.current?.kind == .gallery)
        // From another face both ways are still faces.
        model.dragged(travel: 200)
        model.released(travel: 200, velocity: 300)
        try await until { model.current?.kind == .evening }
        #expect(model.current?.kind == .evening)
    }

    @Test func aloneInTheStackItStillPulls() {
        let model = MosaicFaceModel()
        model.update(MosaicFaceInputs(evening: Self.facts()), sequence: [], on: { _ in true })
        model.dragged(travel: 80)
        #expect(model.evening.index > 0)
    }

    // MARK: Picture

    @Test func eachThingAheadLightsOneWindow() {
        let art = EveningArt(facts: Self.facts())
        func lit() -> [Bool] {
            EveningArt.houses.indices.map { house in
                let window = EveningArt.window(house)
                let tile = art.colour(column: window.column, row: window.row, time: 0)
                return tile.red > 0.95 && tile.green > 0.8 && tile.blue > 0.5
            }
        }
        #expect(lit() == [true, true, true, false])
        art.offset = art.facts.offset(of: Self.at(20))
        #expect(lit() == [true, false, false, false])
        art.offset = art.facts.offset(of: Self.at(23))
        #expect(lit() == [false, false, false, false])
    }

    @Test func theSkyFollowsTheSunAndStaysClearOfEmber() {
        for facts in [Self.facts(), Self.facts(Self.at(6)), Self.facts(Self.at(11))] {
            let art = EveningArt(facts: facts)
            for step in 0 ... 36 {
                art.offset = facts.span * Double(step) / 36
                for row in stride(from: -16, to: 44, by: 2) {
                    let tile = art.colour(column: -10, row: row, time: 0)
                    #expect(MosaicSceneArt.nearEmber(tile) >= 9.5, "\(art.offset) \(row) \(tile)")
                    #expect((0 ... 1).contains(tile.red) && (0 ... 1).contains(tile.green)
                        && (0 ... 1).contains(tile.blue))
                }
            }
        }
        let art = EveningArt(facts: Self.facts())
        #expect(art.light(at: 0).night == 0 && art.light(at: 6).night == 1)
        #expect(art.light(at: 6).moon != nil && art.light(at: 6).sun == nil)
        #expect(art.light(at: art.facts.offset(of: Self.at(9, day: 30))).sun != nil, "the sun is up tomorrow")
    }

    @Test func theBakeIsNowHoldingStillWhereverHeIsLooking() {
        let art = EveningArt(facts: Self.facts())
        let now = art.colour(column: 40, row: 2, time: 0)
        art.offset = 6
        _ = art.colour(column: 40, row: 2, time: 3)
        #expect(art.bake(column: 40, row: 2) == now)
        #expect(art.colour(column: 40, row: 2, time: 3) != now)
    }

    @Test func onALightPageTheEveningKeepsItsOwnColors() {
        for colour: MosaicTriple in [(0.2, 0.2, 0.5), (1, 0.68, 0.47), (0.98, 0.97, 0.95), (0.35, 0.56, 0.79)] {
            let back = MosaicColour.graded(MosaicColour.ungraded(colour))
            #expect(abs(back.red - colour.red) + abs(back.green - colour.green) + abs(back.blue - colour.blue) < 0.001)
        }
    }

    @Test func pastTheWindowThePictureRunsOnAndWarms() {
        let engine = MosaicScreenEngine(size: CGSize(width: 402, height: 874), coreTop: 208)
        let ground: MosaicTriple = (1, 1, 1)
        engine.configure(size: CGSize(width: 402, height: 874), coreTop: 208, dark: false, ground: ground)
        engine.setWindow(columns: 88, rows: 28)
        engine.snapWindow()
        engine.reduceMotion = true
        let core = engine.targetCore
        // A picture of its own on each side of the window's top edge.
        engine.settle { _, row in row < core.top ? (0, 0, 1) : (0, 1, 0) }
        engine.step(to: 1)
        func above() -> MosaicTriple? {
            engine.tile(column: core.left + 40, row: core.top - 3, nowColumn: nil)?.colour
        }
        let mirrored = above(), blue = { (tile: MosaicTriple?) in (tile?.blue ?? 0) > (tile?.green ?? 1) }
        #expect(!blue(mirrored))
        engine.continues = true
        #expect(blue(above()))
        engine.rimWarmth = (1, 0, 0)
        #expect((above()?.green ?? 1) < 0.9, "it warms before it becomes the page")
    }
}
