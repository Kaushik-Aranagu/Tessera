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

    @Test func aLiftOnTheBoardIsALiftAndOpensByItsTargetID() {
        let id = UUID()
        let board = TrainingBoard(headline: "Push today", detail: "", week: [],
                                  bests: [BoardBest(id: id, lift: "Bench", number: "80 kg")])
        let hook = DeckTess.hook(model: model(), board: board)
        #expect(hook.keystone == [TessShown(id: "x:\(id.uuidString)", name: "Bench", kind: "lift")])
        #expect(hook.shown("x:\(id.uuidString)#t0", .page)?.kind == "lift")
        #expect(hook.shown("best:\(id.uuidString)", .page)?.kind == "lift")
        #expect(hook.shown("week#0", .page) == nil && hook.shown("week#99", .page) == nil)
    }
}
