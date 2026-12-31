import Foundation

/// What the Purse's pages say beyond the ledger: bills and what is still owed, where the month closes, saving goals,
/// debts and his own indices (Purse checklist; sheets 279 and 284). Pure reads, for the Purse only: nothing here is
/// offered to Home, a widget, a log or a backup, and every amount is exact, for the page to round and call "about".
///
/// One currency at a time: `currency` is the month's most used unless a caller picks one, and rows in another are left
/// out and counted, never added. A walled name reads as its private label with `isPrivate` set; its amount still counts
/// in the totals, and the page leaves the figure off its row.
@MainActor
public struct MoneyPlan {
    public let store: ObjectStore
    public let classes: [SystemCatalog.Key: ClassDef]
    public let now: Date
    public let calendar: Calendar

    public init(store: ObjectStore, classes: [SystemCatalog.Key: ClassDef], now: Date, calendar: Calendar = .current) {
        self.store = store
        self.classes = classes
        self.now = now
        self.calendar = calendar
    }

    var tessera: TesseraDay {
        TesseraDay(calendar: calendar)
    }

    // MARK: Rows

    /// One row of money out, or one move between his pools (`movedInto` set).
    struct Row {
        let id: UUID
        let at: Date
        let amount: Decimal
        let currency: String
        let kind: String
        let words: String
        let pool: UUID?
        let movedInto: UUID?
        let bill: UUID?
        let billDue: Date?
        let debt: UUID?

        var isRecurring: Bool {
            bill != nil || debt != nil
        }
    }

    /// Every spend, newest last.
    func spends() -> [Row] {
        guard let spendClass = classes[.spend] else { return [] }
        if let kept = store.cache.derived.moneySpends, kept.revision == store.revision {
            return kept.rows
        }
        let rows = store.objects(of: spendClass).compactMap { spend -> Row? in
            guard !spend.isDeleted, let at = store.value("spentAt", of: spend)?.dateValue else { return nil }
            return Row(id: spend.id, at: at,
                       amount: MoneyAmount.parse(store.value("typed", of: spend)?.stringValue ?? "")?.amount ?? 0,
                       currency: PoolRules.currencyCode(store.value("currency", of: spend)?.stringValue),
                       kind: (store.value("category", of: spend)?.stringValue ?? "").lowercased(),
                       words: store.value("note", of: spend)?.stringValue ?? "",
                       pool: store.linkedObjects("pool", of: spend).first?.id, movedInto: nil,
                       bill: store.linkedObjects("bill", of: spend).first?.id,
                       billDue: store.value("billDue", of: spend)?.dateValue,
                       debt: store.linkedObjects("debt", of: spend).first?.id)
        }.sorted { $0.at < $1.at }
        store.cache.derived.moneySpends = (store.revision, rows)
        return rows
    }

    func moves() -> [Row] {
        let book = PoolBook(store: store, classes: classes)
        return book.moves().compactMap { move in
            guard let source = store.linkedObjects("fromPool", of: move).first else { return nil }
            return Row(id: move.id, at: store.value("at", of: move)?.dateValue ?? move.createdAt,
                       amount: book.figures(of: move).leaves, currency: book.currency(of: source), kind: "", words: "",
                       pool: source.id, movedInto: store.linkedObjects("toPool", of: move).first?.id, bill: nil,
                       billDue: nil, debt: nil)
        }
    }

    /// The currency the pages show: the most used by this month's and last month's spends, dollars on a tie or none.
    public func mainCurrency() -> String {
        kept(\.currency) { workOutCurrency() }
    }

    private func workOutCurrency() -> String {
        let since = tessera.month(containing: month(before: now)).start
        let counts = Dictionary(grouping: spends().filter { $0.at >= since && $0.at <= now }, by: \.currency)
            .mapValues(\.count)
        let most = counts.values.max() ?? 0
        let top = counts.filter { $0.value == most }.keys.sorted()
        return top.contains("USD") ? "USD" : top.first ?? "USD"
    }

    // MARK: Bills

    /// One due day of a bill or a debt's monthly payment.
    public struct Due: Equatable, Sendable, Identifiable {
        public enum Kind: Sendable {
            case bill, debt
        }

        /// The bill's or debt's id (once per month in one list).
        public let id: UUID
        public let kind: Kind
        public let name: String
        public let isPrivate: Bool
        public let amount: Decimal
        public let currency: String
        /// The start of the day it is due.
        public let due: Date
        public let isPaid: Bool
    }

    /// Everything due in a month, by day: each live bill and each debt with a monthly payment. A bill is paid when a
    /// spend was marked as paying that due day, or when he logged a spend that month in the bill's own words ("rent").
    public func dues(monthOf date: Date) -> [Due] {
        let month = tessera.month(containing: date)
        return kept(\.dues, for: month.start) { workOutDues(in: month) }
    }

    private func workOutDues(in month: DateInterval) -> [Due] {
        let rows = spends()
        let inMonth = rows.filter { $0.at >= month.start && $0.at < month.end }
        var found: [Due] = []
        for bill in live(.bill) {
            guard let due = dueDay(of: bill, in: month) else { continue }
            if let starts = store.value("startsAt", of: bill)?.dateValue, due < tessera.start(of: starts) {
                continue
            }
            if let ended = store.value("endedAt", of: bill)?.dateValue, due >= tessera.start(of: ended) {
                continue
            }
            let currency = code(of: bill)
            let marked = rows.contains { row in
                row.bill == bill.id && (row.billDue ?? row.at) >= month.start && (row.billDue ?? row.at) < month.end
            }
            let isPaid = marked || inMonth.contains { Self.sameWords($0, bill.title, currency) }
            found.append(Due(id: bill.id, kind: .bill, name: shown(bill, ObjectPrivacy.billLabel),
                             isPrivate: isWalled(bill), amount: decimal("amountTyped", of: bill), currency: currency,
                             due: due, isPaid: isPaid))
        }
        for debt in live(.debt) {
            let monthly = decimal("monthlyTyped", of: debt)
            // A payment is for the due day it was marked with (paid early, that is a later month), else for its month.
            let isPaid = rows.contains { row in
                row.debt == debt.id && (row.billDue ?? row.at) >= month.start && (row.billDue ?? row.at) < month.end
            }
            guard monthly > 0, balance(ofDebt: debt, rows: rows) > 0 || isPaid,
                  let due = dueDay(of: debt, in: month),
                  due >= tessera.start(of: store.value("startedAt", of: debt)?.dateValue ?? .distantPast)
            else { continue }
            found.append(Due(id: debt.id, kind: .debt, name: shown(debt, ObjectPrivacy.debtLabel),
                             isPrivate: isWalled(debt), amount: monthly, currency: code(of: debt), due: due,
                             isPaid: isPaid))
        }
        return found.sorted { ($0.due, $0.name) < ($1.due, $1.name) }
    }

    /// The next things to go out, soonest first: due today or later, this month and next, not paid.
    public func nextDrops() -> [Due] {
        let today = tessera.start(of: now)
        return (dues(monthOf: now) + dues(monthOf: month(after: now))).filter { !$0.isPaid && $0.due >= today }
    }

    // MARK: The month

    /// Where the month stands and where it closes. Bills come out on their days; only everyday spending is paced, and pay
    /// that comes like clockwork is counted on.
    public struct Closing: Equatable, Sendable {
        public let currency: String
        /// In minus out so far.
        public let stillYours: Decimal
        /// Everything out so far, bills included.
        public let spent: Decimal
        /// What is due this month and not paid yet, with last month's still owing (the chart's bills floor).
        public let billsLeft: Decimal
        /// Regular pay still to come this month (`pays`), counted in the forecast on its days.
        public let payAhead: Decimal
        /// Everyday spending a day, bills and debts apart.
        public let dailyPace: Decimal
        public let closesAt: Decimal
        /// From today to the month's last day: the dashed line, dropping on each due day. It starts at `stillYours`
        /// (on the last day itself, less what is still owed) and its end is always `closesAt`.
        public let forecast: [Decimal]
        /// This month's spends in another currency.
        public let leftOut: Int
    }

    /// Nil until money in is logged this month: with none, what is still his isn't known.
    public func closing(currency picked: String? = nil) -> Closing? {
        let currency = picked ?? mainCurrency()
        return kept(\.closing, for: currency) { workOutClosing(currency) }
    }

    private func workOutClosing(_ currency: String) -> Closing? {
        let month = tessera.month(containing: now)
        let income = moneyIn(from: month.start, to: now, currency: currency)
        guard income > 0 else { return nil }
        let rows = spends().filter { $0.at >= month.start && $0.at <= now }
        let mine = rows.filter { $0.currency == currency }
        let spent = mine.reduce(Decimal(0)) { $0 + $1.amount }
        let bills = live(.bill).filter { code(of: $0) == currency }.map(\.title)
        let everyday = mine.filter { row in
            !row.isRecurring && !bills.contains { Self.sameWords(row, $0, currency) }
        }.reduce(Decimal(0)) { $0 + $1.amount }
        let today = calendar.component(.day, from: tessera.day(of: now))
        let days = calendar.range(of: .day, in: .month, for: tessera.day(of: now))?.count ?? today
        let pace = everyday / Decimal(today)
        let owed = owing().filter { !$0.isPaid && $0.currency == currency }
        let ahead = pays(until: month.end, currency: currency)
        let stillYours = income - spent
        var end = stillYours
        var forecast: [Decimal] = []
        for day in today ... max(days, today) {
            let drops = owed.filter { dropDay(of: $0, today: today, days: days) == day }
                .reduce(Decimal(0)) { $0 + $1.amount }
            let comes = ahead.filter { payDay(of: $0, today: today, days: days) == day }
                .reduce(Decimal(0)) { $0 + $1.amount }
            end += comes - drops - (day == today ? 0 : pace)
            forecast.append(end)
        }
        let billsLeft = owed.reduce(Decimal(0)) { $0 + $1.amount }
        return Closing(currency: currency, stillYours: stillYours, spent: spent, billsLeft: billsLeft,
                       payAhead: ahead.reduce(Decimal(0)) { $0 + $1.amount }, dailyPace: pace, closesAt: end, forecast: forecast, leftOut: rows.count - mine.count)
    }

    /// The day of the month something owed comes off the line: its due day. One due today or gone by unpaid still has
    /// to go out, so it drops tomorrow, or today when the month ends today.
    func dropDay(of due: Due, today: Int, days: Int) -> Int {
        let day = due.due < tessera.start(of: now) ? today : calendar.component(.day, from: due.due)
        return min(max(day, today + 1), max(days, today))
    }

    /// The day of the month a pay lands on the line: its own, or tomorrow when it is expected and not logged yet.
    func payDay(of pay: Pay, today: Int, days: Int) -> Int {
        let day = pay.day < tessera.start(of: now) ? today : calendar.component(.day, from: pay.day)
        return min(max(day, today + 1), max(days, today))
    }

    // MARK: Saving

    public struct Saving: Equatable, Sendable, Identifiable {
        public let id: UUID
        public let name: String
        public let isPrivate: Bool
        public let balance: Decimal
        public let currency: String
        public let goal: Decimal?
        public let by: Date? // swiftlint:disable:this identifier_name
        /// How far along, 0 to 1; nil without a goal.
        public let share: Double?
        /// Whether it holds what a straight line from the goal's start to its date asks for today, give or take one
        /// month's add. Nil without a goal and a date.
        public let isOnPlan: Bool?
        public let monthly: Decimal?
        /// The next day its monthly add is due: this month's, unless something moved in already.
        public let nextMove: Date?
        /// How many months of his usual spending it covers; nil before three full months of spends.
        public let monthsCovered: Double?
    }

    /// Every live saving pool, the ones with a goal first, soonest goal first.
    public func savings() -> [Saving] {
        let book = PoolBook(store: store, classes: classes)
        return book.pools().filter { pool in
            store.value("poolKind", of: pool)?.stringValue == "saving"
                && store.value("archivedAt", of: pool)?.dateValue == nil
        }.map { pool in
            let balance = book.balance(of: pool, at: now), currency = book.currency(of: pool)
            let goal = PoolRules.positive(store.value("goalTyped", of: pool)?.stringValue)
            let target = store.value("goalBy", of: pool)?.dateValue
            let monthly = PoolRules.positive(store.value("monthlyTyped", of: pool)?.stringValue)
            var isOnPlan: Bool?
            if let goal, let target, let began = store.value("goalSetAt", of: pool)?.dateValue, target > began {
                let from = decimal("goalFromTyped", of: pool)
                isOnPlan = balance + (monthly ?? 0) >= from + (goal - from) * Self.share(
                    from: began,
                    to: target,
                    at: now
                )
            }
            let usual = usualMonth(currency: currency) { _ in true }
            return Saving(id: pool.id, name: PoolRules.shown(pool, in: store),
                          isPrivate: ObjectPrivacy.isPrivateWord(pool.title, in: store), balance: balance,
                          currency: currency, goal: goal, by: target,
                          share: goal.map { min(1, max(0, Self.double(balance / $0))) }, isOnPlan: isOnPlan,
                          monthly: monthly, nextMove: nextMove(into: pool, book: book),
                          monthsCovered: usual.flatMap { $0 > 0 ? max(0, Self.double(balance / $0)) : nil })
        }.sorted { ($0.goal == nil ? 1 : 0, $0.by ?? .distantFuture, $0.name)
            < ($1.goal == nil ? 1 : 0, $1.by ?? .distantFuture, $1.name)
        }
    }

    private func nextMove(into pool: ObjectRecord, book: PoolBook) -> Date? {
        guard let day = store.number("monthlyDay", of: pool) else { return nil }
        let month = tessera.month(containing: now)
        let moved = book.moves(to: pool).contains { move in
            let at = store.value("at", of: move)?.dateValue ?? move.createdAt
            return at >= month.start && at <= now
        }
        let thisMonth = dayOf(Int(day), in: month)
        if !moved, let thisMonth, thisMonth >= tessera.start(of: now) {
            return thisMonth
        }
        return dayOf(Int(day), in: tessera.month(containing: self.month(after: now)))
    }

    // MARK: Debts

    public struct Debt: Equatable, Sendable, Identifiable {
        public enum Pace: Sendable {
            case ahead, onSchedule, behind
        }

        public let id: UUID
        public let name: String
        public let isPrivate: Bool
        /// What he last said he owed, less what he paid since. Interest isn't guessed: a new balance corrects it.
        public let balance: Decimal
        public let currency: String
        public let monthly: Decimal?
        public let endsOn: Date?
        /// A card he pays in full each month.
        public let paidInFull: Bool
        /// Against a straight line from the first balance to nothing on `endsOn`, give or take one payment.
        public let pace: Pace?
        /// The next payment, not paid yet.
        public let nextDue: Date?
    }

    /// Every debt, the largest first within a currency.
    public func debts() -> [Debt] {
        let rows = spends()
        let drops = nextOwed()
        return live(.debt).map { debt in
            let balance = balance(ofDebt: debt, rows: rows)
            let monthly = PoolRules.positive(store.value("monthlyTyped", of: debt)?.stringValue)
            let ends = store.value("endsOn", of: debt)?.dateValue
            var pace: Debt.Pace?
            if let ends, let began = store.value("startedAt", of: debt)?.dateValue, ends > began {
                let start = decimal("startTyped", of: debt)
                let planned = start * (1 - Self.share(from: began, to: ends, at: now))
                let slack = monthly ?? 0
                pace = balance < planned - slack ? .ahead : (balance > planned + slack ? .behind : .onSchedule)
            }
            return Debt(id: debt.id, name: shown(debt, ObjectPrivacy.debtLabel), isPrivate: isWalled(debt),
                        balance: balance, currency: code(of: debt), monthly: monthly, endsOn: ends,
                        paidInFull: store.value("paidInFull", of: debt) == .bool(true), pace: pace,
                        nextDue: drops.first { $0.id == debt.id }?.due)
        }.sorted { ($0.currency, -$0.balance, $0.name) < ($1.currency, -$1.balance, $1.name) }
    }

    func balance(ofDebt debt: ObjectRecord, rows: [Row]) -> Decimal {
        let said = store.value("balanceAt", of: debt)?.dateValue ?? .distantPast
        let paid = rows.filter { $0.debt == debt.id && $0.at > said && $0.at <= now }
            .reduce(Decimal(0)) { $0 + $1.amount }
        return max(0, decimal("balanceTyped", of: debt) - paid)
    }

    // MARK: Indices

    public struct Index: Equatable, Sendable, Identifiable {
        public let id: UUID
        public let name: String
        public let isPrivate: Bool
        public let rule: MoneyRule
        /// The one it shows: the most used by its own rows.
        public let currency: String
        /// This month so far.
        public let month: Decimal
        /// The average of the last three full months; nil when its first row is newer than that.
        public let usual: Decimal?
        /// The last twelve months, oldest first, this one last.
        public let months: [Decimal]
        /// This month's rows, newest first (the ids of spends and moves).
        public let rows: [UUID]
        /// Rows in another currency, all time.
        public let leftOut: Int
    }

    /// Every index he made, oldest first.
    public func indices() -> [Index] {
        live(.moneyIndex).sorted { $0.createdAt < $1.createdAt }.compactMap { index in
            guard let rule = MoneyRule(text: store.value("rule", of: index)?.stringValue) else { return nil }
            return reading(rule, id: index.id, name: shown(index, ObjectPrivacy.indexLabel), isPrivate: isWalled(index))
        }
    }

    /// What a rule reads before it is saved, for the maker's preview.
    public func preview(_ rule: MoneyRule) -> Index {
        reading(rule, id: UUID(), name: "", isPrivate: false)
    }

    private func reading(_ rule: MoneyRule, id: UUID, name: String, isPrivate: Bool) -> Index {
        let taken = (spends() + (rule.movedInto == nil ? [] : moves())).filter { $0.at <= now && rule.takes($0) }
        let counts = Dictionary(grouping: taken, by: \.currency).mapValues(\.count)
        let currency = counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? "USD"
        let mine = taken.filter { $0.currency == currency }
        let month = tessera.month(containing: now)
        let thisMonth = mine.filter { $0.at >= month.start }.sorted { $0.at > $1.at }
        let months = (0 ..< 12).reversed().map { back in
            let span = tessera.month(containing: self.month(back: back))
            return mine.filter { $0.at >= span.start && $0.at < span.end }.reduce(Decimal(0)) { $0 + $1.amount }
        }
        return Index(id: id, name: name, isPrivate: isPrivate, rule: rule, currency: currency,
                     month: months.last ?? 0, usual: usualMonth(of: mine), months: months, rows: thisMonth.map(\.id),
                     leftOut: taken.count - mine.count)
    }

    // MARK: Usual

    /// The usual month of a kind of spend ("groceries"): the average of the last three full months, nil with fewer.
    public func usual(kind: String, currency picked: String? = nil) -> Decimal? {
        usualMonth(currency: picked ?? mainCurrency()) { $0.kind == kind.lowercased() }
    }

    private func usualMonth(currency: String, _ takes: (Row) -> Bool) -> Decimal? {
        let mine = spends().filter { $0.currency == currency }
        // Three months must be logged at all; a kind he didn't touch in one of them is a true zero.
        guard usualMonth(of: mine) != nil else { return nil }
        return usualMonth(of: mine.filter(takes), first: mine.first?.at)
    }

    private func usualMonth(of rows: [Row], first: Date? = nil) -> Decimal? {
        let span = DateInterval(start: tessera.month(containing: month(back: 3)).start,
                                end: tessera.month(containing: now).start)
        guard let oldest = first ?? rows.map(\.at).min(),
              oldest < tessera.month(containing: month(back: 3)).end else { return nil }
        return rows.filter { $0.at >= span.start && $0.at < span.end }.reduce(Decimal(0)) { $0 + $1.amount } / 3
    }

    // MARK: Pieces

    /// The middle of the month before or after the one `date` is in: safe to hand to `month(containing:)`.
    func month(after date: Date) -> Date {
        month(1, from: date)
    }

    func month(before date: Date) -> Date {
        month(-1, from: date)
    }

    func month(back: Int) -> Date {
        month(-back, from: now)
    }

    private func month(_ steps: Int, from date: Date) -> Date {
        let middle = tessera.month(containing: date).start.addingTimeInterval(14 * 86400)
        return calendar.date(byAdding: .month, value: steps, to: middle) ?? middle
    }

    private func dueDay(of object: ObjectRecord, in month: DateInterval) -> Date? {
        store.number("day", of: object).flatMap { dayOf(Int($0), in: month) }
    }

    /// The start of a day of the month, its last day when the month is short.
    func dayOf(_ day: Int, in month: DateInterval) -> Date? {
        let middle = month.start.addingTimeInterval(14 * 86400)
        guard let days = calendar.range(of: .day, in: .month, for: middle)?.count else { return nil }
        var parts = calendar.dateComponents([.year, .month], from: middle)
        parts.day = min(max(day, 1), days)
        parts.hour = 12
        return calendar.date(from: parts).map { tessera.start(of: $0) }
    }

    func moneyIn(from start: Date, to end: Date, currency: String) -> Decimal {
        inflows(from: start, to: end, currency: currency).reduce(Decimal(0)) { $0 + $1.amount }
    }

    func inflows(from start: Date, to end: Date, currency: String) -> [(at: Date, amount: Decimal)] {
        inflowRows().filter { $0.at >= start && $0.at <= end && $0.currency == currency }.map { ($0.at, $0.amount) }
    }

    func allBills() -> [ObjectRecord] {
        live(.bill)
    }

    func allDebts() -> [ObjectRecord] {
        live(.debt)
    }

    private func live(_ key: SystemCatalog.Key) -> [ObjectRecord] {
        classes[key].map { store.objects(of: $0).filter { !$0.isDeleted } } ?? []
    }

    private func decimal(_ key: String, of object: ObjectRecord) -> Decimal {
        PoolBook.decimal(store.value(key, of: object)?.stringValue)
    }

    private func code(of object: ObjectRecord) -> String {
        PoolRules.currencyCode(store.value("currency", of: object)?.stringValue)
    }

    private func isWalled(_ object: ObjectRecord) -> Bool {
        ObjectPrivacy.isPrivateWord(object.title, in: store)
    }

    private func shown(_ object: ObjectRecord, _ label: String) -> String {
        MoneyPlanRules.shown(object, label, in: store)
    }

    /// An unmarked spend in a bill's own words and currency.
    private static func sameWords(_ row: Row, _ title: String, _ currency: String) -> Bool {
        !row.isRecurring && row.currency == currency
            && row.words.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(title) == .orderedSame
    }

    private static func share(from start: Date, to end: Date, at moment: Date) -> Decimal {
        let share = moment.timeIntervalSince(start) / end.timeIntervalSince(start)
        return PoolMath.rounded(Decimal(min(1, max(0, share))), places: 6)
    }

    private static func double(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }
}
