import CoreGraphics
import SwiftUI
@testable import Tessera
import TesseraCore
import Testing

/// Sheet 283 v5, the standing shell: the navigator keeps every route's state, the diff decides each place's move,
/// and the merge table turns the landing's places into the door's.
@MainActor
struct ShellNavigatorTests {
    private let landing = ShellRoute.landing("log")
    private let all = ShellRoute.door("log", "all")

    @Test func pushThenPopRestoresTheLandingStateExactly() {
        let navigator = ShellNavigator(root: landing)
        navigator.state.switcherIndex = 2
        navigator.state.switcherVerticalIndex = 1
        navigator.state.widgetIndex = 3
        navigator.state.dialFocus = 1
        navigator.state.keystonePage = 2
        navigator.state.scrollOffset = 40
        let before = navigator.state

        navigator.push(all)
        #expect(navigator.route == all)
        #expect(navigator.state == RoomState(), "a door starts with its own fresh state")
        navigator.state.scrollOffset = 300

        navigator.pop()
        #expect(navigator.route == landing)
        #expect(navigator.state == before, "back restores every field of the landing's state")
    }

    @Test func aDoorsOwnStateGoesWithItOnPop() {
        let navigator = ShellNavigator(root: landing)
        navigator.push(all)
        navigator.state.scrollOffset = 120
        navigator.pop()
        navigator.push(all)
        #expect(navigator.state.scrollOffset == 0)
    }

    @Test func popAtTheRootDoesNothing() {
        let navigator = ShellNavigator(root: landing)
        navigator.pop()
        #expect(navigator.stack == [landing])
        #expect(navigator.change == nil)
    }

    @Test func aChangeIsInFlightUntilTheShellFinishesIt() throws {
        let navigator = ShellNavigator(root: landing)
        navigator.push(all)
        let change = try #require(navigator.change)
        #expect(change.from == landing)
        #expect(change.to == all)
        #expect(!change.retargeted)
        navigator.finish(change.id)
        #expect(navigator.change == nil)
    }

    /// The word for back answers while a room or a door still opens, and not while a change already goes back.
    @Test func onlyAChangeThatGoesBackKeepsTheWordForBackWaiting() throws {
        let navigator = ShellNavigator(root: .landing(BridgeRoomContent.room))
        navigator.push(landing)
        #expect(try #require(navigator.change).isBack == false)
        navigator.push(all)
        #expect(try #require(navigator.change).isBack == false)
        navigator.pop()
        #expect(try #require(navigator.change).isBack)
        navigator.pop()
        #expect(try #require(navigator.change).isBack && navigator.route.room == BridgeRoomContent.room)
    }

    @Test func aNewRouteMidChangeRetargetsAndDoesNotQueue() throws {
        let navigator = ShellNavigator(root: landing)
        navigator.push(all)
        let first = try #require(navigator.change)
        // Back before the door has finished arriving.
        navigator.pop()
        let second = try #require(navigator.change)
        #expect(second.id != first.id)
        #expect(second.retargeted)
        #expect(second.from == all, "it starts from what the shell was heading to")
        #expect(second.to == landing)
        // The first change's end is stale and ignored; only one change is ever in flight.
        navigator.finish(first.id)
        #expect(navigator.change == second)
        navigator.finish(second.id)
        #expect(navigator.change == nil)
    }

    @Test func goingStraightToAnItemKeepsTheDoorBetweenAndPlaysOnce() throws {
        let item = ShellRoute.item("log", "all", "a")
        let navigator = ShellNavigator(root: landing)
        navigator.state.dialFocus = 2
        navigator.go([all, item])
        #expect(navigator.stack == [landing, all, item])
        let change = try #require(navigator.change)
        #expect(change.from == landing && change.to == item && !change.retargeted)
        // From inside the room the open pages give way, and the landing stays as he left it.
        navigator.go([.door("log", "new")])
        #expect(navigator.stack == [landing, .door("log", "new")])
        navigator.go([.door("log", "new")])
        #expect(navigator.stack.count == 2, "already there: nothing moves")
        navigator.go([.door("deck", "today")])
        #expect(navigator.route.room == "log", "never into a room that isn't open")
        navigator.pop()
        #expect(navigator.state.dialFocus == 2)
    }

    @Test func pushingTheCurrentRouteIsIgnored() {
        let navigator = ShellNavigator(root: landing)
        navigator.push(landing)
        #expect(navigator.stack.count == 1)
        #expect(navigator.change == nil)
    }
}

struct ShellDiffTests {
    private func slot(_ id: String, _ kind: SlotKind = .text) -> SlotContent {
        SlotContent(id: ContentID(id), kind: kind, payload: .lines([id]))
    }

    @Test func sameIDIsUntouched() {
        #expect(PlaceMove.diff(slot("log.wall", .wall), slot("log.wall", .wall)) == .untouched)
    }

    @Test func sameIDWithAFreshPayloadIsStillUntouched() {
        let old = SlotContent(id: "log.caption", kind: .text, payload: .lines(["One"]))
        let new = SlotContent(id: "log.caption", kind: .text, payload: .lines(["Two"]))
        #expect(PlaceMove.diff(old, new) == .untouched)
    }

    @Test func sameKindNewIDPlaysThePlacesMove() {
        #expect(PlaceMove.diff(slot("log.nav.bridge"), slot("log.nav.log")) == .move)
    }

    @Test func differentKindCollapsesAndForms() {
        #expect(PlaceMove.diff(slot("a", .wall), slot("b", .list)) == .collapseAndForm)
        #expect(PlaceMove.diff(slot("a", .wall), slot("a", .list)) == .untouched, "identity wins over kind")
    }

    @Test func nilPlaysOnlyOneHalf() {
        #expect(PlaceMove.diff(nil, slot("a")) == .enter)
        #expect(PlaceMove.diff(slot("a"), nil) == .leave)
        #expect(PlaceMove.diff(nil, nil) == .none)
    }

    @Test func theLogKeepsItsKeystoneTitleCaptionAndActionWhenADoorOpens() {
        let content = NotesRoomContent(facts: Self.facts)
        let landing = content.screen(for: .landing("log"), state: RoomState())
        let door = content.screen(for: .door("log", "all"), state: RoomState())
        let plan = PlaceMove.plan(from: landing, to: door)
        #expect(plan[.keystone] == .untouched)
        #expect(plan[.title] == .untouched)
        #expect(plan[.caption] == .move, "each door has its own hint")
        #expect(plan[.actionWord] == .move, "the foot turns to Add and Ask")
        #expect(plan[.navWord] == .move, "Bridge becomes Doors by the masthead flap")
        #expect(plan[.doorTitle] == .enter)
        #expect(plan[.page] == .enter)
        for place in [Place.switcher, .needs, .widget, .glyph, .dial, .doorSummary] {
            #expect(plan[place] == .leave, "\(place) leaves into the merge")
        }
        #expect(plan[.tess] == Optional(PlaceMove.none), "Tess stays an empty, kept place")
    }

    @Test func turningTheDialMovesOnlyTheSummary() {
        let content = NotesRoomContent(facts: Self.facts)
        let first = content.screen(for: .landing("log"), state: RoomState())
        var turned = RoomState()
        turned.dialFocus = 1
        let plan = PlaceMove.plan(from: first, to: content.screen(for: .landing("log"), state: turned))
        #expect(plan[.doorSummary] == .move)
        #expect(plan[.dial] == .untouched)
        #expect(plan[.keystone] == .untouched)
    }

    @Test func privateNotesNeverReachThePageAsWords() {
        let content = NotesRoomContent(facts: Self.facts)
        let door = content.screen(for: .door("log", "all"), state: RoomState())
        guard case let .ranked(page)? = door[.page]?.payload else {
            Issue.record("the All notes door has a page")
            return
        }
        #expect(!page.rows.contains { $0.isPrivate }, "private notes are only a count, on their own door")
        #expect(!page.rows.contains { $0.title.contains("Diary") })
    }

    static var facts: NotesRoomContent.Facts {
        var facts = NotesRoomContent.Facts()
        facts.words = [WallWord(id: "1", text: "Sleep", weight: 1), WallWord(id: "2", text: "Ideas", weight: 0.5)]
        facts.doors = [
            DialDoor(id: "all", name: "All notes", count: "2", color: .black, label: "Newest now", lines: ["Sleep"]),
            DialDoor(id: "loose", name: "Loose", color: .orange, label: "Not about a thing"),
        ]
        facts.sentence = "Your notes are on their own"
        facts.widget = [
            WidgetItem(id: "1", header: "Newest", big: "SLEEP"),
            WidgetItem(id: "2", header: "Newest", big: "IDEAS"),
        ]
        facts.pages.doors["all"] = .init(line: "1 note, newest first", rows: [
            LevelRow(id: "note:1", title: "Sleep", value: "9:12", sub: "A note"),
        ])
        return facts
    }
}

struct ShellMergeTests {
    @Test func theMergeTableIsTheSheets() {
        #expect(ShellLayout.merges[.doorTitle] == [.switcher, .needs])
        #expect(ShellLayout.merges[.page] == [.widget, .glyph, .dial, .doorSummary])
    }

    @Test func mergedRectsAreTheSheets() {
        #expect(ShellLayout.mergedFrame(.doorTitle) == CGRect(x: 24, y: 106, width: 354, height: 70))
        // Widget top 412 down through the breath at 760 (it ends at 776, where the foot starts).
        #expect(ShellLayout.mergedFrame(.page) == CGRect(x: 24, y: 412, width: 354, height: 364))
    }

    @Test func goingThroughADoorMergesAndBackSplits() {
        #expect(ShellLayout.travel(.switcher, from: .landing, to: .door) == .merge(into: .doorTitle))
        #expect(ShellLayout.travel(.needs, from: .landing, to: .door) == .merge(into: .doorTitle))
        for source in [Place.widget, .glyph, .dial, .doorSummary] {
            #expect(ShellLayout.travel(source, from: .landing, to: .door) == .merge(into: .page))
            #expect(ShellLayout.travel(source, from: .door, to: .landing) == .split(from: .page))
        }
        #expect(ShellLayout.travel(.page, from: .landing, to: .door) == .form)
        #expect(ShellLayout.travel(.doorTitle, from: .door, to: .landing) == .form)
    }

    @Test func placesInBothLayoutsGlide() {
        for place in [Place.title, .navWord, .keystone, .caption, .actionWord, .tess] {
            #expect(ShellLayout.travel(place, from: .landing, to: .door) == .glide)
        }
    }

    @Test func aMergedSourceWaitsInItsTargetsRectSoASplitSpreadsFromIt() {
        #expect(ShellLayout.frame(.dial, in: .door) == ShellLayout.mergedFrame(.page))
        #expect(ShellLayout.frame(.switcher, in: .door) == ShellLayout.mergedFrame(.doorTitle))
        #expect(ShellLayout.frame(.dial, in: .landing) == LandingPlace.Doors.dial)
    }

    @Test func everyPlaceExistsInSomeLayout() {
        for place in Place.allCases {
            #expect(ShellLayout.exists(place, in: .landing) || ShellLayout.exists(place, in: .door), "\(place)")
        }
    }

    @Test func theNewRoomsWordsWaitUntilTheOldRoomsAreGone() {
        #expect(ShellTiming.contentOut < ShellTiming.roomArrive)
        for place in Place.allCases {
            #expect(ShellTiming.roomEntryEnd(place) < 1, "\(place)")
        }
        // The foot's old pair leaves in 0.22 s; the new one waits for it.
        #expect(ShellTiming.footArrive >= 0.22)
    }

    @Test func theWholeChangeEndsWithinASecond() {
        for place in Place.allCases {
            for move in [PlaceMove.move, .collapseAndForm, .enter, .leave] {
                for (merging, splitting) in [(false, false), (true, false), (false, true)] {
                    let end = ShellTiming.entryEnd(place, move: move, merging: merging, splitting: splitting)
                    #expect(end < 1, "\(place) \(move) ends at \(end)")
                }
            }
        }
    }
}

struct ShellBackTests {
    @Test func aPullPastEightyCommitsAndAShortOneSettlesBack() {
        #expect(ShellBack.commits(CGSize(width: 81, height: 0)))
        #expect(!ShellBack.commits(CGSize(width: 79, height: 0)))
        #expect(!ShellBack.commits(CGSize(width: 140, height: 160)), "a mostly vertical drag is not a back pull")
    }

    @Test func thePullIsFullAtOneTwentyWithTheSheetsNumbers() {
        #expect(ShellBack.full == 120)
        #expect(ShellBack.blur == 2.4)
        #expect(1 - ShellBack.fade == 0.6)
        #expect(1 + ShellBack.grow == 1.18)
        #expect(ShellBack.settle == 0.28)
    }
}

/// The root shell (sheet 283 v5): Bridge and every room in one shell, the place-by-place move between them.
@MainActor
struct RootShellTests {
    private static let rooms = ["log", "deck", "galley", "watch", "purse", "lookout", "settings"]

    @Test func bridgeToEveryRoomAndBackRestoresBridge() {
        let navigator = ShellNavigator(root: .landing(BridgeRoomContent.room))
        for room in Self.rooms {
            navigator.state.widgetIndex = 2
            navigator.push(.landing(room))
            #expect(navigator.route.room == room)
            navigator.push(.door(room, "first"))
            navigator.pop()
            navigator.pop()
            #expect(navigator.route == .landing(BridgeRoomContent.room))
            #expect(navigator.state.widgetIndex == 2, "Bridge's state came back from \(room)")
        }
    }

    @Test func bridgeHoldsItsPlacesAndKeepsTheRestEmpty() {
        let screen = BridgeRoomContent().screen(for: .landing("bridge"), state: RoomState())
        #expect(screen.layout == .bridge)
        for place in [Place.title, .switcher, .keystone, .caption, .widget, .dial, .actionWord] {
            #expect(screen[place]?.kind == .scene, "\(place)")
        }
        for place in [Place.navWord, .glyph, .tess, .needs, .doorSummary] {
            #expect(screen[place] == nil, "\(place) is kept empty on Bridge")
        }
    }

    @Test func bridgeFramesAreTheSheets() {
        #expect(ShellLayout.frame(.title, in: .bridge) == LandingPlace.Masthead.settingsWord)
        #expect(ShellLayout.frame(.switcher, in: .bridge) == LandingPlace.Masthead.departureBoard)
        #expect(ShellLayout.frame(.dial, in: .bridge) == LandingPlace.doors.frame)
        // Needs and the door summary fold into the board and the apps dial on Bridge, and spread out of them.
        #expect(ShellLayout.travel(.needs, from: .bridge, to: .landing) == .split(from: .switcher))
        #expect(ShellLayout.travel(.doorSummary, from: .bridge, to: .landing) == .split(from: .dial))
        #expect(ShellLayout.travel(.title, from: .bridge, to: .landing) == .glide)
    }

    @Test func betweenBridgeAndARoomEveryPlacePlaysItsOwnMoveAndTheKeystoneFlips() {
        let bridge = BridgeRoomContent().screen(for: .landing("bridge"), state: RoomState())
        let log = NotesRoomContent(facts: ShellDiffTests.facts).screen(for: .landing("log"), state: RoomState())
        let enter = ShellPlan(from: bridge, to: log)
        for place in [Place.title, .switcher, .widget, .dial, .actionWord] {
            #expect(enter.moves[place] == .move, "\(place) plays its own move")
        }
        #expect(enter.flip == .rows)
        #expect(enter.flipIn)
        #expect(enter.style(.keystone).flip == .rows)
        let back = ShellPlan(from: log, to: bridge)
        #expect(back.flip == .rows)
        #expect(!back.flipIn)
    }

    @Test func aChangeOfRoomEmptiesEveryPlaceBeforeItFillsThem() {
        let bridge = BridgeRoomContent().screen(for: .landing("bridge"), state: RoomState())
        let log = NotesRoomContent(facts: ShellDiffTests.facts).screen(for: .landing("log"), state: RoomState())
        for plan in [
            ShellPlan(from: bridge, to: log, crossing: true),
            ShellPlan(from: log, to: bridge, crossing: true),
        ] {
            for place in Place.allCases {
                #expect(plan.style(place).context == .merge, "\(place) leaves and arrives in turn")
            }
            #expect(plan.style(.keystone).flip == .rows, "only the keystone turns across the change")
        }
    }

    @Test func aThemeColorReadTwiceIsTheSameColor() {
        #expect(Theme.Colors.Accent.chart == Theme.Colors.Accent.chart)
        #expect(Theme.Colors.ink == Theme.Colors.ink && Theme.Colors.inkSecondary == Theme.Colors.inkSecondary)
        #expect(Color(light: 0x112233, dark: 0xAABBCC) == Color(light: 0x112233, dark: 0xAABBCC))
        #expect(Color(light: 0x112233, dark: 0xAABBCC) != Color(light: 0x112233, dark: 0xAABBCD))
    }

    @Test func aThemeColorStillFollowsLightAndDark() {
        let color = UIColor(Color(light: 0x112233, dark: 0xAABBCC, lightAlpha: 1, darkAlpha: 0.5))
        for _ in 0 ..< 2 {
            for (style, hex, alpha) in [(UIUserInterfaceStyle.light, 0x112233, 1.0), (.dark, 0xAABBCC, 0.5)] {
                var (red, green, blue, opacity): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
                color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
                    .getRed(&red, green: &green, blue: &blue, alpha: &opacity)
                let shown = Int((red * 255).rounded()) << 16 | Int((green * 255).rounded()) << 8
                    | Int((blue * 255).rounded())
                #expect(shown == hex)
                #expect(abs(opacity - alpha) < 0.01)
            }
        }
    }

    @Test func everyRoomAskedTwiceGivesTheSameScreen() {
        // A screen that never equals itself makes the shell redraw without end.
        let lookout = LookoutRoomContent(facts: .init(snapshot: WeatherSample.make(now: .now, fahrenheit: true)))
        for route in [ShellRoute.landing("lookout"), .door("lookout", "hours"), .door("lookout", "week")] {
            #expect(lookout.screen(for: route, state: RoomState()) == lookout.screen(for: route, state: RoomState()))
        }
    }

    @Test func aRoomLoadsOncePerChangeNotOncePerDraw() async {
        let cache = RoomContentCache()
        let watched = ShellNavigator(root: .landing("log"))
        var loads = 0
        func draw(_ revision: Int) {
            _ = cache.content("log", stamp: .init(revision: revision, dark: false, minute: 0)) {
                loads += 1
                _ = watched.route
                return BridgeRoomContent()
            }
        }
        for _ in 0 ..< 10 {
            draw(1)
        }
        #expect(loads == 1)
        draw(2)
        #expect(loads == 2, "his change loads it again")
        cache.invalidate("log")
        draw(2)
        #expect(loads == 3, "a tap inside the room loads it again")
        watched.push(.door("log", "all"))
        for _ in 0 ..< 50 where cache.tick < 2 {
            await Task.yield()
        }
        draw(2)
        #expect(loads == 4, "something the load read moved")
    }

    /// The room in front is loaded while Home rests and opens without loading, but never with anything old in it.
    @Test func aRoomMadeReadyOnHomeIsOnlyUsedWhileNothingChanged() async {
        let watched = ShellNavigator(root: .landing("log"))
        var loads = 0
        let load: () -> any RoomContent = {
            loads += 1
            _ = watched.route
            return BridgeRoomContent()
        }
        func opened(_ room: String = "log", revision: Int = 1, minute: Int = 0, touches: Int = 1,
                    after change: (RoomContentCache) async -> Void = { _ in }) async -> Int
        {
            let cache = RoomContentCache()
            cache.prepare("log", stamp: .init(revision: 1, dark: false, minute: 0), touches: 0, load: load)
            await change(cache)
            loads = 0
            let stamp = RoomContentCache.Stamp(revision: revision, dark: false, minute: minute)
            for _ in 0 ..< 3 {
                _ = cache.content(room, stamp: stamp, touches: touches, load: load)
            }
            return loads
        }
        #expect(await opened() == 0, "the tap that opens it is the only touch")
        #expect(await opened(revision: 2) == 1)
        #expect(await opened(minute: 1) == 1)
        #expect(await opened(touches: 2) == 1, "he did something on Home first")
        #expect(await opened("deck") == 1)
        #expect(await opened(after: { $0.dropReady() }) == 1, "he was in another app")
        #expect(await opened(after: { $0.clear() }) == 1)
        #expect(await opened(after: { _ in
            watched.push(.door("log", "all"))
            for _ in 0 ..< 50 {
                await Task.yield()
            }
        }) == 1, "something the load read moved")
    }

    @Test func aRoomMadeReadyFollowsWhatItReadOnceItIsOpen() async {
        let cache = RoomContentCache()
        let watched = ShellNavigator(root: .landing("log"))
        let stamp = RoomContentCache.Stamp(revision: 1, dark: false, minute: 0)
        var loads = 0
        let load: () -> any RoomContent = {
            loads += 1
            _ = watched.route
            return BridgeRoomContent()
        }
        cache.prepare("log", stamp: stamp, touches: 0, load: load)
        _ = cache.content("log", stamp: stamp, touches: 1, load: load)
        watched.push(.door("log", "all"))
        for _ in 0 ..< 50 where cache.tick < 1 {
            await Task.yield()
        }
        _ = cache.content("log", stamp: stamp, touches: 1, load: load)
        #expect(loads == 2)
    }

    @Test func whatMovedIsReadAgainWhileHomeRestsAndNeverInALoop() async {
        let cache = RoomContentCache()
        let watched = ShellNavigator(root: .landing("log"))
        let stamp = RoomContentCache.Stamp(revision: 1, dark: false, minute: 0)
        var loads = 0
        let load: () -> any RoomContent = {
            loads += 1
            _ = watched.route
            return BridgeRoomContent()
        }
        for round in 0 ..< 12 {
            for _ in 0 ..< 5 {
                cache.prepare("log", stamp: stamp, touches: 0, load: load)
            }
            #expect(loads == min(round + 1, RoomContentCache.mostTries))
            watched.push(.door("log", "\(round)"))
            for _ in 0 ..< 50 {
                await Task.yield()
            }
        }
    }

    @Test func restingOnHomeLoadsAFewTimesAtMost() {
        let cache = RoomContentCache()
        var loads = 0
        func rest(_ room: String = "log", minutes: Range<Int>, touches: Int = 0) {
            for minute in minutes {
                for _ in 0 ..< 20 {
                    cache.prepare(room, stamp: .init(revision: 1, dark: false, minute: minute), touches: touches) {
                        loads += 1
                        return BridgeRoomContent()
                    }
                }
            }
        }
        rest(minutes: 0 ..< 1)
        #expect(loads == 1)
        rest(minutes: 1 ..< 30)
        #expect(loads == RoomContentCache.mostTries)
        rest(minutes: 30 ..< 31, touches: 1)
        #expect(loads == RoomContentCache.mostTries + 1, "he touched Home again")
    }

    @Test func tessWearsTheRoomsOwnColor() {
        let rooms: [AppID] = [.training, .kitchen, .money, .notes, .routines]
        for room in rooms {
            for dark in [false, true] {
                let paints = SoulRoomDirector(room: room).paints(dark: dark, pageAccents: [room])
                #expect(paints.first == SoulRoomTint.hex(room, dark: dark))
                let own = SoulPaints.lch(SoulRoomTint.hex(room, dark: dark))
                for paint in paints {
                    let near = SoulPaints.lch(paint)
                    #expect(abs(near.lightness - own.lightness) < 0.06 && near.chroma < own.chroma + 0.02, "\(room)")
                }
            }
        }
    }

    @Test func eachRoomFlipsInItsOwnOrder() {
        let orders: Set<Double> = Set(KeystoneFlip.allCases.map {
            TileFlipTransition.order(column: 3, row: 5, flip: $0)
        })
        #expect(orders.count == KeystoneFlip.allCases.count, "the orders differ")
        // Log row by row: the top row's tiles start before the second row's.
        #expect(TileFlipTransition.order(column: 15, row: 0, flip: .rows)
            < TileFlipTransition.order(column: 0, row: 1, flip: .rows))
        // Watch from the ground up.
        #expect(TileFlipTransition.order(column: 0, row: 7, flip: .groundUp)
            < TileFlipTransition.order(column: 0, row: 0, flip: .groundUp))
        // The whole flip ends inside a second.
        #expect(TileFlipTransition.whole < 1)
    }

    @Test func rootContentGivesEachRoomItsFlip() {
        let content = RootShellContent(rooms: ["log": NotesRoomContent(facts: ShellDiffTests.facts),
                                               "bridge": BridgeRoomContent()],
                                       flips: ["log": .rows])
        #expect(content.screen(for: .landing("log"), state: RoomState()).flip == .rows)
        #expect(content.screen(for: .landing("bridge"), state: RoomState()).flip == nil)
        #expect(content.screen(for: .landing("nowhere"), state: RoomState()).slots.isEmpty)
    }

    @Test func homeLinksAndDoorsOpenTheirShellRooms() {
        #expect(ShellRoomIDs.room(for: HomeLink.notes) == "log")
        #expect(ShellRoomIDs.room(for: HomeLink.training) == "deck")
        #expect(ShellRoomIDs.room(for: HomeV2Door.lookout) == "lookout")
        #expect(ShellRoomIDs.room(for: HomeV2Door.app(.kitchen)) == "galley")
        #expect(ShellRoomIDs.room(for: HomeLink.today) == nil)
        #expect(Set(ShellRooms.drivers().keys) == Set(Self.rooms + (ChartRoomFlag.isOn ? [DocumentRoom.room] : [])),
                "every room has a driver")
    }

    /// Bridge's own live switch wraps the whole shell. It once closed as soon as a room opened, which froze the
    /// woodland, the Lookout sky and every glyph.
    @Test func aRoomInTheShellKeepsMoving() {
        #expect(BridgeLife.isLive(covered: false, showing: false, inShell: true), "a room is showing")
        #expect(BridgeLife.isLive(covered: false, showing: true, inShell: true))
        #expect(!BridgeLife.isLive(covered: true, showing: true, inShell: true), "her layer is over it")
        #expect(!BridgeLife.isLive(covered: false, showing: false, inShell: false), "Home alone, hidden")
    }
}

/// The shell on a real screen: a route that was pushed before the first page was up.
@MainActor
struct ShellOpeningTests {
    private struct OnePage: RoomContent {
        var room: String {
            "log"
        }

        func screen(for route: ShellRoute, state _: RoomState) -> Screen {
            Screen(layout: route.level == 0 ? .landing : .door,
                   slots: [.navWord: SlotContent(id: "nav", kind: .text, payload: .navWord("Bridge"))])
        }
    }

    @Test func aRoutePushedBeforeTheFirstPageStillEndsItsChange() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let navigator = ShellNavigator(root: .landing("log"))
        navigator.push(.door("log", "all"))
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(
            rootView: ShellView(room: OnePage(), navigator: navigator, accent: .black) { _ in }
        )
        window.isHidden = false
        defer { window.isHidden = true }
        for _ in 0 ..< 60 where navigator.change != nil {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(navigator.change == nil, "nothing plays on the first page, so nothing is left in flight")
        #expect(navigator.route == .door("log", "all"))
    }
}
