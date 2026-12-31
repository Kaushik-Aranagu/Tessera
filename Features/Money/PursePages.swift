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
    }

    /// A kind's page: "Food" over "October so far", three facts and its newest spends.
    struct Kind: Equatable {
        var name: String
        var line: String
        var page: ItemPageData
    }

    nonisolated static func caption(_ door: String) -> String {
        switch door {
        case "this month": PurseLineFacts.hint
        case "kinds": "Open a kind to see its days"
        case "saving": "What you have put by"
        case "investing": "What your money is in"
        case "debts": "What you owe, and when it's due"
        default: "Make one with Tess"
        }
    }

    static func kindPages(model: AppModel, now: Date, accent: Color,
                          calendar: Calendar = .current) -> [String: Kind]
    {
        let plan = MoneyPlan(store: model.store, classes: model.classes, now: now, calendar: calendar)
        let currency = plan.mainCurrency()
        let month = SpendLedger(store: model.store, classes: model.classes)
            .entries(inMonthOf: now, calendar: calendar)
            .filter { ($0.currency ?? "USD") == currency && !ObjectPrivacy.isPrivateWord($0.category, in: model.store) }
        let last = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        let left = max(0, last - calendar.component(.day, from: now))
        let kinds = Dictionary(grouping: month) { $0.category.trimmingCharacters(in: .whitespacesAndNewlines) }
        return Dictionary(uniqueKeysWithValues: kinds.filter { !$0.key.isEmpty && !MoneyWall.looksLikeAmount($0.key) }
            .map { kind, entries in
                ("kind:\(kind)", kindPage(kind, entries: entries, currency: currency,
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

    static func load(model: AppModel, now: Date, calendar: Calendar = .current) -> [String: Door] {
        let plan = MoneyPlan(store: model.store, classes: model.classes, now: now, calendar: calendar)
        let ledger = SpendLedger(store: model.store, classes: model.classes)
        let currency = plan.mainCurrency()
        let month = ledger.entries(inMonthOf: now, calendar: calendar)
        let before = calendar.date(byAdding: .month, value: -1, to: now)
            .map { ledger.entries(inMonthOf: $0, calendar: calendar) } ?? []
        let isWalled: (String) -> Bool = { ObjectPrivacy.isPrivateWord($0, in: model.store) }
        return [
            "this month": thisMonth(plan: plan, month: month, before: before, currency: currency, now: now,
                                    calendar: calendar),
            "kinds": kinds(month, currency: currency, now: now, calendar: calendar, isWalled: isWalled),
            "saving": saving(plan.savings(), now: now, calendar: calendar),
            "investing": Door(line: "Nothing here yet", rows: []),
            "debts": debts(plan.debts(), calendar: calendar),
            "mine": mine(plan.indices()),
        ]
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
        for due in plan.nextDrops().prefix(2) {
            let day = dueWords(due.due, now: now, calendar: calendar)
            var row = money(id: due.id.uuidString, due.isPrivate ? "Private bill" : due.name, due.amount,
                            sub: "On \(day)", state: .planned)
            if due.isPrivate {
                row.value = ""
                row.about = false
                row.isPrivate = true
            }
            rows.append(row)
        }
        if rows.isEmpty {
            // Spends with no income, last month or bills are still something to show.
            let count = month.filter { ($0.currency ?? "USD") == currency }.count
            if count > 0 {
                rows.append(money(id: "spent", "Spent", spent, sub: count == 1 ? "1 spend" : "\(count) spends"))
            } else {
                line = "Nothing here yet"
            }
        }
        return Door(line: line, rows: rows)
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
                      isWalled: (String) -> Bool) -> Door
    {
        let mine = month.filter { ($0.currency ?? "USD") == currency }
        let open = mine.filter { !isWalled($0.category) }
        let groups = Dictionary(grouping: open) { $0.category.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.key.isEmpty && !MoneyWall.looksLikeAmount($0.key) }
        var rows = groups
            .sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }
            .map { kind, entries in
                money(id: "kind:\(kind)", kind.capitalized, total(entries, currency: currency),
                      sub: entries.count == 1 ? "1 spend" : "\(entries.count) spends")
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
        let line = pools.isEmpty ? "Nothing here yet"
            : !goals.isEmpty && goals.allSatisfy(\.self) ? "On plan" : "About \(whole(total)) put away"
        return Door(line: line, rows: rows)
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
        let line = debts.isEmpty ? "Nothing here yet"
            : paces.contains(.behind) ? "Behind schedule"
            : !paces.isEmpty && paces.allSatisfy { $0 == .ahead } ? "Ahead of schedule" : "On schedule"
        return Door(line: line, rows: rows)
    }

    static func mine(_ indices: [MoneyPlan.Index]) -> Door {
        let rows = indices.map { index in
            figure(id: index.id.uuidString, index.name, index.month, sub: "A month", isPrivate: index.isPrivate)
        }
        return Door(line: rows.isEmpty ? "Nothing here yet" : "\(rows.count) you made", rows: rows)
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

    private static func monthName(_ date: Date, calendar: Calendar) -> String {
        calendar.monthSymbols[calendar.component(.month, from: date) - 1]
    }

    private static func shortDate(_ date: Date, calendar: Calendar) -> String {
        "\(monthName(date, calendar: calendar).prefix(3)) \(calendar.component(.day, from: date))"
    }

    private static func dueWords(_ due: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: due).day ?? 0
        return days < 7 ? calendar.weekdaySymbols[calendar.component(.weekday, from: due) - 1]
            : shortDate(due, calendar: calendar)
    }
}
