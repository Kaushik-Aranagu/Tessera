import Foundation
@testable import Tessera
import TesseraCore
import Testing

@MainActor
struct HomeLastThingTests {
    private let defaults = UserDefaults(suiteName: "home-last-thing-tests")!
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    private func thing() throws -> HomeThing {
        let kept = try HomeThing(last: HomeLastThing.sample(), kind: .task, accent: .app(.tasks))
        var fresh = kept
        fresh.stale = false
        fresh.taskID = UUID()
        return fresh
    }

    @Test func theLastThingComesBackStaleAndCannotBeStruck() throws {
        try HomeLastThing.save(thing(), isSample: false, now: now, defaults: defaults)
        let back = HomeLastThing.load(isSample: false, now: now, defaults: defaults)
        #expect(back?.big == "Groceries")
        #expect(back?.stale == true)
        #expect(back?.taskID == nil)
        #expect(HomeLastThing.load(isSample: true, now: now, defaults: defaults) == nil)
    }

    @Test func anotherDayShowsNothingAndNoThingClearsIt() throws {
        try HomeLastThing.save(thing(), isSample: false, now: now, defaults: defaults)
        #expect(HomeLastThing.load(isSample: false, now: now.addingTimeInterval(3 * 86400), defaults: defaults) == nil)
        HomeLastThing.save(nil, isSample: false, now: now, defaults: defaults)
        #expect(HomeLastThing.load(isSample: false, now: now, defaults: defaults) == nil)
    }
}

private extension HomeLastThing {
    static func sample() throws -> HomeLastThing {
        let data = Data("""
        {"id":"task","kind":"task","big":"Groceries","bigIsNumber":false,"mid":"Today at 5:45 pm","small":"",
        "accent":"ink","at":0}
        """.utf8)
        return try JSONDecoder().decode(HomeLastThing.self, from: data)
    }
}
