import Foundation

/// The Purse's sums, kept until something changes. One opening asks for late bills about ten times and for the month's
/// line and "until next pay" three times each; each of them reads every bill, debt, spend and pay.
///
/// They hold for one state of the store (a write or an Undo moves its revision), one
/// calendar and one hour the day turns over, and from the moment they were worked out until the day turns over or a
/// spend or pay dated later the same day comes in, whichever is first. Only sums that depend on nothing finer than
/// that are kept here: a saving's or a debt's pace moves by the second, so it isn't. Only ever in memory.
struct MoneySums {
    /// One pay, gift, refund or sale, as stored.
    struct Inflow {
        let at: Date
        let amount: Decimal
        let currency: String
        let source: String?
    }

    let revision: Int
    let calendar: Calendar
    let startHour: Int
    /// The moment they were worked out for, and the first one they no longer hold for.
    let from: Date
    let until: Date

    let inflows: [Inflow]
    var currency: String?
    /// By the start of the month.
    var dues: [Date: [MoneyPlan.Due]] = [:]
    var carriedOver: [MoneyPlan.Due]?
    var paychecks: [String: [(day: Date, amount: Decimal)]] = [:]
    /// By currency. Nil inside is an answer too: no money in yet, or no regular pay.
    var closing: [String: MoneyPlan.Closing?] = [:]
    var nextPay: [String: MoneyPlan.Pay?] = [:]
    var untilPay: [String: MoneyPlan.UntilPay?] = [:]
    var line: [String: PurseLine?] = [:]
}

extension MoneyPlan {
    /// Moves when either revision does, so the sums are never older than what they rest on. Both only
    /// ever grow, so their sum never repeats.
    var revision: Int {
        store.revision &+ store.context.revision
    }

    /// Every live inflow with a time, in the store's order.
    func inflowRows() -> [MoneySums.Inflow] {
        sums().inflows
    }

    /// The kept answer, or `work` done once and kept.
    func kept<Value>(_ place: WritableKeyPath<MoneySums, Value?>, _ work: () -> Value) -> Value {
        if let value = sums()[keyPath: place] {
            return value
        }
        let value = work()
        keep { $0[keyPath: place] = value }
        return value
    }

    /// The same for one answer per month or currency.
    func kept<Key: Hashable, Value>(_ place: WritableKeyPath<MoneySums, [Key: Value]>, for key: Key,
                                    _ work: () -> Value) -> Value
    {
        if let value = sums()[keyPath: place][key] {
            return value
        }
        let value = work()
        keep { $0[keyPath: place].updateValue(value, forKey: key) }
        return value
    }

    private func keep(_ change: (inout MoneySums) -> Void) {
        var sums = sums()
        change(&sums)
        store.cache.derived.moneySums = sums
    }

    /// The sums that hold right now, begun again when anything they rest on moved.
    private func sums() -> MoneySums {
        if let kept = store.cache.derived.moneySums, kept.revision == revision, kept.startHour == tessera.startHour,
           now >= kept.from, now < kept.until, kept.calendar == calendar
        {
            return kept
        }
        let inflows = (classes[.inflow].map { store.objects(of: $0) } ?? []).compactMap { inflow -> MoneySums.Inflow? in
            guard !inflow.isDeleted, let at = store.value("at", of: inflow)?.dateValue else { return nil }
            let amount = PoolBook.decimal(store.value("amountTyped", of: inflow)?.stringValue)
            return MoneySums.Inflow(at: at, amount: amount,
                                    currency: PoolRules.code(of: store.linkedObjects("pool", of: inflow).first,
                                                             in: store),
                                    source: store.value("source", of: inflow)?.stringValue)
        }
        let later = (spends().map(\.at) + inflows.map(\.at)).filter { $0 > now }.min() ?? .distantFuture
        let sums = MoneySums(revision: revision, calendar: calendar, startHour: tessera.startHour, from: now,
                             until: min(later, tessera.end(of: now)), inflows: inflows)
        store.cache.derived.moneySums = sums
        return sums
    }
}
