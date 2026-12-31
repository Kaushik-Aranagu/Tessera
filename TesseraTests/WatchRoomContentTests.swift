import SwiftUI
@testable import Tessera
import Testing

/// The Watch on the standing shell (283 v5): the woodland stays untouched when a grove opens, the landing and the
/// door page fill the right places, and a private routine never shows its name.
@MainActor
struct WatchRoomContentTests {
    private static func tree(_ name: String, done: Bool = false, due: Bool = true) -> WoodlandTree {
        WoodlandTree(id: UUID(), name: name, isPrivate: name == "Private routine", days: 12, marks: [],
                     doneToday: done, dueToday: due, cap: 104, species: .oak, steps: 3)
    }

    private static let now = Date(timeIntervalSince1970: 1_798_300_000)

    static var facts: WatchRoomContent.Facts {
        let woodland = RoutinesWoodlandFacts(trees: [
            tree("Walk"),
            tree("Journal", done: true),
            tree("Private routine"),
        ])
        var facts = WatchRoomContent.Facts()
        facts.woodland = woodland
        let items = woodland.trees.map { tree in
            WatchPages.Item(id: tree.id, name: tree.name, isPrivate: tree.isPrivate,
                            minute: tree.name == "Walk" ? 1080 : nil,
                            doneAt: tree.doneToday ? now : nil, days: [now])
        }
        facts.items = items
        let lead = WatchPages.lead(items, now: now)
        facts.lead = lead?.id
        facts.entries = WatchPages.entries(items, now: now)
        facts.doors = WatchRoomContent.Facts.doors(woodland, items: items, now: now, scheme: .light)
        facts.widget = WatchPages.widget(items, lead: lead, accent: .red, now: now)
        facts.pages = ["today": WatchPages.page("today", items: items, now: now)]
        return facts
    }

    private let content = WatchRoomContent(facts: Self.facts)

    @Test func openingAGroveLeavesTheWoodlandTitleAndFootUntouched() {
        let landing = content.screen(for: .landing("watch"), state: RoomState())
        let door = content.screen(for: .door("watch", "today"), state: RoomState())
        let plan = PlaceMove.plan(from: landing, to: door)
        #expect(plan[.keystone] == .untouched)
        #expect(plan[.title] == .untouched)
        #expect(plan[.caption] == .move)
        #expect(plan[.actionWord] == .untouched)
        #expect(plan[.navWord] == .move)
        #expect(plan[.doorTitle] == .enter)
        #expect(plan[.page] == .enter)
        for place in [Place.switcher, .needs, .widget, .glyph, .dial, .doorSummary] {
            #expect(plan[place] == .leave, "\(place) leaves into the merge")
        }
    }

    @Test func theLandingFillsItsPlacesAndTheKeystoneIsTheWoods() {
        let landing = content.screen(for: .landing("watch"), state: RoomState())
        #expect(landing.layout == .landing)
        for place in [Place.title, .navWord, .switcher, .needs, .keystone, .caption, .widget, .glyph, .dial,
                      .doorSummary, .actionWord]
        {
            #expect(landing[place] != nil, "\(place) is filled")
        }
        #expect(landing[.doorTitle] == nil)
        #expect(landing[.page] == nil)
        #expect(landing[.tess] == nil)
        #expect(landing[.keystone]?.payload == .scene("watch.woods", label: "Your meadow"))
    }

    @Test func theTodayDoorIsADoorTitleAndAPage() {
        let door = content.screen(for: .door("watch", "today"), state: RoomState())
        #expect(door.layout == .door)
        #expect(door[.doorTitle] != nil)
        #expect(door[.page] != nil)
        for place in [Place.switcher, .needs, .widget, .glyph, .dial, .doorSummary] {
            #expect(door[place] == nil, "\(place) merged away")
        }
        guard case let .ranked(page)? = door[.page]?.payload else {
            Issue.record("the Today door has a page")
            return
        }
        #expect(page.rows.count == 3)
        #expect(page.rows.contains { $0.title == "Journal" && $0.state == .done })
    }

    @Test func aPrivateRoutineIsNeverNamed() {
        let door = content.screen(for: .door("watch", "today"), state: RoomState())
        guard case let .ranked(page)? = door[.page]?.payload else {
            Issue.record("the Today door has a page")
            return
        }
        #expect(page.rows.first { $0.isPrivate }?.title == "Private routine")
    }

    @Test func turningTheSwitcherChangesOnlyTheNeeds() {
        var night = RoomState()
        night.switcherIndex = WatchTime.night.rawValue
        let plan = PlaceMove.plan(from: content.screen(for: .landing("watch"), state: RoomState()),
                                  to: content.screen(for: .landing("watch"), state: night))
        #expect(plan[.needs] == .move)
        #expect(plan[.keystone] == .untouched)
        #expect(plan[.dial] == .untouched)
    }

    private func foot(_ facts: WatchRoomContent.Facts, _ time: WatchTime = .evening) -> [ShellStep] {
        var state = RoomState()
        state.switcherIndex = time.rawValue
        guard case let .action(steps, _)? = WatchRoomContent(facts: facts).screen(for: .landing("watch"), state: state)[
            .actionWord
        ]?.payload else { return [] }
        return steps
    }

    @Test func theFootStartsWhatThePageNames() throws {
        var facts = Self.facts
        #expect(foot(facts).map(\.verb) == ["Water", "Plant", "Pause"] && foot(facts).first?.object == "Walk")
        let walk = try #require(facts.lead)
        facts.begin = .init(id: walk, name: "Walk", minutes: 10)
        #expect(foot(facts).map(\.verb) == ["Begin", "Water", "Plant", "Pause"])
        #expect(foot(facts).first?.object == "10 minutes")
        // Another part of the day is showing, so it says which one it starts.
        #expect(foot(facts, .morning).first?.object == "Walk")
        // Something else has the steps: what is next stays first.
        facts.begin = .init(id: UUID(), name: "Tidy", minutes: 10)
        #expect(foot(facts).prefix(2).map(\.object) == ["Walk", "Tidy"])
    }

    @Test func theFirstDaySaysHowToStart() {
        var facts = WatchRoomContent.Facts()
        facts.doors = WatchRoomContent.Facts.doors(facts.woodland, items: [], now: Self.now, scheme: .light)
        #expect(foot(facts).map(\.verb) == ["Plant"])
        #expect(facts.needs(.night) == ["Plant your first one", "Say read after dinner"])
        let landing = WatchRoomContent(facts: facts).screen(for: .landing("watch"), state: RoomState())
        #expect(landing[.doorSummary] == nil && landing[.widget] == nil)
    }

    @Test func afterDaysAwayThereIsOneSmallThing() throws {
        var facts = Self.facts
        #expect(facts.back == nil)
        facts.small = .init(id: UUID(), name: "Stretch", minutes: 8)
        #expect(facts.back?.big == "Stretch" && facts.back?.middle == "About 8 minutes")
        #expect(facts.back?.step.id == "water.small")
        let walk = try #require(facts.items.first { $0.name == "Walk" })
        facts.small = .init(id: walk.id, name: walk.name, minutes: 8)
        #expect(facts.back?.small == "Usually around 6 pm")
        facts.smallHasSteps = true
        #expect(facts.back?.step.verb == "Begin" && facts.back?.step.hold == true)
    }

    @Test func theDoorsHoldNamesAndNoCounts() {
        let doors = Self.facts.doors
        #expect(doors.allSatisfy { $0.count == nil })
        #expect(doors.first { $0.id == "today" }?.lines == ["Walk", "Private routine"])
    }

    @Test func namingATreeMovesTheCaptionOnly() {
        var named = Self.facts
        named.selected = named.trees.first?.id
        let plan = PlaceMove.plan(from: content.screen(for: .landing("watch"), state: RoomState()),
                                  to: WatchRoomContent(facts: named).screen(for: .landing("watch"), state: RoomState()))
        #expect(plan[.caption] == .move)
        #expect(plan[.keystone] == .untouched)
    }

    @Test func theRegistryOpensTheWatch() {
        #expect(ShellRooms.ids.contains("watch"))
    }
}
