import CoreGraphics
import Foundation
import TesseraCore
import TesseraTess

// Sheet 288, the induction's next steps: the door Page (level 1) and the item page (level 2) as elements. Both fill the
// template and pass the same conformance suite; the kit's other body kinds inherit the item page.

/// The Page's block at levels 1 and 2 (24,412 354 x 364) and the places around it.
enum PageFrames {
    static let block = LandingPlace.widget.frame.union(LandingPlace.breathBelowWidget.frame)
        .union(LandingPlace.Doors.dial).union(LandingPlace.breathAboveFoot.frame)

    /// Every other place at levels 1 and 2 (the Door title or Item title is 24,106 354 x 70).
    static var neighbours: [CGRect] {
        [LandingPlace.Masthead.title, ShellLayout.mergedFrame(.doorTitle), LandingPlace.keystone.frame,
         LandingPlace.caption.frame, LandingPlace.Foot.actionWord, LandingPlace.Foot.tess]
    }
}

private func unchanged(_: RenderRequest) -> (frames: Int, arrives: Bool) {
    (frames: 0, arrives: true)
}

private func inheritedAnswers() -> [TemplateEntry: TemplateAnswer] {
    var answers: [TemplateEntry: TemplateAnswer] = [:]
    for entry in TemplateEntry.allCases {
        answers[entry] = .inherits
    }
    return answers
}

// MARK: - The Page (level 1)

/// The door's rows: a `ListElement` in the `page` place. Rows split the block by rank weights.
struct RankedPageElement: TesseraElement {
    /// The sample the suite draws: the Deck's Library, seven lifts with their bests.
    static let sample: [LevelRow] = [
        LevelRow(id: "a", title: "Bench Press", value: "100", unit: "kg", sub: "Best, Oct 12", state: .best),
        LevelRow(id: "b", title: "Back Squat", value: "140", unit: "kg", sub: "Last, Oct 20"),
        LevelRow(id: "c", title: "Deadlift", value: "170", unit: "kg", sub: "Last, Oct 17"),
        LevelRow(id: "d", title: "Overhead Press", value: "62.5", unit: "kg", sub: "Last, Oct 12"),
        LevelRow(id: "e", title: "Barbell Row", value: "85", unit: "kg"),
        LevelRow(id: "f", title: "Pull-up", value: "12", unit: "reps"),
        LevelRow(id: "g", title: "Dip", value: "15", unit: "reps", state: .planned),
    ]

    /// The open row's name, in pt; every other name steps down with it.
    static let sizeSteps: [CGFloat] = [32, 30, 28]

    var rows: [LevelRow] = Self.sample

    var spec: ElementSpec {
        var answers = inheritedAnswers()
        answers[.identity] = .says("Page, a ListElement, the page place at level 1")
        answers[.frame] =
            .says("24,412 354 x 364; the open row is 84 tall, the others share the rest by rank, 45 at least")
        answers[.shape] = .says("many: up to seven ranked rows, the last may stand for the rest")
        answers[.touch] = .says("tap a row for its item page; slide up or down to open the row under the finger, and the "
            + "centerpiece follows; across on the Door title goes to the next door")
        answers[.meaning] = .says("items are the rows (kind row), focus the open one, call openItem")
        answers[.moves] = .says("replace: rows leave softly and settle from the top, 0.38 s, 45 ms apart")
        answers[.look] = .says("the open row 32 pt in the room color with a 17 pt line under it; the others 28 down to "
            + "20 pt; value Outfit Light at the name's size, unit at half; a state colors the value")
        answers[.privacy] = .says("a private row is only its label (Private workout), never a value or sub line")
        answers[.stage] = .says("only the open row has a second line; a value never wraps")
        let rows = rows
        return ElementSpec(
            name: "Page",
            kind: .list,
            place: .page,
            shape: .many,
            frames: [1: PageFrames.block],
            levels: [1],
            neighbours: [1: PageFrames.neighbours],
            forms: [ElementFormSpec(
                name: "ranked",
                sizeSteps: Self.sizeSteps,
                densitySteps: ["designed", "no second line"],
                sizeFloor: 24
            )],
            moves: [ElementMove(name: "replace", milliseconds: 850)],
            answers: answers,
            render: { Self.draw($0, rows: rows) },
            meaning: { _ in Self.meaning(rows) },
            landing: { Self.draw($0, rows: rows) },
            unseen: unchanged
        )
    }

    static func meaning(_ rows: [LevelRow]) -> ElementMeaning {
        ElementMeaning(
            place: .page,
            items: rows.map { ElementItem(kind: "row", name: $0.title, isPrivate: $0.isPrivate) },
            focus: 0,
            calls: [ElementCall("openItem", .shell, phrases: ["open"], inputs: [CallInput("item", from: .referent)],
                                reaction: .navigate)]
        )
    }

    static func ink(_ row: LevelRow, index: Int) -> ElementInk {
        switch row.state {
        case .late where row.value.isEmpty: .late
        case .best where row.value.isEmpty: .best
        case .planned where row.value.isEmpty: .planned
        case .done where index != 0: .ink2
        default: index == 0 ? .room : .ink
        }
    }

    /// What the value and its unit wear.
    static func valueInk(_ row: LevelRow) -> ElementInk {
        switch row.state {
        case .done: .done
        case .late: .late
        case .best: .best
        case .planned: .planned
        case .none: .ink
        }
    }

    static func draw(_ request: RenderRequest, rows: [LevelRow]) -> ElementRender {
        var render = ElementRender()
        let step = Self.sizeSteps[min(request.variant.size, Self.sizeSteps.count - 1)] / RankedLayout.openSize
        let shown = RankedLayout.shown(rows, moreID: "more")
        let layouts = RankedLayout.rows(count: shown.count, in: PageFrames.block, scale: request.typeScale, step: step,
                                        dropSubs: request.variant.density > 0)
        render.lost = rows.count - shown.count
        for (index, row) in shown.enumerated() {
            let layout = layouts[index]
            let ink = ink(row, index: index)
            let unitWidth = row.unit.isEmpty ? 0 : DoorText.width(row.unit, size: layout.unitSize, bold: false) + 3
            let valueWidth = row.value.isEmpty ? 0
                : DoorText.width(row.value, size: layout.valueSize, bold: false) + unitWidth
            let room = layout.rect.width - valueWidth - (valueWidth > 0 ? RankedLayout.gap : 0)
            let titleWidth = DoorText.width(row.title, size: layout.titleSize, bold: false)
            let titleHeight = layout.titleSize * 1.25
            let subHeight = layout.showsSub && !row.more.isEmpty ? layout.subSize * 1.3 : 0
            let top = layout.rect.minY + (layout.rect.height - titleHeight - subHeight) / 2
            render.runs.append(ElementRun(text: row.title,
                                          rect: CGRect(x: layout.rect.minX, y: top, width: min(titleWidth, room),
                                                       height: titleHeight),
                                          size: layout.titleSize, ink: ink, isTarget: true))
            if titleWidth > room {
                render.clipped = true
            }
            if subHeight > 0 {
                render.runs.append(ElementRun(text: row.more,
                                              rect: CGRect(x: layout.rect.minX, y: top + titleHeight,
                                                           width: min(DoorText.width(row.more, size: layout.subSize,
                                                                                     bold: false), room),
                                                           height: subHeight),
                                              size: layout.subSize, ink: .ink2))
            }
            if valueWidth > 0 {
                let valueTop = top + (titleHeight - layout.valueSize * 1.25) / 2
                let valueOnly = valueWidth - unitWidth
                render.runs.append(ElementRun(text: row.value,
                                              rect: CGRect(x: layout.rect.maxX - valueWidth, y: valueTop,
                                                           width: valueOnly, height: layout.valueSize * 1.25),
                                              size: layout.valueSize, ink: Self.valueInk(row)))
                if unitWidth > 0 {
                    render.runs.append(ElementRun(text: row.unit,
                                                  rect: CGRect(x: layout.rect.maxX - unitWidth + 3, y: valueTop,
                                                               width: unitWidth - 3, height: layout.valueSize * 1.25),
                                                  size: layout.unitSize, ink: Self.valueInk(row), isUnit: true))
                }
            }
            render.targets.append(layout.rect)
            render.shown.append(row.title)
        }
        return render
    }
}

// MARK: - The item page (level 2)

/// The item page: Facts over a Body drawn by the item's kind. One element per kind, so the suite proves each.
struct ItemPageElement: TesseraElement {
    enum Sample {
        case sets, siblings, hours, steps, checks, text, week, grown, ledger
    }

    var sample: Sample

    static var sets: Self {
        Self(sample: .sets)
    }

    static var siblings: Self {
        Self(sample: .siblings)
    }

    static var hours: Self {
        Self(sample: .hours)
    }

    static var steps: Self {
        Self(sample: .steps)
    }

    static var checks: Self {
        Self(sample: .checks)
    }

    static var text: Self {
        Self(sample: .text)
    }

    static var week: Self {
        Self(sample: .week)
    }

    static var grown: Self {
        Self(sample: .grown)
    }

    static var ledger: Self {
        Self(sample: .ledger)
    }

    static let ledgerBody = LedgerBody(rows: [
        .init(id: "1", date: "Oct 24", what: "Groceries", amount: "38"),
        .init(id: "2", date: "Oct 22", what: "Lunch", amount: "12"),
    ], line: "The newest 5 of 12 this month")

    static let weekBody = WeekBody(days: [
        .init(name: "Mon", word: "tended"), .init(name: "Tue"), .init(name: "Wed", word: "tended"),
        .init(name: "Thu"), .init(name: "Fri"), .init(name: "Sat", word: "today", isToday: true),
        .init(name: "Sun"),
    ], facts: [.init(label: "Last time", words: "Yesterday, 6:10 pm"), .init(label: "Usually", words: "Around 6 pm")],
    line: "Rain from 7 tonight, go before 6:30")

    static let grownBody = GrownBody(blades: [
        .init(minute: 1060, words: "Monday, 9:40 pm"), .init(minute: 1065, words: "Tuesday, 9:45 pm"),
        .init(minute: 1050, words: "Wednesday, 9:30 pm"), .init(minute: 940, words: "Thursday, 7:40 pm"),
        .init(minute: 1060, words: "Friday, 9:40 pm", isToday: true),
    ], before: [1035, 1040, 1030, 1036], facts: [
        .init(label: "Usually", words: "9:30 to 9:45 pm"),
        .init(label: "After", words: "Journal, 4 of its last 5 times", isBefore: true),
        .init(label: "In all", words: "24 days, a shrub"),
    ])

    static let checksBody = ChecksBody(lines: [
        .init(id: UUID(), text: "Passport", done: true), .init(id: UUID(), text: "Charger", done: false),
        .init(id: UUID(), text: "Jacket", done: false),
    ])

    static let textBody = TextBody(text: "Ask the office about the dishwasher.\nRenew the parking spot.")

    static let stepsBody = StepsBody(steps: ["Warm the tortillas.", "Char the beans.", "Slice the lime.", "Serve."])

    static let hoursBody = HoursBody(
        lines: [
            HoursLine(id: "h6", time: "6 PM", word: "Cloudy", temp: "62", unit: "\u{00B0}"),
            HoursLine(id: "h7", time: "7 PM", word: "Rain starts", temp: "60", unit: "\u{00B0}", isOpen: true),
            HoursLine(id: "h8", time: "8 PM", word: "Rain", temp: "58", unit: "\u{00B0}"),
            HoursLine(id: "h9", time: "9 PM", word: "Easing", temp: "57", unit: "\u{00B0}"),
        ],
        advice: "Wet, take a coat"
    )

    static let setsBody = SetsBody(
        lines: [
            SetLine(id: "w1", label: "Warm-up", weight: "40", unit: "kg", reps: "8", state: .done),
            SetLine(id: "w2", label: "Warm-up", weight: "60", unit: "kg", reps: "5", state: .done),
            SetLine(id: "s1", label: "Set 1", weight: "80", unit: "kg", reps: "5", state: .done),
            SetLine(id: "s2", label: "Set 2", weight: "80", unit: "kg", reps: "5", state: .next),
            SetLine(id: "s3", label: "Set 3", weight: "80", unit: "kg", reps: "5", state: .todo),
            SetLine(id: "s4", label: "Set 4", weight: "80", unit: "kg", reps: "5", state: .todo),
        ],
        lastTime: "80 kg \u{00D7} 5, 5, 5, 4"
    )

    static let siblingsBody = SiblingsBody(rows: Array(RankedPageElement.sample.prefix(7)), current: "c")

    static let facts = [
        ItemFact(number: "80", unit: "kg", label: "Today"),
        ItemFact(number: "100", unit: "kg", label: "Best"),
        ItemFact(number: "112", unit: "kg", label: "Est. 1 rep"),
    ]

    var body: ItemBody {
        switch sample {
        case .sets: .sets(Self.setsBody)
        case .siblings: .siblings(Self.siblingsBody)
        case .hours: .hours(Self.hoursBody)
        case .steps: .steps(Self.stepsBody)
        case .checks: .checks(Self.checksBody)
        case .text: .text(Self.textBody)
        case .week: .week(Self.weekBody)
        case .grown: .grown(Self.grownBody)
        case .ledger: .ledger(Self.ledgerBody)
        }
    }

    var spec: ElementSpec {
        var answers = inheritedAnswers()
        let itemBody = body
        let kind = itemBody.name
        answers[.identity] = .says("Item page (\(kind)), a BodyElement at level 2: Facts over Body")
        answers[.frame] = .says("Facts 24,412 354 x 64 (columns 1.2 : 1 : 1), Body 24,484 354 x 292")
        answers[.shape] = .says("few: three facts over the kind's body")
        answers[.touch] = .says(kind == "siblings" ? "tap a row opens it; across on the Item title goes to the next item"
            : kind == "steps" ? "tap a step makes it current; across on the Item title goes to the next item"
            : kind == "grown" ? "slide over the grass names a day; across on the Item title goes to the next item"
            : kind == "checks" ? "tap a line checks it; across on the Item title goes to the next item"
            : "none of its own; across on the Item title goes to the next item")
        answers[.moves] = .says("replace: facts and body leave softly and settle from the top, 0.38 s")
        answers[.look] = .says("number Outfit Light 28 pt, the first in the room colour, unit at half size; label 10.5 pt "
            + "tracked caps in slate; \(kind) body in its own block")
        answers[.privacy] = .says("a private item is only its label; no value reaches Facts or Body")
        return ElementSpec(
            name: "Item page (\(kind))",
            kind: .body,
            place: .page,
            shape: .few,
            frames: [2: PageFrames.block],
            levels: [2],
            neighbours: [2: PageFrames.neighbours],
            forms: [ElementFormSpec(name: kind, sizeSteps: [1], sizeFloor: 1)],
            moves: [ElementMove(name: "replace", milliseconds: 600)],
            answers: answers,
            render: { Self.draw($0, body: itemBody) },
            meaning: { _ in Self.meaning(itemBody) },
            landing: { Self.draw($0, body: itemBody) },
            unseen: unchanged
        )
    }

    static func meaning(_ body: ItemBody) -> ElementMeaning {
        ElementMeaning(
            place: .page,
            items: facts.map { ElementItem(kind: "fact", name: $0.label) },
            focus: 0,
            calls: body.name == "siblings"
                ? [ElementCall("openItem", .shell, phrases: ["open"], inputs: [CallInput("item", from: .referent)],
                               reaction: .navigate)]
                : []
        )
    }

    static func draw(_ request: RenderRequest, body: ItemBody) -> ElementRender {
        var render = ElementRender()
        let block = PageFrames.block
        let factsFrame = ItemPageLayout.factsFrame(in: block)
        for (index, column) in ItemPageLayout.columns(in: factsFrame).enumerated() {
            let fact = facts[index]
            let number = ItemPageLayout.numberSize * request.typeScale
            let numberWidth = DoorText.width(fact.number, size: number, bold: false)
            let unitSize = max(10, number / 2)
            let unitWidth = fact.unit.isEmpty ? 0 : DoorText.width(fact.unit, size: unitSize, bold: false) + 3
            let numberRect = ItemPageLayout.numberRect(in: column, scale: request.typeScale)
            if numberWidth + unitWidth > numberRect.width {
                render.clipped = true
            }
            render.runs.append(ElementRun(text: fact.number,
                                          rect: CGRect(x: numberRect.minX, y: numberRect.minY, width: numberWidth,
                                                       height: numberRect.height),
                                          size: number, ink: index == 0 ? .room : .ink))
            if unitWidth > 0 {
                render.runs.append(ElementRun(text: fact.unit,
                                              rect: CGRect(x: numberRect.minX + numberWidth + 3, y: numberRect.minY,
                                                           width: unitWidth - 3, height: numberRect.height),
                                              size: unitSize, ink: .ink, isUnit: true))
            }
            render.runs.append(ElementRun(text: fact.label.uppercased(),
                                          rect: ItemPageLayout.labelRect(in: column, scale: request.typeScale),
                                          size: ItemPageLayout.labelSize, ink: .planned, isUnit: true))
            render.shown.append(fact.label)
        }
        let bodyRender = body.render(in: ItemPageLayout.bodyFrame(in: block), scale: request.typeScale)
        render.runs += bodyRender.runs
        render.targets += bodyRender.targets
        render.shown += bodyRender.shown
        render.lost += bodyRender.lost
        render.clipped = render.clipped || bodyRender.clipped
        return render
    }
}
