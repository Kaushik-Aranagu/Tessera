import Foundation
import SwiftUI
@testable import Tessera
import TesseraCore
import Testing

/// Bridge per sheet 283 (QA, Oct 25): the one-thing box is the widget (header, a one-line Big line, Middle, Small, the
/// 80 pt sign), the dial wears the ship names with Lists folded into the Log, and no key word wears an underline.
@MainActor
struct BridgeWidgetTests {
    @Test func theWidgetSlotsMatchTheSheet() {
        #expect(HomeOneThing.height == LandingPlace.widget.frame.height)
        // The sign sits in its glyph place, 298, 444, 80 x 80.
        #expect(LandingPlace.widget.frame.minY + HomeOneThing.signTop == LandingPlace.Widget.glyph.minY)
        #expect(LandingPlace.widget.frame.maxX - 80 == LandingPlace.Widget.glyph.minX)
        #expect(HomeOneThing.signRoom == 92)
    }

    @Test func theHeaderIsTheRoomsShipName() {
        #expect(HomeOneThing.header(.training) == "Deck")
        #expect(HomeOneThing.header(.groceries) == "Galley")
        #expect(HomeOneThing.header(.list) == "Log")
        #expect(HomeOneThing.header(.weather) == "Lookout")
        #expect(HomeOneThing.header(.routine) == "Watch")
        #expect(HomeOneThing.header(.meal) == "Galley" && HomeOneThing.header(.tomorrow) == "Tonight")
    }

    @Test func aLongBigLineCutsOnAWholeWordAndNeverEllipsizes() {
        let cut = HomeOneThing.cut("Call the plumber about the kitchen sink tomorrow", width: 262)
        #expect(!cut.contains("...") && !cut.contains("…"))
        #expect("Call the plumber about the kitchen sink tomorrow".hasPrefix(cut))
        #expect(cut.count < 30)
        #expect(HomeOneThing.cut("Tacos", width: 262) == "Tacos")
    }

    @Test func theMiddleLinesKeyWordHasNoUnderline() {
        let text = HomeOneThing.midText("Packing, 2 left", keyword: "Packing", accent: .green)
        #expect(text.runs.allSatisfy { $0.underlineStyle == nil })
    }

    @Test func theDialWearsShipNamesWithListsFoldedIntoTheLog() {
        let rows = AppsListRows.make([])
        #expect(!rows.contains { $0.app == .lists })
        let names = Set(rows.map(\.name))
        #expect(names.isSuperset(of: ["Deck", "Galley", "Purse", "Log", "Watch"]))
        #expect(!names.contains("Training") && !names.contains("Kitchen") && !names.contains("Money"))
        // The Chart room sits after Purse while its flag is On (it is On unless turned Off in Developer mode).
        let chart = ChartRoomFlag.isOn ? [ChartRoomSummary.row().name] : []
        #expect(rows.map(\.name) == ["Log", "Lookout", "Deck", "Galley", "Watch", "Purse"] + chart + [
            "To do",
            "Settings",
        ])
        #expect(rows.first { $0.name == "Lookout" }?.door == .lookout)
        #expect(rows.first { $0.name == "Settings" }?.door == .settings)
        #expect(rows.first { $0.name == "Galley" }?.door == .app(.kitchen))
    }

    /// Home's wheel comes back from a room on the row he left it on, also when a row came in above it.
    @Test func theWheelFindsTheRowHeLeft() {
        let rows = AppsListRows.make([])
        let purse = rows.firstIndex { $0.name == "Purse" }
        #expect(purse != nil && AppsListRows.place(of: purse.map { rows[$0].id }, in: rows) == purse)
        #expect(AppsListRows.place(of: purse.map { rows[$0].id }, in: Array(rows.dropFirst())) == purse.map { $0 - 1 })
        #expect(AppsListRows.place(of: nil, in: rows) == nil && AppsListRows.place(of: "gone", in: rows) == nil)
    }

    @Test func theMiddleLineEndsBeforeTheSmallOneAtEverySize() {
        for size in DynamicTypeSize.allCases {
            #expect(HomeOneThing.midFont(HomeOneThing.midSize(size)).lineHeight <= HomeOneThing.midSlot, "\(size)")
        }
        #expect(HomeOneThing.midSize(.large) == 20)
    }

    @Test func aListInTheMiddleLineSaysHowManyMore() {
        let mid = "to get: banana, red onion, avocado, lime"
        #expect(HomeOneThing.midForms(mid) == [
            "To get: banana, red onion, avocado, lime", "To get: banana, red onion, avocado and 1 more",
            "To get: banana, red onion and 2 more", "To get: banana and 3 more", "To get: 4 things",
        ])
        #expect(HomeOneThing.midForms("Goes out today").first == "Goes out today")
        #expect(!HomeOneThing.midForms("At 6:45 pm, 20 min, serves two").contains { $0.contains("more") })
        for size in [DynamicTypeSize.large, .accessibility1, .accessibility5] {
            let line = HomeOneThing.midLine(mid, width: 262, typeSize: size)
            let font = HomeOneThing.midFont(HomeOneThing.midSize(size))
            #expect((line as NSString).size(withAttributes: [.font: font]).width <= 262, "\(size): \(line)")
            #expect(line.hasPrefix("To get: "), "\(size): \(line)")
        }
    }
}
