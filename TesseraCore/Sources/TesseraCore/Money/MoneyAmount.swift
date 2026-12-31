import Foundation

/// An amount as he said it: "12.40", "12,40", "€8", "£4.50", "$3", "20 eur", "23 quid", "500 rs", "₹500". Kept as
/// typed;
/// the code is set only when a known symbol or word says so (EUR, GBP, USD, INR), else nil. Never converted.
public struct MoneyAmount: Equatable, Sendable {
    public let amount: Decimal
    public let typed: String
    public let currency: String?

    static let symbols: [Character: String] = ["€": "EUR", "£": "GBP", "$": "USD", "₹": "INR"]
    static let words: [String: String] = [
        "eur": "EUR", "euro": "EUR", "euros": "EUR", "gbp": "GBP", "quid": "GBP", "usd": "USD",
        "dollars": "USD", "bucks": "USD", "inr": "INR", "rs": "INR", "rupees": "INR",
    ]

    /// The leading amount of `text`: a symbol and digits, or digits and an optional currency word. Nil when no
    /// number opens it.
    public static func parse(_ text: String) -> MoneyAmount? {
        plain(text) ?? read(text)
    }

    /// The way nearly every kept amount is written: digits, one sign before them at most, nothing after ("12.40",
    /// "$1200", "€8,50"). The Purse reads each spend's digits on every opening, and `read` is slow for that. Nil for
    /// anything else, which `read` then reads; where both can, they agree.
    static func plain(_ text: String) -> MoneyAmount? {
        var rest = text[...]
        let code = rest.first.flatMap { symbols[$0] }
        if code != nil {
            rest.removeFirst()
        }
        var value: Int64 = 0
        var digits = 0
        var cents: Int?
        for byte in rest.utf8 {
            switch byte {
            case UInt8(ascii: "0") ... UInt8(ascii: "9"):
                digits += 1
                value = value * 10 + Int64(byte - UInt8(ascii: "0"))
                cents = cents.map { $0 + 1 }
                guard digits <= 15, cents ?? 0 <= 2 else { return nil }
            case UInt8(ascii: "."), UInt8(ascii: ","):
                guard digits > 0, cents == nil else { return nil }
                cents = 0
            default: return nil
            }
        }
        guard digits > 0, cents != 0 else { return nil }
        var amount = Decimal(value)
        if let cents {
            amount /= cents == 1 ? 10 : 100
        }
        return MoneyAmount(amount: amount, typed: text, currency: code)
    }

    static func read(_ text: String) -> MoneyAmount? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        // "1,000" and "1,234.50" read as thousands: a comma followed by exactly three digits groups; "12,40" is a
        // decimal comma.
        guard let match = trimmed.firstMatch(
            of: /^([€£$₹])?\s*(\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?|\d+(?:[.,]\d{1,2})?)(?:\s*([A-Za-z]+))?/
        ) else {
            return nil
        }
        let symbol = match.1.flatMap(\.first)
        let grouped = String(match.2).firstMatch(of: /^\d{1,3}(?:,\d{3})+/) != nil
        let digits = grouped ? String(match.2).replacingOccurrences(of: ",", with: "")
            : String(match.2).replacingOccurrences(of: ",", with: ".")
        guard let amount = Decimal(string: digits, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        var code = symbol.flatMap { symbols[$0] }
        var typed = String(match.0)
        if code == nil, let word = match.3.map({ String($0).lowercased() }), let known = words[word] {
            code = known
        } else if let word = match.3, code == nil || words[String(word).lowercased()] == nil {
            // A trailing word that is not a currency belongs to the note, not to the amount.
            typed = String(typed.dropLast(word.count)).trimmingCharacters(in: .whitespaces)
        }
        return MoneyAmount(amount: amount, typed: typed.trimmingCharacters(in: .whitespaces), currency: code)
    }

    /// The text after the amount ("12.40 lunch with sam" gives "lunch with sam").
    public static func note(after text: String) -> String {
        guard let amount = parse(text) else { return text }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return String(trimmed.dropFirst(amount.typed.count)).trimmingCharacters(in: .whitespaces)
    }

    /// Two decimal places, no grouping: "312.40". `grouped` adds thousands commas: "2,100.00".
    public static func format(_ value: Decimal, grouped: Bool = false) -> String {
        var rounded = Decimal()
        var copy = value
        NSDecimalRound(&rounded, &copy, 2, .plain)
        let number = NSDecimalNumber(decimal: rounded)
        return (grouped ? groupedFormatter : plainFormatter).string(from: number) ?? number.stringValue
    }

    /// Set up once and only read after that, which `NumberFormatter` allows from any thread.
    private nonisolated(unsafe) static let plainFormatter = formatter(grouped: false)
    private nonisolated(unsafe) static let groupedFormatter = formatter(grouped: true)

    private static func formatter(grouped: Bool) -> NumberFormatter {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        formatter.usesGroupingSeparator = grouped
        formatter.groupingSeparator = ","
        formatter.groupingSize = 3
        return formatter
    }
}
