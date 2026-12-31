import Foundation

/// What is ahead that he hasn't said: bills past their day, the pay he can count on, whether what he has reaches it,
/// spends that repeat every month, and bills whose price moved. Pure reads for the Purse only, as all of `MoneyPlan`.
public extension MoneyPlan {
    // MARK: Late

    /// Bills and payments past their day and not marked paid, the longest waiting first. Last month's bill stays until
    /// this month's falls due or is paid, so it never vanishes at the turn of the month and never piles up.
    func late() -> [Due] {
        let today = tessera.start(of: now)
        return (carriedOver() + dues(monthOf: now)).filter { !$0.isPaid && $0.due < today }
    }

    /// Everything the month still has to pay for or has paid: last month's bills left owing, then this month's.
    internal func owing() -> [Due] {
        carriedOver() + dues(monthOf: now)
    }

    /// A debt's payment isn't tied to its due day, so only bills carry over.
    private func carriedOver() -> [Due] {
        kept(\.carriedOver) { workOutCarriedOver() }
    }

    private func workOutCarriedOver() -> [Due] {
        let today = tessera.start(of: now)
        let current = dues(monthOf: now)
        return dues(monthOf: month(before: now)).filter { old in
            guard old.kind == .bill, !old.isPaid else { return false }
            return !current.contains { $0.id == old.id && ($0.isPaid || $0.due <= today) }
        }
    }

    /// Each live bill and monthly payment once, on the day it is owed next: late ones first, then by day.
    func bills() -> [Due] {
        var seen: Set<UUID> = []
        return (late() + nextOwed()).filter { seen.insert($0.id).inserted }
    }

    /// `nextDrops`, and for each bill or payment already paid through next month, the first day after that he owes it:
    /// paid before its day, it moves on to its next date and never leaves the list.
    internal func nextOwed() -> [Due] {
        var found = nextDrops()
        var middle = month(after: now)
        var missing = Set((dues(monthOf: now) + dues(monthOf: middle)).map(\.id)).subtracting(found.map(\.id))
        // A stopped bill or a debt paid off has no day in a later month: the search ends with it.
        for _ in 0 ..< 24 where !missing.isEmpty {
            middle = month(after: middle)
            let later = dues(monthOf: middle).filter { missing.contains($0.id) }
            let owed = later.filter { !$0.isPaid }
            found += owed
            missing = Set(later.map(\.id)).subtracting(owed.map(\.id))
        }
        return found
    }

    /// Why nothing is owed for the month `date` is in, or the one after: that month is paid, or it had none yet. Names
    /// the day owed next, never the bill: a private name is not said back.
    internal func whyNotOwed(_ id: UUID, for date: Date) -> String {
        let next = bills().first { $0.id == id }.map { ", the next one is \(words(for: $0.due, "MMM d"))" }
            ?? (undated(id) == nil ? ", nothing is left to pay" : "")
        let day = tessera.day(of: date)
        let isThisYear = calendar.isDate(day, equalTo: tessera.day(of: now), toGranularity: .year)
        guard dues(monthOf: date).contains(where: { $0.id == id && $0.isPaid }) else {
            // "Dec 28" said in October is last year's: with its year it can't be taken for the next one.
            return "Nothing was due on \(words(for: day, isThisYear ? "MMM d" : "MMM d, yyyy"))\(next)"
        }
        return "\(words(for: day, isThisYear ? "MMMM" : "MMMM yyyy")) is already paid\(next)"
    }

    /// "Jan 28", in the plan's own calendar.
    internal func words(for date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }

    /// Its day hasn't come yet: paying it now is paying early.
    func isEarly(_ due: Due) -> Bool {
        due.due > tessera.start(of: now)
    }

    /// Paid within the last day, and what is owed next is still ahead: one more tap is more likely a slip than a second
    /// month paid, so he is asked first.
    func wasJustPaid(_ due: Due) -> Bool {
        isEarly(due) && wasPaidToday(due.id)
    }

    /// A debt with something left on it and no day to pay it by: he gave it none, or no monthly payment. It is on no
    /// list of days, and he pays it when he likes.
    func undated(_ id: UUID) -> Debt? {
        debts().first { $0.id == id && $0.balance > 0 && $0.nextDue == nil }
    }

    /// Something went to it within the last day.
    func wasPaidToday(_ id: UUID) -> Bool {
        let since = now.addingTimeInterval(-86400)
        // Written down within the last day counts too: "paid rent on Friday" said this morning, then "rent is paid".
        return payments(toward: id).prefix { $0.at > now.addingTimeInterval(-14 * 86400) }.contains { paid in
            guard paid.at <= since else { return true }
            guard let written = store.object(id: paid.id)?.createdAt else { return false }
            return written > since && written <= now
        }
    }

    /// One time he paid a bill or toward a debt.
    struct Payment: Equatable, Sendable, Identifiable {
        public let id: UUID
        public let at: Date
        public let amount: Decimal
    }

    /// What went to a bill or a debt, newest first, with spends logged in the bill's own words.
    func payments(toward owner: UUID) -> [Payment] {
        let bill = allBills().first { $0.id == owner }
        return spends().filter { row in
            row.at <= now && (row.bill == owner || row.debt == owner
                || bill.map { !row.isRecurring && Self.key(row.words) == Self.key($0.title) } == true)
        }.reversed().map { Payment(id: $0.id, at: $0.at, amount: $0.amount) }
    }

    /// Money out since Monday, and the kind that took the most. The kind is nil when it is walled or nothing leads.
    struct Week: Equatable, Sendable {
        public let spent: Decimal
        public let count: Int
        public let top: String?
    }

    func week(currency picked: String? = nil) -> Week {
        let currency = picked ?? mainCurrency()
        let day = tessera.day(of: now)
        let back = (calendar.component(.weekday, from: day) + 5) % 7
        let start = tessera.start(of: calendar.date(byAdding: .day, value: -back, to: now) ?? now)
        let rows = spends().filter { $0.at >= start && $0.at <= now && $0.currency == currency }
        let kinds = Dictionary(grouping: rows, by: \.kind).mapValues { $0.reduce(Decimal(0)) { $0 + $1.amount } }
        let most = kinds.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        let top = most.flatMap { $0.isEmpty || ObjectPrivacy.isPrivateWord($0, in: store) ? nil : $0 }
        return Week(spent: rows.reduce(Decimal(0)) { $0 + $1.amount }, count: rows.count, top: top)
    }

    // MARK: Pay

    /// Money in he can count on: pay that came like this every time lately.
    struct Pay: Equatable, Sendable {
        /// The start of the day it is expected.
        public let day: Date
        /// The least it has been lately, so the forecast never promises more.
        public let amount: Decimal
        public let currency: String
    }

    /// The pays still to come up to `end`, soonest first. Empty unless his pay is regular: weekly or every two weeks
    /// (five in a row), or on the same days of the month for three full months. One not logged three days after its
    /// day is no longer counted on.
    func pays(until end: Date, currency picked: String? = nil) -> [Pay] {
        let currency = picked ?? mainCurrency()
        let past = paychecks(currency: currency)
        guard let last = past.last else { return [] }
        if let step = Self.everyFewDays(past.map(\.day), calendar) {
            let amount = past.suffix(3).map(\.amount).min() ?? last.amount
            var found: [Pay] = []
            var day = last.day
            while let next = calendar.date(byAdding: .day, value: step, to: day), next < end, found.count < 60 {
                if isStillExpected(next) {
                    found.append(Pay(day: next, amount: amount, currency: currency))
                } else {
                    return []
                }
                day = next
            }
            return found
        }
        return monthlyPays(past, until: end, currency: currency)
    }

    /// The next pay, within the next five weeks.
    func nextPay(currency picked: String? = nil) -> Pay? {
        let currency = picked ?? mainCurrency()
        return kept(\.nextPay, for: currency) {
            pays(until: now.addingTimeInterval(35 * 86400), currency: currency).first
        }
    }

    /// Whether what is his now reaches his next pay.
    struct UntilPay: Equatable, Sendable {
        public let pay: Pay
        /// Owed before it lands, late ones included, soonest first.
        public let bills: [Due]
        public let billsTotal: Decimal
        /// Everyday spending until then, at this month's pace.
        public let everyday: Decimal
        /// What is his now, less both. Below zero, the bills come before the money does.
        public let left: Decimal
    }

    /// Nil without a line this month or without regular pay.
    func untilPay(currency picked: String? = nil) -> UntilPay? {
        let currency = picked ?? mainCurrency()
        return kept(\.untilPay, for: currency) { workOutUntilPay(currency) }
    }

    private func workOutUntilPay(_ currency: String) -> UntilPay? {
        guard let closing = closing(currency: currency), let pay = nextPay(currency: currency) else { return nil }
        let today = tessera.start(of: now)
        let bills = (owing() + dues(monthOf: month(after: now))).filter {
            !$0.isPaid && $0.currency == closing.currency && $0.due < max(pay.day, today.addingTimeInterval(1))
        }
        let total = bills.reduce(Decimal(0)) { $0 + $1.amount }
        let days = max(0, calendar.dateComponents([.day], from: today, to: pay.day).day ?? 0)
        let everyday = closing.dailyPace * Decimal(max(0, days - 1))
        return UntilPay(pay: pay, bills: bills, billsTotal: total, everyday: everyday,
                        left: closing.stillYours - total - everyday)
    }

    // MARK: Repeating

    /// A spend that comes every month and isn't a bill yet.
    struct Repeating: Equatable, Sendable, Identifiable {
        public var id: String {
            "\(currency):\(name.lowercased())"
        }

        /// His own words for it, as last logged, opening with a capital.
        public let name: String
        /// What it came to last time.
        public let amount: Decimal
        public let currency: String
        /// The day of the month it usually comes.
        public let day: Int
        /// How many months in a row it came.
        public let months: Int
    }

    /// Spends in the same words once in each of the last three full months, for about the same amount, the largest
    /// first. One he stopped (none in five weeks), one already a bill and a walled one are left out.
    func repeating() -> [Repeating] {
        let known = allBills().map(\.title)
        let spans = (0 ... 12).map { tessera.month(containing: month(back: $0)) }
        let rows = spends().filter { !$0.isRecurring && $0.at <= now && $0.amount > 0 }
        let groups = Dictionary(grouping: rows) { "\($0.currency):\(Self.key($0.words))" }
        return groups.values.compactMap { rows -> Repeating? in
            guard let last = rows.last, !Self.key(last.words).isEmpty,
                  last.at > now.addingTimeInterval(-38 * 86400),
                  !known.contains(where: { Self.key($0) == Self.key(last.words) }),
                  !ObjectPrivacy.isPrivateWord(last.words, in: store) else { return nil }
            let byMonth = spans.map { span in rows.filter { $0.at >= span.start && $0.at < span.end } }
            guard byMonth[0].count <= 1 else { return nil }
            let run = byMonth.dropFirst().prefix { $0.count == 1 }.compactMap(\.first)
            guard run.count >= 3 else { return nil }
            let lately = Array(run.prefix(3)) + byMonth[0]
            let days = lately.map { calendar.component(.day, from: tessera.day(of: $0.at)) }.sorted()
            let amounts = lately.map(\.amount).sorted()
            let middle = amounts[amounts.count / 2]
            guard days[days.count - 1] - days[0] <= 5,
                  amounts[0] >= middle * Decimal(0.8), amounts[amounts.count - 1] <= middle * Decimal(1.2)
            else { return nil }
            return Repeating(name: PurseReader.lead(last.words.trimmingCharacters(in: .whitespaces)), amount: last.amount,
                             currency: last.currency, day: days[days.count / 2], months: run.count + byMonth[0].count)
        }.sorted { ($1.amount, $0.name) < ($0.amount, $1.name) }
    }

    // MARK: Prices

    /// A bill that came to something else than the time before.
    struct PriceChange: Equatable, Sendable, Identifiable {
        public let id: UUID
        public let name: String
        public let isPrivate: Bool
        public let before: Decimal
        public let latest: Decimal
        public let currency: String
    }

    /// Bills whose last payment, in the last five weeks, moved by two percent or more, the largest change first.
    func priceChanges() -> [PriceChange] {
        let rows = spends()
        return allBills().compactMap { bill -> PriceChange? in
            let paid = rows.filter { $0.bill == bill.id && $0.at <= now }
            guard let last = paid.last, let before = paid.dropLast().last, before.amount > 0,
                  last.currency == before.currency, last.at > now.addingTimeInterval(-35 * 86400),
                  abs(last.amount - before.amount) >= before.amount * Decimal(0.02) else { return nil }
            return PriceChange(id: bill.id, name: MoneyPlanRules.shown(bill, ObjectPrivacy.billLabel, in: store),
                               isPrivate: ObjectPrivacy.isPrivateWord(bill.title, in: store), before: before.amount,
                               latest: last.amount, currency: last.currency)
        }.sorted { abs($0.latest - $0.before) > abs($1.latest - $1.before) }
    }

    // MARK: A longer look

    /// One month's money, whole or so far.
    struct MonthTotal: Equatable, Sendable {
        /// The start of the month.
        public let month: Date
        public let spent: Decimal
        public let moneyIn: Decimal
        public let isNow: Bool
    }

    /// Each month from the first one with a spend or money in (at most `count`), oldest first, this one last.
    func months(_ count: Int = 12, currency picked: String? = nil) -> [MonthTotal] {
        let currency = picked ?? mainCurrency()
        let rows = spends().filter { $0.currency == currency && $0.at <= now }
        let found = (0 ..< max(count, 1)).reversed().map { back -> MonthTotal in
            let span = tessera.month(containing: month(back: back))
            let spent = rows.filter { $0.at >= span.start && $0.at < span.end }.reduce(Decimal(0)) { $0 + $1.amount }
            let end = min(now, span.end.addingTimeInterval(-1))
            return MonthTotal(month: span.start, spent: spent,
                              moneyIn: moneyIn(from: span.start, to: end, currency: currency), isNow: back == 0)
        }
        return Array(found.drop { $0.spent == 0 && $0.moneyIn == 0 && !$0.isNow })
    }
}

// MARK: - Pieces

private extension MoneyPlan {
    typealias Paycheck = (day: Date, amount: Decimal)

    /// Paychecks of the last four months, one a day, oldest first. Gifts, refunds and sales aren't pay.
    func paychecks(currency: String) -> [Paycheck] {
        kept(\.paychecks, for: currency) { workOutPaychecks(currency) }
    }

    func workOutPaychecks(_ currency: String) -> [Paycheck] {
        let since = tessera.month(containing: month(back: 4)).start
        var byDay: [Date: Decimal] = [:]
        for inflow in inflowRows() where inflow.at >= since && inflow.at <= now
            && inflow.source == "paycheck" && inflow.currency == currency
        {
            byDay[tessera.start(of: inflow.at), default: 0] += inflow.amount
        }
        return byDay.map { ($0.key, $0.value) }.sorted { $0.0 < $1.0 }
    }

    /// 7 or 14 when the last five came that far apart, give or take a day (a bank holiday); else nil. Pay on the 1st
    /// and the 15th never passes: it is 14 days apart at most three times in a row.
    static func everyFewDays(_ days: [Date], _ calendar: Calendar) -> Int? {
        guard days.count >= 5 else { return nil }
        let last = Array(days.suffix(5))
        let gaps = zip(last, last.dropFirst()).map { calendar.dateComponents([.day], from: $0, to: $1).day ?? 0 }
        return [7, 14].first { step in gaps.allSatisfy { abs($0 - step) <= 1 } }
    }

    func isStillExpected(_ day: Date) -> Bool {
        day >= tessera.start(of: now).addingTimeInterval(-3.5 * 86400)
    }

    /// Pay on the same days of each of the last three full months, give or take a weekend.
    func monthlyPays(_ past: [Paycheck], until end: Date, currency: String) -> [Pay] {
        let full = (1 ... 3).map { tessera.month(containing: month(back: $0)) }
            .map { span in past.filter { $0.day >= span.start && $0.day < span.end } }
        guard let count = full.first?.count, count > 0, count <= 4, full.allSatisfy({ $0.count == count })
        else { return [] }
        let day = { (date: Date) in calendar.component(.day, from: tessera.day(of: date.addingTimeInterval(43200))) }
        var slots: [(day: Int, amount: Decimal)] = []
        for index in 0 ..< count {
            let days = full.map { day($0[index].day) }.sorted()
            guard days[2] - days[0] <= 4 else { return [] }
            slots.append((days[1], full.map { $0[index].amount }.min() ?? 0))
        }
        var found: [Pay] = []
        var at = now
        while tessera.month(containing: at).start < end, found.count < 60 {
            let span = tessera.month(containing: at)
            let came = past.filter { $0.day >= span.start && $0.day < span.end }.count
            // They come in order: the first `came` of this month's are in.
            for slot in slots.dropFirst(came) {
                guard let when = dayOf(slot.day, in: span), when < end, isStillExpected(when) else { continue }
                found.append(Pay(day: when, amount: slot.amount, currency: currency))
            }
            at = month(after: at)
        }
        return found
    }

}

extension MoneyPlan {
    /// Words as compared: lowercase, letters and digits only.
    static func key(_ words: String) -> String {
        words.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
}
