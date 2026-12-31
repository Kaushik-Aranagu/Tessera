import CoreGraphics
import Foundation
@testable import Tessera
import Testing

/// Sheets 284 and 419: the Page's rows and the one that is open, the item page's frames, the Deck's sets, and the page
/// elements
/// passing the conformance suite.
struct RankedPageTests {
    private let block = CGRect(x: 24, y: 412, width: 354, height: 364)

    @Test(arguments: 1 ... 7)
    func theOpenRowIsTheTallestWhicheverItIs(count: Int) {
        for open in 0 ..< count {
            let rows = RankedLayout.rows(count: count, open: open, in: block)
            #expect(rows[open].rect.height == 84 && rows[open].titleSize == 32)
            #expect(rows.map(\.rect.height).reduce(0, +) <= 364.001, "never past the block")
            #expect(rows.allSatisfy { $0.rect.height >= 45 }, "\(count) rows, \(open) open")
            #expect(rows.indices.allSatisfy { rows[$0].showsSub == ($0 == open) }, "only the open row says more")
            let others = rows.indices.filter { $0 != open }.map { rows[$0].titleSize }
            #expect(others == others.sorted(by: >) && Set(others).count == others.count, "no list is all one size")
            #expect(others.allSatisfy { (20 ... 28).contains($0) })
        }
    }

    @Test func slidingOntoARowNeverOpensAnotherOne() {
        // Opening a row moves its neighbours: the finger must still be on the row it opened.
        for count in 2 ... 7 {
            for open in 0 ..< count {
                let rows = RankedLayout.rows(count: count, open: open, in: block)
                for y in stride(from: CGFloat(412), to: 776, by: 1) {
                    let next = RankedLayout.index(at: y, in: rows)
                    guard abs(next - open) == 1 else { continue }
                    let edge = next > open ? rows[next].rect.minY : rows[next].rect.maxY - 0.001
                    let after = RankedLayout.rows(count: count, open: next, in: block)
                    #expect(RankedLayout.index(at: edge, in: after) == next, "\(count) rows, \(open) to \(next)")
                }
            }
        }
    }

    @Test func unitsAreHalfTheValueButNeverUnderTenPoints() {
        for row in RankedLayout.rows(count: 7, in: block) {
            #expect(row.unitSize == max(10, row.valueSize / 2) && row.valueSize == row.titleSize)
            #expect(row.titleSize * 1.25 <= row.rect.height, "a row holds its name")
        }
    }

    @Test func rowsNeverOverlapAtAnyDynamicTypeSize() {
        for scale in [0.86, 1, 1.21, 1.32] as [CGFloat] {
            for open in 0 ..< 7 {
                let rows = RankedLayout.rows(count: 7, open: open, in: block, scale: scale)
                for (above, below) in zip(rows, rows.dropFirst()) {
                    #expect(above.rect.maxY <= below.rect.minY + 0.001)
                }
                #expect(rows.allSatisfy { $0.titleSize * 1.25 <= $0.rect.height + 0.001 })
                #expect(rows[6].rect.maxY <= 776.001)
            }
        }
        #expect(RankedLayout.rows(count: 5, in: block, scale: 1.32)[0].subSize == 21)
    }

    @Test func thePageOpensOnTheOneThatMattersNow() {
        var rows = (0 ..< 5).map { LevelRow(id: "r\($0)", title: "Lift \($0)") }
        rows[0].state = .done
        var data = RankedPageData(rows: rows, accent: .red, moreID: "more")
        #expect(data.openIndex(in: rows, chosen: nil) == 1, "the first one not done")
        data.opensOn = "r3"
        #expect(data.openIndex(in: rows, chosen: nil) == 3)
        #expect(data.openIndex(in: rows, chosen: "r0") == 0, "where he let go")
        #expect(data.openIndex(in: rows, chosen: "gone") == 3)
        #expect(data.openIndex(in: rows + [LevelRow(id: "more", title: "4 more")], chosen: "more") == 3)
    }

    @Test func theSecondLineNeverSaysTheNameOrTheValueAgain() {
        #expect(LevelRow(id: "a", title: "Limes", value: "3", sub: "3").more.isEmpty)
        #expect(LevelRow(id: "a", title: "Black beans", value: "1", unit: "can", sub: "1 can").more.isEmpty)
        #expect(LevelRow(id: "a", title: "Salsa", value: "1", sub: "Open since Sunday").more == "Open since Sunday")
    }

    @Test func aNameIsOneLineUntilTheLargestText() {
        #expect(RankedLayout.rows(count: 4, in: block, scale: 1.21).allSatisfy { $0.titleLines == 1 })
        #expect(RankedLayout.rows(count: 4, in: block, scale: 1.32)[0].titleLines == 2)
        let row = LevelRow(id: "a", title: "Black bean tacos").shortened { _ in "Bean tacos" }
        #expect(row.short == "Bean tacos" && row.title == "Black bean tacos")
        #expect(LevelRow(id: "b", title: "Private", isPrivate: true).shortened { _ in "Secret" }.short == nil)
    }

    @Test func moreThanSevenRowsKeepSixAndAMoreRow() {
        let rows = (0 ..< 12).map { LevelRow(id: "r\($0)", title: "Lift \($0)") }
        let shown = RankedLayout.shown(rows, moreID: "more:library")
        #expect(shown.count == 7)
        #expect(shown.last?.id == "more:library")
        #expect(shown.last?.title == "6 more")
        #expect(RankedLayout.shown(rows, moreID: nil).count == 7)
        #expect(RankedLayout.shown(Array(rows.prefix(7)), moreID: "more:library").count == 7)
        // At the largest text sizes, four and the rest, but only where the rest has somewhere to go.
        #expect(RankedLayout.shown(rows, moreID: "more:library", most: 5).map(\.title).last == "8 more")
        #expect(RankedLayout.shown(rows, moreID: nil, most: 5).count == 7)
    }

    @Test func rowsSettleInAtThirtyEightHundredthsAndFortyFiveMillisecondsApart() {
        #expect(RankedLayout.rowSeconds == 0.38)
        #expect(RankedLayout.stagger(merging: false) == 0.045)
        // While a layout merges the stagger tightens so the last row lands with the change's clock.
        let last = 0.47 + 6 * RankedLayout.stagger(merging: true) + RankedLayout.rowSeconds
        #expect(last <= ShellTiming.whole)
    }

    @Test func theItemPageSplitsTheBlockIntoFactsAndBody() {
        let block = CGRect(x: 24, y: 412, width: 354, height: 364)
        #expect(ItemPageLayout.factsFrame(in: block) == CGRect(x: 24, y: 412, width: 354, height: 64))
        #expect(ItemPageLayout.bodyFrame(in: block) == CGRect(x: 24, y: 484, width: 354, height: 292))
        let columns = ItemPageLayout.columns(in: ItemPageLayout.factsFrame(in: block))
        #expect(abs(columns[0].width / columns[1].width - 1.2) < 0.001)
        #expect(columns[1].width == columns[2].width)
        #expect(abs(columns.map(\.width).reduce(0, +) - 354) < 0.001)
    }

    @Test func thePageBlockIsTheShellsPageRect() {
        #expect(PageFrames.block == CGRect(x: 24, y: 412, width: 354, height: 364))
        #expect(PageFrames.block == ShellLayout.mergedFrame(.page))
    }

    @Test func theSetsBodyShowsWarmUpsDoneNextAndTodo() {
        let lines = DeckSets.lines(last: [DeckSets.Entry(weight: 80, reps: 5), DeckSets.Entry(weight: 80, reps: 5),
                                          DeckSets.Entry(weight: 80, reps: 4)],
                                   today: [DeckSets.Entry(weight: 80, reps: 5)], planned: 3)
        #expect(lines.map(\.label) == ["Warm-up", "Set 1", "Set 2", "Set 3"], "one warm-up row")
        #expect(lines.map(\.state) == [.done, .done, .next, .todo])
        #expect(lines.first?.weight == DeckSets.weightText(40).number)
        #expect(lines[3].reps == "4", "a set shows what last time did at that place")
    }

    @Test func nothingLoggedMakesTheFirstLineNext() {
        let lines = DeckSets.lines(last: [DeckSets.Entry(weight: 60, reps: 8)], today: [], planned: 2)
        #expect(lines.first?.state == .next)
        #expect(lines.filter { $0.state == .next }.count == 1)
        #expect(DeckSets.lines(last: [], today: [], planned: 3).isEmpty)
    }

    @Test func tonightsWeightRunsThroughTheSets() {
        let last = [DeckSets.Entry(weight: 80, reps: 8), DeckSets.Entry(weight: 80, reps: 7),
                    DeckSets.Entry(weight: 77.5, reps: 6)]
        let lines = DeckSets.lines(last: last, today: [], planned: 3, tonight: DeckSets.Entry(weight: 85, reps: 5))
        #expect(lines.dropFirst().map(\.weight) == Array(repeating: DeckSets.weightText(85).number, count: 3))
        #expect(lines.dropFirst().map(\.reps) == ["5", "7", "6"])
        #expect(DeckSets.startObject(lines).contains(DeckSets.weightText(85).number))
        // The same weight as last time leaves the page as it was, and so does a set already logged.
        #expect(DeckSets.lines(last: last, today: [], planned: 3, tonight: last[0])
            == DeckSets.lines(last: last, today: [], planned: 3))
        #expect(DeckSets.lines(last: last, today: [last[0]], planned: 3, tonight: DeckSets.Entry(weight: 85, reps: 5))
            == DeckSets.lines(last: last, today: [last[0]], planned: 3))
    }

    @Test func bodyweightSetsReadBW() {
        let lines = DeckSets.lines(last: [DeckSets.Entry(weight: 0, reps: 12)], today: [], planned: 1)
        #expect(lines.map(\.weight) == ["Body"])
        #expect(lines.map(\.label) == ["Set 1"], "no warm-up ramp from a bodyweight lift")
    }

    @Test func lastTimeSaysOneWeightOnce() {
        let same = [DeckSets.Entry(weight: 80, reps: 5), DeckSets.Entry(weight: 80, reps: 5),
                    DeckSets.Entry(weight: 80, reps: 4)]
        #expect(DeckSets.lastTime(same).hasSuffix(", 5, 5 and 4"))
        #expect(!DeckSets.lastTime(same).contains("\u{00D7}"), "never a times sign")
        let level = [DeckSets.Entry(weight: 80, reps: 5), DeckSets.Entry(weight: 80, reps: 5)]
        #expect(DeckSets.lastTime(level).hasSuffix(", 2 sets of 5"))
        #expect(DeckSets.lastTime([]) == "")
    }

    @Test func theSiblingsWindowKeepsTheCurrentRow() {
        let rows = (0 ..< 12).map { LevelRow(id: "r\($0)", title: "Lift \($0)") }
        for current in ["r0", "r6", "r11"] {
            let body = SiblingsBody.make(rows: rows, current: current)
            #expect(body.rows.count == 7)
            #expect(body.rows.contains { $0.id == current })
        }
    }

    @Test func theStateColoursAreSheet241sOnly() {
        #expect(RankState.none.color == nil)
        for state in [RankState.done, .late, .best, .planned] {
            #expect(state.color != nil)
        }
    }

    @Test func thePageElementsAreRegisteredAndPassTheSuite() {
        let elements: [any TesseraElement] = [RankedPageElement(), ItemPageElement.sets, ItemPageElement.siblings,
                                              ItemPageElement.hours, ItemPageElement.grown]
        for element in elements {
            #expect(ElementRegistry.contains(element.spec.name), "\(element.spec.name) is registered")
            let results = ElementConformance.run(spec: element.spec)
            let blocks = ElementConformance.blocks(results)
            #expect(blocks.isEmpty, "\(ElementConformance.report(blocks).joined(separator: "\n"))")
        }
    }

    @Test func aBestFromTheLastMonthSaysHowLongAgoInWords() {
        let calendar = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func ago(_ days: Int) -> String? {
            DeckSets.ago(calendar.date(byAdding: .day, value: -days, to: now) ?? now, now: now, calendar: calendar)
        }
        #expect(ago(0) == "today")
        #expect(ago(1) == "yesterday")
        #expect(ago(3) == "three days ago")
        #expect(ago(7) == "a week ago")
        #expect(ago(21) == "three weeks ago")
        #expect(ago(45) == nil, "older ones keep the date")
    }

    @Test func theStartObjectNamesTheFirstWorkingSet() {
        let lines = DeckSets.lines(last: [DeckSets.Entry(weight: 80, reps: 5)], today: [], planned: 2)
        #expect(DeckSets.startObject(lines).hasPrefix("set 1, 80"))
        #expect(DeckSets.ordinal(0) == "first lift" && DeckSets.ordinal(6) == "lift 7")
    }
}
