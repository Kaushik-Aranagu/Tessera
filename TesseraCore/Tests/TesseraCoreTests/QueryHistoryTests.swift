import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// Lookups over his history, on the small test world: the first time something happened, rows that say their day,
/// spending by month and currency, and nights by week. Each answer is checked against the world's own key.
@MainActor
struct QueryHistoryTests {
    let store = ObjectStore.open(inMemory: true)
    let engine: ActionEngine
    let world = EvalWorld.make(.small)

    init() throws {
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        try EvalWorldSeeder.seed(world, into: engine)
    }

    func run(_ query: Query) throws -> QueryResult {
        try QueryEngine.run(query, engine: engine, now: world.now, calendar: EvalWorld.calendar)
    }

    func expected(_ id: String) throws -> EvalQuestion.Expected {
        try #require(EvalWorldKey(world).questions().first { $0.id == id }?.expected)
    }

    @Test func theFirstTimeIsOneLookup() throws {
        guard case let .day(day) = try expected("when/first-140-deadlift") else { throw QueryError("no day") }
        let first = try run(Query(from: ["sets"], where: [.init(field: "exercise", op: "isa", value: "Deadlift"),
                                                          .init(field: "weight", op: ">=", value: "140")],
                                  agg: .init(kind: "earliest")))
        let found = try Date(timeIntervalSince1970: #require(first.value))
        #expect(EvalWorld.calendar.isDate(found, inSameDayAs: day), "\(first.line)")
    }

    @Test func groceriesByMonthMatchTheKey() throws {
        guard case let .number(september, _) = try expected("math/groceries-sep") else { throw QueryError("no number") }
        let groceries = Query.Pred(field: "category", op: "=", value: "groceries")
        let one = try run(Query(from: ["spends"], where: [groceries], during: .init(range: "month:2026-09"),
                                agg: .init(kind: "sum", field: "amount")))
        #expect(try abs(#require(one.value) - september) < 0.005, "\(one.line)")
        let months = try run(Query(from: ["spends"], where: [groceries], group: "month",
                                   agg: .init(kind: "sum", field: "amount"), limit: 12))
        let found = try #require(months.groups.first { $0.name == "September 2026" })
        #expect(abs(found.value - september) < 0.005, "\(months.line)")
    }

    @Test func eurosNeverAddToDollars() throws {
        let june = Query(
            from: ["spends"],
            during: .init(range: "month:2026-06"),
            agg: .init(kind: "sum", field: "amount")
        )
        guard case let .number(euros, _) = try expected("math/trip-euros") else { throw QueryError("no number") }
        let all = try run(june)
        #expect(all.value == nil && all.line.contains("EUR") && all.line.contains("USD"), "\(all.line)")
        #expect(all.line.contains("\(MeasureFormat.number(euros, unit: "")) EUR"), "\(all.line)")
        var split = june
        split.group = "month"
        #expect(try run(split).groups.count == 2)
    }

    @Test func aReversedSpendIsNotThere() throws {
        let october = try run(Query(from: ["spends"], where: [.init(field: "note", op: "~", value: "headphones")],
                                    agg: .init(kind: "count")))
        #expect(october.value == 0)
    }

    @Test func theShortestSleepWeekIsOneLookup() throws {
        guard case let .day(monday) = try expected("acrossRooms/shortest-sleep-week")
        else { throw QueryError("no day") }
        let weeks = try run(Query(
            from: ["sleep nights"],
            group: "week",
            agg: .init(kind: "avg", field: "asleepMinutes"),
            sort: .init(field: "asleepMinutes", descending: false)
        ))
        let day = EvalWorld.calendar.component(.day, from: monday)
        #expect(weeks.groups.first?.name.hasPrefix("week of \(day) ") == true, "\(weeks.line)")
        #expect(weeks.line.contains(" h) over 7"), "\(weeks.line)")
    }

    /// A night is kept at midnight of the morning he woke up, so it belongs to that day and that week, and the week's
    /// average is the key's.
    @Test func aNightCountsOnTheDayHeWokeUp() throws {
        guard case let .number(hours, _) = try expected("acrossRooms/sleep-best-squat-week")
        else { throw QueryError("no number") }
        let week = try run(Query(from: ["sleep"], during: .init(range: "week:2026-10-13"),
                                 agg: .init(kind: "avg", field: "asleepMinutes")))
        #expect(try abs(#require(week.value) / 60 - hours) < 0.051, "\(week.line)")
        // The planted short week: 5.5, 5.8, 5.4, 5.7, 5.6, 5.9 and 5.3 hours.
        let short = try run(Query(from: ["sleep"], during: .init(range: "week:2026-09-14"),
                                  agg: .init(kind: "sum", field: "asleepMinutes")))
        #expect(try abs(#require(short.value) - 39.2 * 60) < 1, "\(short.line)")
        let one = try run(Query(from: ["sleep"], during: .init(range: "date:2026-09-14"),
                                agg: .init(kind: "sum", field: "asleepMinutes")))
        #expect(one.value == 330, "\(one.line)")
    }

    @Test func aRowSaysItsDay() throws {
        let cooks = try run(Query(from: ["cooks"], during: .init(range: "days:2026-07-01..2026-07-12")))
        #expect(cooks.line.contains(" Jul"), "\(cooks.line)")
        // A day in another year says which.
        let first = try run(Query(from: ["workouts"], agg: .init(kind: "earliest")))
        #expect(first.line.hasSuffix(" 2025"), "\(first.line)")
    }

    @Test func aRangeThatEndsBeforeItStartsIsRefused() {
        #expect(throws: QueryError.self) {
            try run(Query(from: ["cooks"], during: .init(range: "days:2026-07-12..2026-07-01")))
        }
        #expect(throws: QueryError.self) { try run(Query(from: ["cooks"], during: .init(range: "week:2026"))) }
    }

    /// With Claude's old walls back up, and through a link from a note, spending and nights are not there.
    @Test func theWallsStillHold() throws {
        ClaudeSees.$everything.withValue(false) {
            for from in ["spends", "spending", "sleep", "sleep nights"] {
                #expect(throws: QueryError.self) { try run(Query(from: [from], agg: .init(kind: "count"))) }
            }
        }
        let spendClass = try #require(engine.classes[.spend])
        let spend = try #require(store.objects(of: spendClass).first)
        let note = try store.create(#require(engine.classes[.note]), title: "About a buy")
        try store.setLinks("about", on: note, to: [spend])
        let linked = try run(Query(from: ["notes"], agg: .init(kind: "sum", field: "about.amount")))
        #expect(linked.value == nil)
    }
}
