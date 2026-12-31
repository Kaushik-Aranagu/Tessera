import SwiftUI
@testable import Tessera
import TesseraCore
import TesseraTess
import Testing

/// The shell's half of Tess's screen awareness: her steps play on the navigator, a tap knows its place, and the
/// Lookout's hook names what its rows are (docs/ai/harness/tess-screen.md).
@MainActor
struct ShellTessTests {
    private let container = TesseraSchema.makeContainer(inMemory: true)
    private let facts = LookoutRoomContent.Facts(snapshot: WeatherSample.make(now: Date(), fahrenheit: true))

    private func model() -> AppModel {
        AppModel(context: container.mainContext, launchDefaults: .testSuite())
    }

    private func lookoutMap(_ model: AppModel, _ navigator: ShellNavigator, touch: TessScreenTouch? = nil)
        -> TessScreenMap
    {
        TessScreenMap(screen: LookoutRoomContent(facts: facts).screen(for: navigator.route, state: navigator.state),
                      route: navigator.route, state: navigator.state, store: model.store, classes: model.classes,
                      hook: LookoutTess.hook(facts), touch: touch)
    }

    @Test func aWindowTurnsOnlyTheAxisItNames() {
        let navigator = ShellNavigator(root: .landing("deck"))
        navigator.state.switcherIndex = 2
        ShellTess.play(.window(across: nil, vertical: 1), navigator: navigator) { _ in Issue.record("no intent") }
        #expect(navigator.state.switcherIndex == 2 && navigator.state.switcherVerticalIndex == 1)
        ShellTess.play(.window(across: 0, vertical: nil), navigator: navigator) { _ in }
        #expect(navigator.state.switcherIndex == 0 && navigator.state.switcherVerticalIndex == 1)
    }

    @Test func anIntentGoesToTheRoomsOwnHandling() {
        var heard: [Tessera.ShellIntent] = []
        ShellTess
            .play(.intent(.openDoor("bests")), navigator: ShellNavigator(root: .landing("deck"))) { heard.append($0) }
        #expect(heard == [.openDoor("bests")])
    }

    @Test func aTapOnAnHourIsWhatThisMeans() throws {
        let model = model()
        let navigator = ShellNavigator(root: .landing("lookout"))
        navigator.push(.door("lookout", "hours"))
        let screen = LookoutRoomContent(facts: facts).screen(for: navigator.route, state: navigator.state)
        let touch = try #require(ShellTess.touched(.openItem("hours.2"), on: screen))
        #expect(touch.place == .page && touch.id == "hours.2")
        LookoutRouting.open(touch.id, navigator: navigator, facts: facts)
        let map = lookoutMap(model, navigator, touch: TessScreenTouch(place: touch.place, id: touch.id, at: Date()))
        #expect(map.frame.touch?.item.name == facts.rows(.hours)[2].title, "still the hour once its page is open")
        #expect(ShellTess.touched(.back, on: screen) == nil && ShellTess.touched(.openDoor("air"), on: screen) == nil)
        #expect(ShellTess.touched(.openItem("nope"), on: screen) == nil)
    }

    @Test func theLookoutsRowsSayWhatTheyAreAndTheSkyOpensTheHours() throws {
        let model = model()
        let navigator = ShellNavigator(root: .landing("lookout"))
        let landing = lookoutMap(model, navigator)
        let sky = try #require(landing.frame.element(.keystone)?.items.first)
        #expect(sky.kind == "weather" && sky.name.hasPrefix(WeatherWords.degrees(facts.snapshot.temperature)))
        #expect(landing.play(.init(call: "openItem", arguments: ["item": sky.name])) == .intent(.openItem("sky")))
        LookoutRouting.open("sky", navigator: navigator, facts: facts)
        #expect(navigator.route == .door("lookout", "hours"))
        #expect(lookoutMap(model, navigator).frame.element(.page)?.items.first?.kind == "hour")
        LookoutRouting.open("hours.1", navigator: navigator, facts: facts)
        LookoutRouting.open("sky", navigator: navigator, facts: facts)
        #expect(navigator.route == .door("lookout", "hours") && navigator.stack.count == 2)
    }

    @Test func aPushedPageOrTheWorkoutHidesTheShell() {
        let model = model()
        #expect(!ShellTess.isCovered(model, presenting: false))
        #expect(ShellTess.isCovered(model, presenting: true))
        model.isWorkoutPresented = true
        #expect(ShellTess.isCovered(model, presenting: false))
        model.isWorkoutPresented = false
    }

    @Test func aLiftOnTheBarIsALiftAndOpensByItsTargetID() {
        let id = UUID()
        let bar = DeckBarFacts(lifts: [DeckBarLift(id: UUID(), exercise: id, name: "Bench", kind: .bar, planned: 80,
                                                   sets: 3, reps: 5, unit: .kilograms)])
        let model = model()
        // Wednesday, Dec 30, 2026, at noon: Monday is past and nothing was done on it, so its row names nothing.
        let calendar = Calendar.current
        let wednesday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 12)) ?? .now
        let hook = DeckTess.hook(model: model, bar: bar, now: wednesday)
        #expect(hook.keystone == [TessShown(id: "x:\(id.uuidString)", name: "Bench", kind: "lift")])
        #expect(hook.shown("x:\(id.uuidString)#t0", .page)?.kind == "lift")
        #expect(hook.shown("best:\(id.uuidString)", .page)?.kind == "lift")
        #expect(hook.shown("week#0", .page) == nil && hook.shown("week#99", .page) == nil)
        // On the Monday itself the same row is today's planned workout.
        let monday = calendar.date(byAdding: .day, value: -2, to: wednesday) ?? .now
        let planned = DeckPages.weekDays(model: model, now: monday, calendar: calendar).first?.planned
        #expect(DeckTess.hook(model: model, bar: bar, now: monday).shown("week#0", .page)
            == planned.map { TessShown(id: "week#0", object: $0.id) })
    }

    /// The room in front is made ready under the glance the wheel sets off, and never while the wheel still turns: a
    /// quick tap between two ticks starts the count again by itself.
    @Test func homeRestsUnderAGlanceAndEveryTouchStartsTheCountAgain() {
        let model = model()
        let stage = BridgeStage()
        stage.model = model
        stage.onScreen = true
        stage.scenePhase = .active
        var rested: [TimeInterval] = []
        stage.rests = { rested.append($0) }
        stage.tickRest(now: 100)
        stage.tickRest(now: 101)
        #expect(rested == [0, 1])
        // A tap that comes and goes between two ticks.
        stage.isTouched = true
        stage.isTouched = false
        stage.tickRest(now: 101.25)
        #expect(rested.last == 0)
        // The wheel brings another room to the front.
        stage.tickRest(now: 101.5)
        stage.front = .settings
        stage.tickRest(now: 101.75)
        #expect(rested.last == 0)
        stage.moment = MosaicMomentEvent(.glance(app: .notes))
        stage.tickRest(now: 102.75)
        #expect(rested.last == 1 && stage.stillSince == nil)
        // Any other moment still keeps Home busy.
        let count = rested.count
        stage.moment = MosaicMomentEvent(.tess)
        stage.tickRest(now: 103)
        #expect(rested.count == count && stage.restingSince == nil)
    }

    @Test func openingTheOneThingOrANoticeOnBridgeDoesWhatHisTapDoes() throws {
        let model = model()
        let now = Date()
        _ = try model.engine.perform(CreateTask(title: "Mail forms", startsAt: now.addingTimeInterval(60)), by: .user)
        model.touch()
        let stage = BridgeStage()
        stage.model = model
        var opened: [HomeLink] = []
        stage.openInShell = { link in
            opened.append(link)
            return true
        }
        let facts = MosaicFacts.make(engine: model.engine, now: now)
        stage.things = OneThings.ranked(engine: model.engine, facts: facts, plan: nil).map(HomeThing.init)
        stage.notices = HomeNotices.ranked(engine: model.engine, facts: facts, plan: nil)
        for thing in stage.things {
            let before = model.path.count + opened.count
            #expect(stage.openShown("thing:\(thing.id)"))
            #expect(model.path.count + opened.count == before + 1, "\(thing.id) opened one page")
        }
        for index in stage.notices.indices {
            #expect(stage.openShown("notice:\(index)"))
        }
        #expect(!stage.things.isEmpty)
        #expect(!stage.openShown("thing:gone") && !stage.openShown("notice:99") && !stage.openShown("dial"))
    }
}
