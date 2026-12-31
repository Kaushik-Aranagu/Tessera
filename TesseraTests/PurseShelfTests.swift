import Foundation
import SwiftUI
@testable import Tessera
import TesseraCore
import Testing

/// The Purse's pages are made when first opened, say what they always said, and are the same when asked again.
@MainActor
struct PurseShelfTests {
    let store: ObjectStore
    let engine: ActionEngine
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    init() throws {
        store = ObjectStore.open(inMemory: true)
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        let zone = calendar.timeZone
        engine.zone = { zone }
        let checking = try engine.perform(CreatePool(name: "Checking"), by: .user).output
        try engine.perform(LogInflow(amount: "2100", pool: checking.id, source: "paycheck", at: at(2)), by: .user)
        try engine.perform(AddBill(name: "Rent", amount: "1450", day: 20, from: at(1)), by: .user)
        for day in [3, 6, 9] {
            try spend("12", "lunch", at(day))
        }
    }

    func at(_ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: 12))!
    }

    func spend(_ amount: String, _ note: String, _ date: Date) throws {
        try engine.perform(LogSpend(amount: Double(amount)!, typed: amount, currency: nil, note: note, spentAt: date),
                           by: .user)
    }

    func shelf(_ now: Date) -> PurseShelf {
        PurseShelf(plan: MoneyPlan(store: store, classes: engine.classes, now: now, calendar: calendar),
                   accent: .green)
    }

    @Test func everyDoorAndRowHasItsPage() throws {
        let shelf = shelf(at(12))
        for id in PursePages.doors {
            #expect(shelf.door(id) != nil, "\(id)")
        }
        #expect(shelf.door("nowhere") == nil && shelf.kind("nowhere") == nil && shelf.kind("kind:nowhere") == nil)
        let bill = try #require(shelf.door("bills")?.rows.first)
        #expect(bill.title == "Rent" && shelf.kind(bill.id)?.name == "Rent")
        let kind = try #require(shelf.door("kinds")?.rows.first)
        #expect(kind.title == "Lunch" && shelf.kind(kind.id)?.name == "Lunch")
    }

    @Test func aPageIsMadeOnceAndANewShelfReadsAgain() throws {
        let first = shelf(at(12))
        let kinds = first.door("kinds")
        try spend("30", "shoes", at(11))
        #expect(first.door("kinds") == kinds, "kept with the landing it belongs to")
        #expect(shelf(at(12)).door("kinds")?.rows.count == 2)
    }

    @Test func theSameStateIsTheSameShelfWhateverWasOpened() throws {
        let opened = shelf(at(12))
        _ = opened.door("this month")
        #expect(opened == shelf(at(12)))
        try spend("30", "shoes", at(11))
        #expect(opened != shelf(at(12)), "what is said has changed")
    }
}
