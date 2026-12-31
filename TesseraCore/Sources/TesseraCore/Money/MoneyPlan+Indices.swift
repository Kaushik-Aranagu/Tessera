import Foundation

/// The things he follows, and the usual month of a kind of spend. Pure reads for the Purse only, as all of `MoneyPlan`.
extension MoneyPlan {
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

    func usualMonth(currency: String, _ takes: (Row) -> Bool) -> Decimal? {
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
}
