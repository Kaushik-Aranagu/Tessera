import Foundation

/// A month of spends and its one line (Money slice 2). Sums are `Decimal` of the typed digits, never `Double`, so
/// 0.10 + 0.20 is 0.30. Totals group by currency; spends with no currency form their own group. The word is
/// "logged", never "you spent".
@MainActor
public struct SpendLedger {
    public let store: ObjectStore
    public let classes: [SystemCatalog.Key: ClassDef]

    public init(store: ObjectStore, classes: [SystemCatalog.Key: ClassDef]) {
        self.store = store
        self.classes = classes
    }

    public struct Entry {
        public let object: ObjectRecord
        public let amount: Decimal
        public let currency: String?
        public let category: String
        public let spentAt: Date
    }

    public func entries(inMonthOf date: Date, calendar: Calendar = .current) -> [Entry] {
        let month = TesseraDay(calendar: calendar).month(containing: date)
        return entries().filter { $0.spentAt >= month.start && $0.spentAt < month.end }
    }

    /// Every spend with a time, newest first. Kept in memory until anything of his changes, a write past the store
    /// included: one opening of the Purse asks for a month about ten times.
    private func entries() -> [Entry] {
        guard let spendClass = classes[.spend] else { return [] }
        if let kept = store.cache.derived.spendEntries, kept.revision == store.context.revision {
            return kept.entries
        }
        let entries = store.objects(of: spendClass).compactMap { object -> Entry? in
            guard !object.isDeleted, let at = store.value("spentAt", of: object)?.dateValue else { return nil }
            // The typed digits, not the Double: exact cents.
            let typed = store.value("typed", of: object)?.stringValue ?? ""
            let digits = MoneyAmount.parse(typed)?.amount
                ?? store.number("amount", of: object).flatMap { Decimal(string: String($0)) } ?? 0
            let currency = store.value("currency", of: object)?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
            return Entry(object: object, amount: digits, currency: currency,
                         category: store.value("category", of: object)?.stringValue ?? "", spentAt: at)
        }.sorted { $0.spentAt > $1.spentAt }
        store.cache.derived.spendEntries = (store.context.revision, entries)
        return entries
    }

    static let symbols = ["EUR": "€", "GBP": "£", "USD": "$", "INR": "₹"]

    /// An amount as the house shows it: the sign against the number when a currency is set ("€26.90"), the bare
    /// number otherwise, never a code.
    public static func shown(_ amount: Decimal, currency: String?, grouped: Bool = false) -> String {
        (currency.flatMap { symbols[$0] } ?? "") + MoneyAmount.format(amount, grouped: grouped)
    }

    /// The thing first, then the amount: "Coffee, 12.40." A walled word reads "Private spend"; no word reads
    /// "Spent 12.40."
    public static func receiptLine(for spend: ObjectRecord, in store: ObjectStore) -> String {
        let typed = store.value("typed", of: spend)?.stringValue ?? ""
        let amount = MoneyAmount.parse(typed)?.amount
            ?? store.number("amount", of: spend).flatMap { Decimal(string: String($0)) } ?? 0
        let currency = store.value("currency", of: spend)?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
        let shown = shown(amount, currency: currency, grouped: true)
        let note = (store.value("note", of: spend)?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if note.isEmpty {
            return "Spent \(shown)"
        }
        if PrivateWords.isPrivateTitle(note, lastWeightKg: BodyWeight.lastKg(in: store)) {
            return "\(ObjectPrivacy.spendLabel), \(shown)"
        }
        return "\(note.prefix(1).uppercased() + note.dropFirst()), \(shown)"
    }

    /// What went out in a month, as he would say it: "About 2,143 spent so far in December. That includes about
    /// 1,450 on rent and about 400 on family". A month with one kind says it in one breath; another currency is said beside the
    /// first, never added to it; a private kind counts in the sum and is not named. "Nothing logged yet in October" for
    /// an empty month.
    public func monthLine(for date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "LLLL"
        // The night after the 31st still belongs to that month.
        let month = formatter.string(from: TesseraDay(calendar: calendar).day(of: date))
        let all = entries(inMonthOf: date, calendar: calendar)
        guard !all.isEmpty else { return "Nothing logged yet in \(month)" }
        // No currency is dollars, as everywhere in the Purse.
        let groups = Dictionary(grouping: all) { $0.currency ?? "USD" }
        let order = groups.keys.sorted { $0 == "USD" ? true : ($1 == "USD" ? false : $0 < $1) }
        let sums = order.map { code in
            Self.about((groups[code] ?? []).reduce(Decimal(0)) { $0 + $1.amount }, code)
        }
        let main = order[0]
        let kinds = Dictionary(grouping: groups[main] ?? [], by: \.category).mapValues { spends in
            spends.reduce(Decimal(0)) { $0 + $1.amount }
        }
        let named = kinds.filter { kind, _ in
            kind.contains(where: \.isLetter) && !ObjectPrivacy.isPrivateWord(kind, in: store)
        }.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(2)
        if order.count == 1, kinds.count == 1, let only = named.first {
            return "About \(sums[0]) spent on \(only.key) so far in \(month)"
        }
        let sum = sums.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
        let line = "About \(sum) spent so far in \(month)"
        guard !named.isEmpty else { return line }
        let parts = named.map { "about \(Self.about($0.value, main)) on \($0.key)" }
        return "\(line). That includes \(parts.joined(separator: " and "))"
    }

    /// A whole figure, as the Purse says it: "2,143", "€60", "60 CHF". Under one it keeps its cents, so
    /// it never reads 0.
    private static func about(_ amount: Decimal, _ code: String) -> String {
        let isSmall = amount > 0 && amount < 1
        let figure = isSmall ? MoneyAmount.format(amount) : PoolFormat.wholeNumber(PoolMath.rounded(amount, places: 0))
        guard code != "USD" else { return figure }
        return symbols[code].map { $0 + figure } ?? "\(figure) \(code)"
    }
}
