import SwiftUI
import TesseraCore

/// The Purse's level 1 pages (sheet 284, Purse checklist): each door's rows and the line under its title. Amounts show
/// inside the Purse only, always whole and said as "about"; a walled row says nothing but its label and no figure.
/// One currency at a time, never added together.
@MainActor
enum PursePages {
    struct Door: Equatable {
        var line: String
        var rows: [LevelRow]
        /// The row that is open first, where that isn't the first one still to do.
        var opensOn: String?
    }

    /// A kind's page: "Food" over "October so far", three facts and its newest spends.
    struct Kind: Equatable {
        var name: String
        var line: String
        var page: ItemPageData
        /// The foot of its page; empty for a kind, which logs a spend.
        var steps: [ShellStep] = []
    }

    nonisolated static func caption(_ door: String) -> String {
        switch door {
        case "this month": PurseLineFacts.hint
        case "kinds": "Open a kind to see its days"
        case "saving": "What you have put by"
        case "bills": "Open one to say it's paid"
        case "debts": "What you owe, and when it's due"
        default: "What you chose to follow"
        }
    }

    /// The hint on one row's own page.
    nonisolated static func caption(item id: String) -> String {
        id.hasPrefix(kindPrefix) ? "Its newest spends this month"
            : id.hasPrefix("repeat:") ? "Not one of your bills yet"
            : "What it costs, and when it went out"
    }

    static func kindPages(plan: MoneyPlan, accent: Color) -> [String: Kind] {
        let now = plan.now, calendar = plan.calendar
        let currency = plan.mainCurrency()
        let month = SpendLedger(store: plan.store, classes: plan.classes)
            .entries(inMonthOf: now, calendar: calendar)
            .filter { ($0.currency ?? "USD") == currency && !ObjectPrivacy.isPrivateWord($0.category, in: plan.store) }
        let last = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        let left = max(0, last - calendar.component(.day, from: now))
        let kinds = Dictionary(grouping: month) { $0.category.trimmingCharacters(in: .whitespacesAndNewlines) }
        return Dictionary(uniqueKeysWithValues: kinds.filter { !$0.key.isEmpty && !MoneyWall.looksLikeAmount($0.key) }
            .map { kind, entries in
                (kindPrefix + kind, kindPage(kind, entries: entries, currency: currency,
                                          usual: plan.usual(kind: kind, currency: currency), daysLeft: left,
                                          now: now, accent: accent, calendar: calendar))
            })
    }

    static func kindPage(_ kind: String, entries: [SpendLedger.Entry], currency: String, usual: Decimal?,
                         daysLeft: Int, now: Date, accent: Color, calendar: Calendar) -> Kind
    {
        let newest = entries.sorted { $0.spentAt > $1.spentAt }
        let rows = newest.prefix(5).map { entry in
            LedgerBody.Row(id: entry.object.id.uuidString, date: shortDate(entry.spentAt, calendar: calendar),
                           what: kind.capitalized, amount: whole(entry.amount))
        }
        let line = newest.count > rows.count ? "The newest \(rows.count) of \(newest.count) this month" : ""
        let facts = [
            ItemFact(number: whole(total(entries, currency: currency)), label: "spent", about: true),
            ItemFact(number: usual.map(whole) ?? "—", label: "usual", about: usual != nil),
            ItemFact(number: "\(daysLeft)", label: daysLeft == 1 ? "day left" : "days left"),
        ]
        return Kind(name: kind.capitalized, line: "\(monthName(now, calendar: calendar)) so far",
                    page: ItemPageData(facts: facts, body: .ledger(LedgerBody(rows: Array(rows), line: line)),
                                       accent: accent))
    }

    /// Every door with a page, in the dial's order.
    nonisolated static let doors = ["this month", "bills", "kinds", "saving", "debts", "mine"]
    /// How the id of a kind's row begins.
    nonisolated static let kindPrefix = "kind:"

    /// One door's page; nil when there is no such door.
    static func door(_ id: String, plan: MoneyPlan) -> Door? {
        let now = plan.now, calendar = plan.calendar
        let ledger = SpendLedger(store: plan.store, classes: plan.classes)
        switch id {
        case "this month":
            let before = calendar.date(byAdding: .month, value: -1, to: now)
                .map { ledger.entries(inMonthOf: $0, calendar: calendar) } ?? []
            return thisMonth(plan: plan, month: ledger.entries(inMonthOf: now, calendar: calendar), before: before,
                             currency: plan.mainCurrency(), now: now, calendar: calendar)
        case "bills": return bills(plan)
        case "kinds":
            let currency = plan.mainCurrency()
            return kinds(ledger.entries(inMonthOf: now, calendar: calendar), currency: currency, now: now,
                         calendar: calendar, isWalled: { ObjectPrivacy.isPrivateWord($0, in: plan.store) },
                         usual: { plan.usual(kind: $0, currency: currency) })
        case "saving": return saving(plan.savings(), now: now, calendar: calendar)
        case "debts": return debts(plan.debts(), calendar: calendar)
        case "mine": return mine(plan.indices())
        default: return nil
        }
    }

    // MARK: Doors

    static func thisMonth(plan: MoneyPlan, month: [SpendLedger.Entry], before: [SpendLedger.Entry], currency: String,
                          now: Date, calendar: Calendar) -> Door
    {
        var rows: [LevelRow] = []
        var line: String
        let spent = total(month, currency: currency)
        if let closing = plan.closing() {
            let last = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
            // With a line drawn, the piece says both figures itself: one number, one place (ruling A3).
            if plan.line() == nil {
                rows.append(money(id: "yours", "Still yours", closing.stillYours, sub: "Until the \(ordinal(last))"))
                rows.append(money(id: "closes", "Closes at", closing.closesAt, sub: "If it keeps this pace"))
            }
            line = "About \(whole(closing.stillYours)) still yours"
        } else {
            line = "About \(whole(spent)) spent so far"
        }
        if let pace = pace(month: month, before: before, currency: currency, now: now, calendar: calendar) {
            let name = monthName(calendar.date(byAdding: .month, value: -1, to: now) ?? now, calendar: calendar)
            let words = pace < 95 ? "Calmer than \(name)" : pace <= 105 ? "Close to \(name)" : "Faster than \(name)"
            rows.append(LevelRow(id: "pace", title: "Pace", value: "\(pace)", sub: words))
        }
        let late = plan.late()
        rows.insert(contentsOf: late.prefix(2).map { self.due($0, plan: plan) }, at: 0)
        if let pay = plan.nextPay() {
            let short = plan.untilPay().map { $0.left < 0 ? $0.left : 0 } ?? 0
            let day = PurseAhead(plan: plan).when(pay.day)
            rows.append(short < 0
                ? money(id: "untilpay", "Short before pay", short,
                        sub: "Pay comes \(day.prefix(1).lowercased() + day.dropFirst())")
                : money(id: "untilpay", "Pay", pay.amount, sub: day, state: .planned))
        }
        rows += plan.nextDrops().filter { due in !late.contains { $0.id == due.id } }.prefix(2)
            .map { self.due($0, plan: plan) }
        if rows.isEmpty {
            // Spends with no income, last month or bills are still something to show.
            let count = month.filter { ($0.currency ?? "USD") == currency }.count
            if count > 0 {
                rows.append(money(id: "spent", "Spent", spent, sub: count == 1 ? "1 spend" : "\(count) spends"))
            } else {
                line = "Nothing here yet"
            }
        }
        // What goes out next matters more than how the month compares; short before pay matters more still.
        let isShort = plan.untilPay().map { $0.left < 0 } == true
        let next = late.first { !$0.isPrivate }?.id
            ?? (isShort ? nil : plan.nextDrops().first { !$0.isPrivate }?.id)
        return Door(line: line, rows: rows, opensOn: next?.uuidString ?? (isShort ? "untilpay" : nil))
    }

    /// Spending so far against last month to the same day, as a plain number; nil when last month is empty by then.
    static func pace(month: [SpendLedger.Entry], before: [SpendLedger.Entry], currency: String, now: Date,
                     calendar: Calendar) -> Int?
    {
        let today = calendar.component(.day, from: now)
        let past = total(before.filter { calendar.component(.day, from: $0.spentAt) <= today }, currency: currency)
        guard past > 0 else { return nil }
        let ratio = total(month, currency: currency) / past * 100
        return Int((ratio as NSDecimalNumber).doubleValue.rounded())
    }

    static func kinds(_ month: [SpendLedger.Entry], currency: String, now: Date, calendar: Calendar,
                      isWalled: (String) -> Bool, usual: (String) -> Decimal? = { _ in nil }) -> Door
    {
        let mine = month.filter { ($0.currency ?? "USD") == currency }
        let open = mine.filter { !isWalled($0.category) }
        let groups = Dictionary(grouping: open) { $0.category.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.key.isEmpty && !MoneyWall.looksLikeAmount($0.key) }
        var rows = groups
            .sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }
            .map { kind, entries in
                let count = entries.count == 1 ? "1 spend" : "\(entries.count) spends"
                return money(id: kindPrefix + kind, kind.capitalized, total(entries, currency: currency),
                             sub: usual(kind).map { "\(count), about \(whole($0)) in a usual month" } ?? count)
            }
        if mine.count > open.count {
            rows.append(LevelRow(id: "private", title: "Private spend", isPrivate: true))
        }
        let left = month.count - mine.count
        var line = rows.isEmpty ? "Nothing here yet" : "\(monthName(now, calendar: calendar)) so far"
        if left > 0, !rows.isEmpty {
            line += ", \(left) more in another currency"
        }
        return Door(line: line, rows: rows)
    }

    /// Each bill and monthly payment once, what is owed longest first, then what comes every month and isn't one yet.
    static func bills(_ plan: MoneyPlan) -> Door {
        let all = plan.bills()
        let found = plan.repeating()
        let rows = all.map { due($0, plan: plan) } + found.map { found in
            money(id: id(of: found), found.name, found.amount, sub: "Comes every month, not a bill yet",
                  state: .planned)
        }
        let late = plan.late().count
        // What is due today and hasn't gone out yet: nothing may say all is paid while one of these stands.
        let day = TesseraDay(calendar: plan.calendar).interval(of: plan.now)
        let today = all.count { $0.due >= day.start && $0.due < day.end }
        let line = rows.isEmpty ? "Say rent 1450 on the 1st to add one"
            : late > 0 ? (late == 1 ? "Did 1 of these go out?" : "Did \(late) of these go out?")
            : today > 0 ? (today == 1 ? "1 goes out today" : "\(today) go out today")
            : all.isEmpty ? "Nothing to pay yet" : "All paid up to today"
        return Door(line: line, rows: rows)
    }

    /// A due day as a row: "On Thursday", or "Did it go out? It was for Dec 3".
    static func due(_ due: MoneyPlan.Due, plan: MoneyPlan) -> LevelRow {
        let calendar = plan.calendar
        let isLate = due.due < TesseraDay(calendar: calendar).start(of: plan.now)
        let sub = isLate ? "Did it go out? It was for \(PurseAhead(plan: plan).was(due.due))"
            : PurseAhead(plan: plan).when(due.due)
        var row = money(id: due.id.uuidString, due.name, due.amount, sub: sub, state: isLate ? .none : .planned)
        if due.isPrivate {
            row.value = ""
            row.about = false
            row.isPrivate = true
        }
        return row
    }

    nonisolated static func id(of found: MoneyPlan.Repeating) -> String {
        "repeat:\(found.id)"
    }

    /// A page for each bill, debt and repeating spend: three facts, what went to it, and the word that settles it. A
    /// walled one has none; its row opens the object itself.
    static func owedPages(plan: MoneyPlan, accent: Color) -> [String: Kind] {
        let calendar = plan.calendar
        var pages: [String: Kind] = [:]
        let debts = plan.debts()
        for due in plan.bills() where !due.isPrivate {
            let paid = plan.payments(toward: due.id)
            let debt = debts.first { $0.id == due.id }
            var facts = [ItemFact(number: whole(due.amount), label: "a month", about: true)]
            if let debt {
                facts.append(ItemFact(number: whole(debt.balance), label: "left to pay", about: debt.balance != 0))
            } else {
                facts.append(ItemFact(number: paid.first.map { whole($0.amount) } ?? "—", label: "last time",
                                      about: !paid.isEmpty))
            }
            facts.append(ItemFact(number: "\(calendar.component(.day, from: due.due))", label: "day of the month"))
            // Its day hasn't come: the word says which month it pays, so it never reads as the one just paid.
            var steps = [plan.isEarly(due)
                ? ShellStep(id: "paid", verb: "Pay", object: "\(shortDate(due.due, calendar: calendar)) early")
                : ShellStep(id: "paid", verb: "Paid", object: due.name)]
            if due.kind == .bill {
                steps.append(ShellStep(id: "stop", verb: "Stop", object: "this bill"))
            }
            steps.append(ShellStep(id: "ask", verb: "Ask", object: "Tess about \(due.name)"))
            pages[due.id.uuidString] = Kind(
                name: due.name, line: self.due(due, plan: plan).sub,
                page: ItemPageData(facts: facts, body: .ledger(ledger(paid, name: due.name, calendar: calendar)),
                                   accent: accent),
                steps: steps
            )
        }
        // A debt with no day to pay by, and one paid off, are on no list of days.
        for debt in debts where !debt.isPrivate && pages[debt.id.uuidString] == nil {
            pages[debt.id.uuidString] = undatedPage(debt, plan: plan, accent: accent)
        }
        for found in plan.repeating() {
            let facts = [ItemFact(number: whole(found.amount), label: "last time", about: true),
                         ItemFact(number: "\(found.months)", label: "months running"),
                         ItemFact(number: "\(found.day)", label: "usual day")]
            let body = LedgerBody(rows: [], line: "As a bill, it goes on the line ahead of its day")
            pages[id(of: found)] = Kind(
                name: found.name, line: "Comes every month",
                page: ItemPageData(facts: facts, body: .ledger(body), accent: accent),
                steps: [ShellStep(id: "keep", verb: "Add", object: "it as a bill"),
                        ShellStep(id: "ask", verb: "Ask", object: "Tess about \(found.name)")]
            )
        }
        return pages
    }

    /// A debt he pays when he likes: the monthly payment in one tap when he gave one, else he says how much.
    private static func undatedPage(_ debt: MoneyPlan.Debt, plan: MoneyPlan, accent: Color) -> Kind {
        let paid = plan.payments(toward: debt.id), isLeft = debt.balance > 0
        let facts = [
            ItemFact(number: debt.monthly.map(whole) ?? "—", label: "a month", about: debt.monthly != nil),
            ItemFact(number: whole(debt.balance), label: "left to pay", about: isLeft),
            ItemFact(number: paid.first.map { whole($0.amount) } ?? "—", label: "last time", about: !paid.isEmpty),
        ]
        var steps = [ShellStep(id: "ask", verb: "Ask", object: "Tess about \(debt.name)")]
        if isLeft {
            steps.insert(debt.monthly == nil ? ShellStep(id: "payment", verb: "Log", object: "a payment")
                : ShellStep(id: "paid", verb: "Paid", object: debt.name), at: 0)
        }
        return Kind(name: debt.name, line: isLeft ? "No set day" : "Paid off",
                    page: ItemPageData(facts: facts,
                                       body: .ledger(ledger(paid, name: debt.name, calendar: plan.calendar)),
                                       accent: accent),
                    steps: steps)
    }

    private static func ledger(_ paid: [MoneyPlan.Payment], name: String, calendar: Calendar) -> LedgerBody {
        let rows = paid.prefix(5).map {
            LedgerBody.Row(id: $0.id.uuidString, date: shortDate($0.at, calendar: calendar), what: name,
                           amount: whole($0.amount))
        }
        return LedgerBody(rows: Array(rows), line: rows.isEmpty ? "Nothing paid here yet" : "")
    }

    static func saving(_ pools: [MoneyPlan.Saving], now: Date, calendar: Calendar) -> Door {
        var rows: [LevelRow] = pools.map { pool in
            var sub = ""
            if let share = pool.share {
                sub = "\(Int((share * 100).rounded())) percent there"
                if let by = pool.by {
                    sub += ", for \(monthName(by, calendar: calendar))"
                }
            } else if let months = pool.monthsCovered {
                let whole = Int(months.rounded())
                sub = "\(whole) \(whole == 1 ? "month" : "months") of basics"
            }
            return figure(id: pool.id.uuidString, pool.name, pool.balance, sub: sub, isPrivate: pool.isPrivate)
        }
        if let next = pools.compactMap(\.nextMove).min() {
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: next).day ?? 0
            rows.append(LevelRow(id: "nextmove", title: "Next move", value: shortDate(next, calendar: calendar),
                                 sub: days <= 0 ? "Today" : days == 1 ? "Tomorrow" : "In \(days) days"))
        }
        let goals = pools.compactMap(\.isOnPlan)
        let total = pools.reduce(Decimal(0)) { $0 + $1.balance }
        let line = pools.isEmpty ? "Say save 900 for a bike by May"
            : !goals.isEmpty && goals.allSatisfy(\.self) ? "On plan" : "About \(whole(total)) put away"
        // The goal whose day comes first.
        let soonest = pools.filter { !$0.isPrivate && ($0.share ?? 1) < 1 && $0.by != nil }
            .min { ($0.by ?? .distantFuture) < ($1.by ?? .distantFuture) }
        return Door(line: line, rows: rows, opensOn: soonest?.id.uuidString)
    }

    static func debts(_ debts: [MoneyPlan.Debt], calendar: Calendar) -> Door {
        let rows = debts.map { debt in
            var sub = ""
            if debt.paidInFull {
                sub = "Paid in full each month"
            } else if let ends = debt.endsOn {
                sub = "Paid off by \(monthName(ends, calendar: calendar)) \(calendar.component(.year, from: ends))"
            }
            return figure(id: debt.id.uuidString, debt.name, debt.balance, sub: sub, isPrivate: debt.isPrivate)
        }
        let paces = debts.compactMap(\.pace)
        let line = debts.isEmpty ? "Say I owe 3000 on the car, 200 a month"
            : paces.contains(.behind) ? "Behind schedule"
            : !paces.isEmpty && paces.allSatisfy { $0 == .ahead } ? "Ahead of schedule" : "On schedule"
        return Door(line: line, rows: rows, opensOn: debts.first { $0.balance > 0 && !$0.isPrivate }?.id.uuidString)
    }

    static func mine(_ indices: [MoneyPlan.Index]) -> Door {
        let rows = indices.map { index in
            figure(id: index.id.uuidString, index.name, index.month,
                   sub: index.usual.map { "About \(whole($0)) in a usual month" } ?? "So far this month",
                   isPrivate: index.isPrivate)
        }
        return Door(line: rows.isEmpty ? "Say track coffee to follow it" : "\(rows.count) you made", rows: rows)
    }

    // MARK: Pieces

    /// A row that says an amount, unless it is walled.
    private static func figure(id: String, _ name: String, _ amount: Decimal, sub: String, isPrivate: Bool)
        -> LevelRow
    {
        isPrivate ? LevelRow(id: id, title: name, isPrivate: true) : money(id: id, name, amount, sub: sub)
    }

    private static func money(id: String, _ title: String, _ amount: Decimal, sub: String, state: RankState = .none)
        -> LevelRow
    {
        var row = LevelRow(id: id, title: title, value: whole(amount), sub: sub, state: state)
        // Nothing is not "about" nothing.
        row.about = amount != 0
        return row
    }

    /// A whole figure, no sign, no symbol: "2,125".
    static func whole(_ amount: Decimal) -> String {
        PurseRoomContent.Facts.figure(abs((amount as NSDecimalNumber).doubleValue))
    }

    static func total(_ entries: [SpendLedger.Entry], currency: String) -> Decimal {
        entries.filter { ($0.currency ?? "USD") == currency }.reduce(0) { $0 + $1.amount }
    }

    private static func ordinal(_ day: Int) -> String {
        let suffix = switch day {
        case 1, 21, 31: "st"
        case 2, 22: "nd"
        case 3, 23: "rd"
        default: "th"
        }
        return "\(day)\(suffix)"
    }

    static func monthName(_ date: Date, calendar: Calendar) -> String {
        calendar.monthSymbols[calendar.component(.month, from: date) - 1]
    }

    static func shortDate(_ date: Date, calendar: Calendar) -> String {
        "\(monthName(date, calendar: calendar).prefix(3)) \(calendar.component(.day, from: date))"
    }

    static func dueWords(_ due: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: due).day ?? 0
        return days < 7 ? calendar.weekdaySymbols[calendar.component(.weekday, from: due) - 1]
            : shortDate(due, calendar: calendar)
    }
}
