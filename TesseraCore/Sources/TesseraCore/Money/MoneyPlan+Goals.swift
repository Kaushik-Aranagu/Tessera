import Foundation

/// How far along the savings are, and what is left of the debts. Pure reads for the Purse only, as all of `MoneyPlan`.
extension MoneyPlan {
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

    private static func share(from start: Date, to end: Date, at moment: Date) -> Decimal {
        let share = moment.timeIntervalSince(start) / end.timeIntervalSince(start)
        return PoolMath.rounded(Decimal(min(1, max(0, share))), places: 6)
    }

    private static func double(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }
}
