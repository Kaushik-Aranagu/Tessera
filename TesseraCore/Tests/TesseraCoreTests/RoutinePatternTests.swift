import Foundation
@testable import TesseraCore
import Testing

struct RoutinePatternTests {
    private let journal = UUID(), read = UUID(), walk = UUID()
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 6) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private func pattern(_ runs: [UUID: [RoutineRun]], walled: Set<UUID> = [], now: Date? = nil)
        -> [UUID: RoutinePattern]
    {
        RoutinePattern.all(runs, walled: walled, now: now ?? at(28, 23, 59), calendar: calendar)
    }

    @Test func itFindsWhatARoutineComesRightAfter() {
        let journals = (10 ... 20).map { RoutineRun.tended(at: at($0, 21, 30)) }
        let reads = (10 ... 20).map { RoutineRun.tended(at: at($0, $0 == 12 ? 13 : 21, 50)) }
        let found = pattern([journal: journals, read: reads])
        #expect(found[read]?.follows == .init(routine: journal, times: 10, of: 11))
        #expect(found[journal]?.follows == nil)
        #expect(found[read]?.moments.first?.after == journal)
    }

    @Test func theNearestOneBeforeIsTheOneItFollows() {
        let days = 10 ... 16
        let found = pattern([journal: days.map { .tended(at: at($0, 21, 0)) },
                             read: days.map { .tended(at: at($0, 21, 20)) },
                             walk: days.map { .tended(at: at($0, 21, 40)) }])
        #expect(found[walk]?.follows?.routine == read && found[read]?.follows?.routine == journal)
    }

    @Test func checkedOffTogetherSaysNothingAboutOrder() {
        let days = 10 ... 16
        let found = pattern([journal: days.map { .tended(at: at($0, 22, 0)) },
                             read: days.map { .tended(at: at($0, 22, 0).addingTimeInterval(20)) }])
        #expect(found[read]?.follows == nil && found[journal]?.follows == nil)
    }

    @Test func aFewTimesIsNotAHabit() {
        let found = pattern([journal: (10 ... 13).map { .tended(at: at($0, 21, 0)) },
                             read: (10 ... 13).map { .tended(at: at($0, 21, 20)) }])
        #expect(found[read]?.follows == nil && found[read]?.window == nil)
        #expect(found[read]?.moments.count == 4)
    }

    @Test func aWalledRoutineIsNeverNamedOrRead() {
        let days = 10 ... 20
        let runs: [UUID: [RoutineRun]] = [journal: days.map { .tended(at: at($0, 21, 0)) },
                                          read: days.map { .tended(at: at($0, 21, 20)) }]
        let found = pattern(runs, walled: [journal])
        #expect(found[read]?.follows == nil)
        #expect(found[read]?.moments.allSatisfy { $0.after == nil } == true)
        #expect(found[journal] == RoutinePattern.none)
    }

    @Test func theWindowLeavesOutTheOddDay() {
        var minutes = Array(repeating: 1050, count: 13)
        minutes.append(300)
        #expect(RoutinePattern.window(of: minutes) == 1050 ... 1050)
        #expect(RoutinePattern.window(of: [10, 12, 14, 16, 18, 21, 400]) == 10 ... 25)
        #expect(RoutinePattern.window(of: [10, 12]) == nil)
    }

    @Test func pastMidnightSitsAfterElevenPM() {
        let found = pattern([read: [.tended(at: at(10, 23)), .tended(at: at(12, 0, 30))]])
        #expect(found[read]?.moments.map(\.minute) == [19 * 60, 20 * 60 + 30])
        #expect(found[read]?.moments.last?.day == at(11, 0))
        #expect(RoutinePattern.clockMinute(20 * 60 + 30) == 30)
    }

    @Test func itSaysWhenARoutineHasMoved() {
        #expect(RoutinePattern.shift(of: Array(repeating: 600, count: 7) + Array(repeating: 637, count: 7)) == 35)
        #expect(RoutinePattern.shift(of: Array(repeating: 600, count: 7) + Array(repeating: 610, count: 7)) == nil)
        #expect(RoutinePattern.shift(of: Array(repeating: 600, count: 9)) == nil)
    }

    @Test func clocksChangingMovesNothing() {
        // November 1, 2026: clocks go back in New York.
        let days = (25 ... 31).map { at($0, 7, month: 10) } + (1 ... 7).map { at($0, 7, month: 11) }
        let found = pattern([walk: days.map { .tended(at: $0) }], now: at(7, 20, month: 11))
        #expect(found[walk]?.window == 180 ... 180 && found[walk]?.shift == nil)
    }

    @Test func onlyTheLastFourWeeksAndNothingAhead() {
        let runs = [RoutineRun.tended(at: at(1, 9, month: 4)), .tended(at: at(20, 9)), .tended(at: at(20, 18)),
                    .tended(at: at(29, 9))]
        #expect(pattern([walk: runs])[walk]?.moments.map(\.at) == [at(20, 9)])
    }
}
