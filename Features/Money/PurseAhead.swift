import SwiftUI
import TesseraCore

/// The landing's words from what is ahead (December 30 round): the line under the title says what goes out or comes in
/// next and when, the widget says what he wouldn't have looked for, and each door says what is behind it. Each fact has
/// one place. Figures are whole and said as "about"; a walled bill gives its label and no figure.
@MainActor
struct PurseAhead {
    let plan: MoneyPlan
    var calendar: Calendar {
        plan.calendar
    }

    /// What comes first: a bill past its day and not marked paid, else the nearer of the next bill and the next pay.
    enum Next: Equatable {
        case late(MoneyPlan.Due)
        case bill(MoneyPlan.Due)
        case pay(MoneyPlan.Pay)
    }

    func next() -> Next? {
        if let late = plan.late().first {
            return .late(late)
        }
        let bill = plan.nextDrops().first
        let pay = plan.nextPay().flatMap { $0.day >= calendar.startOfDay(for: plan.now) ? $0 : nil }
        switch (bill, pay) {
        case let (bill?, pay?): return bill.due <= pay.day ? .bill(bill) : .pay(pay)
        case let (bill?, nil): return .bill(bill)
        case let (nil, pay?): return .pay(pay)
        case (nil, nil): return nil
        }
    }

    // MARK: Under the title

    /// Two short lines for the month, the year or everything since he began.
    func needs(window: Int, wall: MoneyWall) -> [String] {
        switch window {
        case 1:
            let year = calendar.component(.year, from: plan.now)
            return stretch(plan.months(12).filter { calendar.component(.year, from: $0.month) == year })
        case 2:
            return since(plan.months(60))
        default:
            switch next() {
            case let .late(due): 
                return [due.isPrivate ? "Did a private bill go out?" : "Did \(due.name) go out?",
                        "It was for \(was(due.due))"]
            case let .bill(due): return ["\(due.name) goes out", when(due.due)]
            case let .pay(pay): return ["Pay comes in", when(pay.day)]
            case nil: return PurseRoomContent.Facts.needs(wall)
            }
        }
    }

    /// "About 31,400 out", "About 2,600 a month": full months only, so a month just begun doesn't pull it down.
    private func stretch(_ months: [MoneyPlan.MonthTotal]) -> [String] {
        let total = months.reduce(Decimal(0)) { $0 + $1.spent }
        guard total > 0 else { return ["Nothing out yet", "Log a spend to start"] }
        let full = months.filter { !$0.isNow }
        let usual = full.reduce(Decimal(0)) { $0 + $1.spent } / Decimal(max(full.count, 1))
        return ["About \(PursePages.whole(total)) out",
                full.isEmpty ? "All of it this month" : "About \(PursePages.whole(usual)) a month"]
    }

    private func since(_ months: [MoneyPlan.MonthTotal]) -> [String] {
        guard let most = months.max(by: { $0.spent < $1.spent }), most.spent > 0 else {
            return ["Nothing out yet", "Log a spend to start"]
        }
        let count = months.count
        return [count == 1 ? "1 month" : "\(count) months", "Most went out in \(PursePages.monthName(most.month, calendar: calendar))"]
    }

    // MARK: The widget

    func widget() -> [WidgetItem] {
        var items: [WidgetItem] = []
        if let until = plan.untilPay() {
            // A figure only when it falls short: an exact "left to spend" invites spending it.
            if until.left < 0 {
                items.append(WidgetItem(id: "untilpay", header: "Before your next pay",
                                        big: "About \(PursePages.whole(until.left)) short",
                                        middle: "It comes \(Self.on(when(until.pay.day)))",
                                        small: "Bills and usual spending",
                                        bigColor: Color(light: 0x34506F, dark: 0xA7BCD6), strikeable: false,
                                        smallShort: "With your bills"))
            } else if !until.bills.isEmpty {
                items.append(WidgetItem(id: "untilpay", header: "Before your next pay", big: "Covered",
                                        middle: "Every bill until \(Self.day(when(until.pay.day)))",
                                        small: "If spending stays as usual",
                                        strikeable: false, smallShort: "At usual spending"))
            }
        }
        if let change = plan.priceChanges().first(where: { !$0.isPrivate }) {
            let up = change.latest > change.before
            items.append(WidgetItem(id: change.id.uuidString, header: up ? "Costs more now" : "Costs less now",
                                    big: change.name,
                                    middle: "\(PursePages.whole(change.before)) before, \(PursePages.whole(change.latest)) now",
                                    small: "The last two times", strikeable: false))
        }
        if let found = plan.repeating().first {
            items.append(WidgetItem(id: PursePages.id(of: found), header: "Comes every month", big: found.name,
                                    middle: "About \(PursePages.whole(found.amount)) each time",
                                    small: "Not one of your bills yet", strikeable: false, smallShort: "Not a bill yet"))
        }
        let week = plan.week()
        if week.count > 0 {
            items.append(WidgetItem(id: "week", header: "This week", big: PursePages.whole(week.spent),
                                    bigIsNumber: true,
                                    middle: week.top.map { "\($0.capitalized) took the most" }
                                        ?? (week.count == 1 ? "1 spend" : "\(week.count) spends"),
                                    small: "Since Monday",
                                    bigColor: LandingAccent.money, strikeable: false, isAbout: true))
        }
        return items.isEmpty ? [Self.trySaying(hasLine: plan.line() != nil)] : items
    }

    /// Nothing yet: words he can say or type.
    static func trySaying(hasLine: Bool) -> WidgetItem {
        hasLine
            ? WidgetItem(id: "try", header: "Try saying", big: "Rent 1450 the 1st", middle: "Tess writes it down",
                         small: "Tap to type it", strikeable: false)
            : WidgetItem(id: "try", header: "Try saying", big: "Got paid 2150", middle: "Tess writes it down",
                         small: "Tap to type it", strikeable: false)
    }

    // MARK: Coming back

    /// The one small thing after days away: a bill that can't wait, else a minute's logging. Nil in a Purse he never
    /// used.
    func back() -> RoomBack? {
        let soon = calendar.date(byAdding: .day, value: 3, to: calendar.startOfDay(for: plan.now)) ?? plan.now
        if let due = plan.bills().first, due.due < soon {
            let gone = due.due < calendar.startOfDay(for: plan.now)
            return RoomBack(id: due.id.uuidString, header: gone ? "Did it go out?" : "Goes out soon", big: due.name,
                            middle: gone ? "It was for \(was(due.due))" : when(due.due),
                            small: due.isPrivate ? "Comes every month" : "About \(PursePages.whole(due.amount)) a month",
                            step: plan.isEarly(due)
                                ? ShellStep(id: "paid:\(due.id.uuidString)", verb: "Pay", object: "\(due.name) early")
                                : ShellStep(id: "paid:\(due.id.uuidString)", verb: "Paid", object: due.name))
        }
        let months = plan.months(12)
        guard months.contains(where: { $0.spent > 0 || $0.moneyIn > 0 }) else { return nil }
        return RoomBack(id: "try", header: "When you're ready", big: "Your last buy", middle: "One minute",
                        small: "A price and a word is enough",
                        step: ShellStep(id: "log", verb: "Log", object: "it"))
    }

    // MARK: The doors

    /// What is behind each door right now: up to three names, or how to fill it.
    func summary(_ door: String, kinds: [String]) -> (label: String?, lines: [String]) {
        switch door {
        case "this month":
            guard let pay = plan.nextPay() else { return ("This month", ["What goes out", "How it compares"]) }
            return ("Next pay", [when(pay.day)])
        case "bills":
            let all = plan.bills()
            guard !all.isEmpty else { return ("Try saying", ["Rent 1450 on the 1st"]) }
            // The next four weeks: shorter than any month, so one he pays leaves the count and its next date can't
            // bring it back. All of them count, or paying the one under the title would add another here.
            let end = calendar.date(byAdding: .day, value: 28, to: calendar.startOfDay(for: plan.now)) ?? plan.now
            let soon = all.filter { $0.due < end }
            guard !soon.isEmpty else { return (nil, ["Nothing to pay soon"]) }
            // The one under the title is said there; the names start after it.
            let others = soon.filter { $0.id != titled }
            guard !others.isEmpty else { return (nil, ["Nothing else to pay"]) }
            return ("\(soon.count) to pay", others.prefix(3).map(\.name))
        case "kinds":
            return kinds.isEmpty ? ("Try saying", ["12.40 lunch"]) : ("Most often", Array(kinds.prefix(3)))
        case "saving":
            let pools = plan.savings()
            return pools.isEmpty ? ("Try saying", ["Save 900 for a bike"]) : ("Put by for", pools.prefix(3).map(\.name))
        case "debts":
            let debts = plan.debts().filter { $0.balance > 0 }
            return debts.isEmpty ? ("Try saying", ["I owe Sam 40"]) : ("Still owed", debts.prefix(3).map(\.name))
        default:
            let mine = plan.indices()
            return mine.isEmpty ? ("Try saying", ["Track coffee"]) : ("You follow", mine.prefix(3).map(\.name))
        }
    }

    // MARK: Words

    /// "Today", "Tomorrow", "On Thursday", "On Jan 28"; pay that is a day or two behind is "Any day now".
    func when(_ date: Date) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: plan.now),
                                           to: calendar.startOfDay(for: date)).day ?? 0
        return days < 0 ? "Any day now" : days == 0 ? "Today" : days == 1 ? "Tomorrow"
            : "On \(PursePages.dueWords(date, now: plan.now, calendar: calendar))"
    }

    /// The bill the line under the title names.
    private var titled: UUID? {
        switch next() {
        case let .late(due), let .bill(due): due.id
        case .pay, nil: nil
        }
    }

    /// A day gone by: "Friday" within the week, else "Dec 3".
    func was(_ date: Date) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: plan.now)).day ?? 0
        return days == 1 ? "yesterday"
            : days < 7 ? calendar.weekdaySymbols[calendar.component(.weekday, from: date) - 1]
            : PursePages.shortDate(date, calendar: calendar)
    }

    private static func on(_ words: String) -> String {
        words.prefix(1).lowercased() + words.dropFirst()
    }

    /// "Thursday" or "tomorrow", for the middle of a line.
    private static func day(_ words: String) -> String {
        words.hasPrefix("On ") ? String(words.dropFirst(3)) : words == "Any day now" ? "now" : words.lowercased()
    }
}
