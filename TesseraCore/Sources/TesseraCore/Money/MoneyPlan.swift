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
        if let kept = store.cache.derived.moneySpends, kept.revision == revision {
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
        store.cache.derived.moneySpends = (revision, rows)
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

    func live(_ key: SystemCatalog.Key) -> [ObjectRecord] {
        classes[key].map { store.objects(of: $0).filter { !$0.isDeleted } } ?? []
    }

    func decimal(_ key: String, of object: ObjectRecord) -> Decimal {
        PoolBook.decimal(store.value(key, of: object)?.stringValue)
    }

    func code(of object: ObjectRecord) -> String {
        PoolRules.currencyCode(store.value("currency", of: object)?.stringValue)
    }

    func isWalled(_ object: ObjectRecord) -> Bool {
        ObjectPrivacy.isPrivateWord(object.title, in: store)
    }

    func shown(_ object: ObjectRecord, _ label: String) -> String {
        MoneyPlanRules.shown(object, label, in: store)
    }

    /// An unmarked spend in a bill's own words and currency.
    private static func sameWords(_ row: Row, _ title: String, _ currency: String) -> Bool {
        !row.isRecurring && row.currency == currency
            && row.words.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(title) == .orderedSame
    }
}
