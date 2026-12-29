import Foundation

/// What an index follows (sheet 279): a row of the ledger is in when any of the picks takes it, none of the limits
/// turns it away, and he hasn't left it out. With limits and no picks, every row inside the limits is in.
///
/// India is `words: ["family"], debts: [the India loan]`; badminton is `words: ["badminton"]`.
public struct MoneyRule: Codable, Hashable, Sendable {
    // Picks: any one is enough.

    /// Kinds, as a spend's `category` ("groceries").
    public var kinds: [String]?
    /// Whole words in a spend's or a move's words ("badminton", "family").
    public var words: [String]?
    /// Pools whose spends count.
    public var pools: [UUID]?
    /// Pools that money moved into: a move counts by what left the other pool.
    public var movedInto: [UUID]?
    public var bills: [UUID]?
    public var debts: [UUID]?

    // Limits: every one must hold.

    /// ISO code; unmarked spends are USD.
    public var currency: String?
    /// Only rows over this amount (typed digits).
    public var over: String?
    /// True for what paid a bill or a debt, false for everything else.
    public var recurring: Bool?

    /// Rows he took out ("not this one").
    public var leftOut: [UUID]?

    public init(kinds: [String]? = nil, words: [String]? = nil, pools: [UUID]? = nil, movedInto: [UUID]? = nil,
                bills: [UUID]? = nil, debts: [UUID]? = nil, currency: String? = nil, over: String? = nil,
                recurring: Bool? = nil, leftOut: [UUID]? = nil)
    {
        self.kinds = kinds
        self.words = words
        self.pools = pools
        self.movedInto = movedInto
        self.bills = bills
        self.debts = debts
        self.currency = currency
        self.over = over
        self.recurring = recurring
        self.leftOut = leftOut
    }

    var hasPicks: Bool {
        !((kinds ?? []) + (words ?? [])).allSatisfy(\.isEmpty)
            || !((pools ?? []) + (movedInto ?? []) + (bills ?? []) + (debts ?? [])).isEmpty
    }

    /// Nothing picked and nothing limited: it would follow everything, which This month already does.
    public var isEmpty: Bool {
        !hasPicks && currency == nil && over == nil && recurring == nil
    }

    /// As stored in the index's `rule` field.
    var text: String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(self)).map { String(decoding: $0, as: UTF8.self) }
    }

    init?(text: String?) {
        guard let text, let rule = try? JSONDecoder().decode(Self.self, from: Data(text.utf8)) else { return nil }
        self = rule
    }

    func takes(_ row: MoneyPlan.Row) -> Bool {
        if leftOut?.contains(row.id) == true {
            return false
        }
        if let currency, currency.uppercased() != row.currency {
            return false
        }
        if let over, row.amount <= PoolBook.decimal(over) {
            return false
        }
        if let recurring, recurring != row.isRecurring {
            return false
        }
        // A move between his own pools is only ever in by name: it isn't money spent.
        guard hasPicks else { return row.movedInto == nil }
        func has(_ ids: [UUID]?, _ id: UUID?) -> Bool {
            id.map { ids?.contains($0) == true } ?? false
        }
        if has(movedInto, row.movedInto) {
            return true
        }
        guard row.movedInto == nil else { return false }
        return kinds?.contains { !$0.isEmpty && $0.lowercased() == row.kind } == true
            || words?.contains { Self.says(row.words, $0) } == true
            || has(pools, row.pool) || has(bills, row.bill) || has(debts, row.debt)
    }

    /// Whether `text` holds the word or phrase whole: "badminton" is in "Badminton courts", "art" isn't in "party".
    static func says(_ text: String, _ phrase: String) -> Bool {
        func split(_ text: String) -> [String] {
            text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        let wanted = split(phrase), held = split(text)
        guard !wanted.isEmpty, held.count >= wanted.count else { return false }
        return (0 ... held.count - wanted.count).contains { Array(held[$0 ..< $0 + wanted.count]) == wanted }
    }
}
