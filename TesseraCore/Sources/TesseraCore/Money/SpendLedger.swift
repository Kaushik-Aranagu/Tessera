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
    /// 1,450 on rent and about 400 on family". A month with one kind says it in one breath. Another currency is said
    /// beside the first, never added to it. A private kind counts in the sum and is not named.
    ///
    /// A month other than the one `now` is in is over: "About 1,980 spent in November".
    public func monthLine(for date: Date, now: Date? = nil, calendar: Calendar = .current) -> String {
        let when = when(date, now: now ?? date, calendar: calendar)
        let all = entries(inMonthOf: date, calendar: calendar)
        guard !all.isEmpty else { return "Nothing logged \(when.empty)" }
        let kinds = Dictionary(grouping: all.filter { ($0.currency ?? "USD") == Self.mainCurrency(all) }, by: \.category)
            .mapValues { spends in spends.reduce(Decimal(0)) { $0 + $1.amount } }
        let named = kinds.filter { kind, _ in
            kind.contains(where: \.isLetter) && !ObjectPrivacy.isPrivateWord(kind, in: store)
        }.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(2)
        if Set(all.map(\.category)).count == 1, let only = named.first {
            return "About \(Self.sum(all)) spent on \(only.key) \(when.spent)"
        }
        let line = "About \(Self.sum(all)) spent \(when.spent)"
        guard !named.isEmpty else { return line }
        let parts = named.map { "about \(Self.about($0.value, Self.mainCurrency(all))) on \($0.key)" }
        return "\(line). That includes \(parts.joined(separator: " and "))"
    }

    /// The same for one kind, in his own words for it ("coffee", "phone bill", "bills"): every spend with those words in
    /// it. One he never logged under that name is said to be missing, never answered with another sum. A private word
    /// is not said back.
    public func monthLine(for date: Date, kind: String, now: Date, calendar: Calendar = .current) -> String {
        let when = when(date, now: now, calendar: calendar)
        let isPrivate = ObjectPrivacy.containsPrivateWord(kind, in: store)
        let found = entries(of: kind)
        guard !found.isEmpty else {
            return isPrivate ? "I don't see that in what you logged"
                : "I don't see anything logged as \(kind)"
        }
        let month = TesseraDay(calendar: calendar).month(containing: date)
        let mine = found.filter { $0.spentAt >= month.start && $0.spentAt < month.end }
        let name = isPrivate ? "that" : kind
        return mine.isEmpty ? "Nothing logged on \(name) \(when.empty)"
            : "About \(Self.sum(mine)) spent on \(name) \(when.spent)"
    }

    /// Whether anything was ever logged in these words.
    public func knows(kind: String) -> Bool {
        !entries(of: kind).isEmpty
    }

    /// Every spend whose words hold all of `kind`'s, one or many ("taxi", "taxis"); "bills" is whatever paid a bill.
    private func entries(of kind: String) -> [Entry] {
        let asked = Self.words(kind)
        guard !asked.isEmpty else { return [] }
        return entries().filter { entry in
            if asked == ["bill"], !store.linkedObjects("bill", of: entry.object).isEmpty {
                return true
            }
            return asked.isSubset(of: Self.words(store.value("note", of: entry.object)?.stringValue ?? entry.category))
        }
    }

    private static func words(_ text: String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map { word in
            word.count > 4 && word.hasSuffix("ies") ? word.dropLast(3) + "y"
                : word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : String(word)
        })
    }

    /// "so far in December" and "yet in December"; for a month gone by "in November", with its year when it's another.
    private func when(_ date: Date, now: Date, calendar: Calendar) -> (spent: String, empty: String) {
        let tessera = TesseraDay(calendar: calendar)
        // The night after the 31st still belongs to that month.
        let day = tessera.day(of: date), today = tessera.day(of: now)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = calendar.isDate(day, equalTo: today, toGranularity: .year) ? "LLLL" : "LLLL yyyy"
        let month = formatter.string(from: day)
        return calendar.isDate(day, equalTo: today, toGranularity: .month)
            ? ("so far in \(month)", "yet in \(month)") : ("in \(month)", "in \(month)")
    }

    /// Dollars when there are any, else the first by code.
    private static func mainCurrency(_ entries: [Entry]) -> String {
        // No currency is dollars, as everywhere in the Purse.
        let codes = Set(entries.map { $0.currency ?? "USD" })
        return codes.contains("USD") ? "USD" : codes.min() ?? "USD"
    }

    /// "404 and €60": each currency by itself, dollars first.
    private static func sum(_ entries: [Entry]) -> String {
        let groups = Dictionary(grouping: entries) { $0.currency ?? "USD" }
        let order = groups.keys.sorted { $0 == "USD" ? true : ($1 == "USD" ? false : $0 < $1) }
        return order.map { code in about((groups[code] ?? []).reduce(Decimal(0)) { $0 + $1.amount }, code) }
            .formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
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
