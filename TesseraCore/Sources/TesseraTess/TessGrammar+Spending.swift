import Foundation
import TesseraCore

/// "What did I spend last month", "how much on coffee in September": the month and the kind he asked about, added up on
/// the phone. Only a question that plainly asks what he spent is answered here. Any other goes to Tess: what he was
/// paid, what someone else spent, what he has, time, what is still to come.
extension TessGrammar {
    nonisolated static let unclearSpending =
        "I'm not sure what to add up. Ask for one month, or one thing in it, like coffee last month"

    /// What he wants added up.
    private enum Spending {
        case everything
        /// `isSure` when he said it is money he spent on it; else it is only answered for a kind he logs.
        case kind(String, isSure: Bool)
    }

    /// `text` is `said` made plain; `said` still has his capitals, so a name keeps its own.
    func parseMonthQuestion(_ text: String, said: String, context: TessContext) -> Parse? {
        let text = text.replacing("’", with: "'")
        guard text.firstMatch(of: /^(?:how much|what|what's|whats)\b/) != nil else { return nil }
        let (dates, rest) = months(in: text, context: context)
        let saysMonth = text.firstMatch(of: /\bmonths?\b/) != nil
        guard saysMonth || !dates.isEmpty else { return nil }
        guard dates.count == 1, let asked = Self.spending(in: rest, saysMonth: saysMonth) else {
            return saysMonth && Self.isUnclear(rest, months: dates.count) ? .ask(Self.unclearSpending) : nil
        }
        let ledger = SpendLedger(store: store, classes: classes)
        switch asked {
        case .everything:
            return .ask(ledger.monthLine(for: dates[0], now: context.now, calendar: context.calendar))
        case let .kind(kind, isSure):
            // A named month was always Tess's to answer, so she keeps a kind he never logged by that name.
            guard isSure && saysMonth || ledger.knows(kind: kind) else { return nil }
            return .ask(ledger.monthLine(for: dates[0], kind: Self.asSaid(kind, in: said), now: context.now,
                                         calendar: context.calendar))
        }
    }

    /// The question without its month, when it is one of these shapes and nothing else.
    private static func spending(in rest: String, saysMonth: Bool) -> Spending? {
        let filler = /\b(?:so far|in total|altogether|all together|overall|please|tess|right now|now|already|really)\b/
        let text = rest.replacing(filler, with: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if text.wholeMatch(of: /how much(?: money)?/) != nil {
            return .everything
        }
        // "How much did I spend on coffee", "what have we paid". "What do I pay" looks ahead; "do I spend" may not.
        let his = /(?:how much|what)(?: money)?(?: (did|have|do))? (?:i|we|i've|we've)(?: have)? (spend|spent|pay|paid)(?: out)?(?: (.+))?/
        if let match = text.wholeMatch(of: his) {
            guard match.1 != "do" || (saysMonth && match.2 == "spend") else { return nil }
            let tail = match.3.map(String.init) ?? ""
            if tail.wholeMatch(of: /(?:the )?(?:most|money|my money|most of my money)?(?: ?on)?/) != nil {
                return .everything
            }
            if let on = tail.wholeMatch(of: /(?:money )?(?:on|for|at|in|to) (.+)/) {
                return kind(String(on.1)).map { .kind($0, isSure: true) }
            }
            // "How much did I pay Sam".
            return match.2.hasPrefix("pa") ? kind(tail).map { .kind($0, isSure: false) } : nil
        }
        // swiftlint:disable:next line_length
        let gone = /how much(?: money)? (?:went(?: out)?|has gone(?: out)?|was spent|has been spent|did i log|have i logged)(?: (?:on|for|to) (.+))?/
        if let match = text.wholeMatch(of: gone) {
            // "How much went in" loses its "in" with the month, so only "went out" is everything.
            let isOpen = text.contains("log") || text.hasSuffix("went") || text.hasSuffix("gone")
            guard let on = match.1 else { return isOpen ? nil : .everything }
            return kind(String(on)).map { .kind($0, isSure: false) }
        }
        let mine = /(?:what's|whats|what is|what are|what was|what were) my (?:total )?(?:spending|expenses)(?: (?:on|for) (.+))?/
        if saysMonth, let match = text.wholeMatch(of: mine) {
            guard let on = match.1 else { return .everything }
            return kind(String(on)).map { .kind($0, isSure: true) }
        }
        let priced = /(?:how much|what) (?:did|has) (.+?) cost(?: me| us)?|how much(?: money)? (?:on|for) (.+)/
        return text.wholeMatch(of: priced).flatMap { $0.1 ?? $0.2 }.flatMap { kind(String($0)) }
            .map { .kind($0, isSure: false) }
    }

    /// A kind in up to three words; nil when it says something else as well.
    private static func kind(_ text: String) -> String? {
        let words = text.replacing(/^(?:the|a|an|my|our)[ ]/, with: "").split(separator: " ").map(String.init)
        guard (1 ... 3).contains(words.count), !words.contains(where: isMore) else { return nil }
        return words.joined(separator: " ")
    }

    /// Another sum, another time or another person: more than one month and one kind.
    private static func isMore(_ word: String) -> Bool {
        let more: Set = [
            "more", "less", "than", "compared", "versus", "vs", "difference", "average", "usually", "typically",
            "normally", "per", "each", "every", "and", "or", "not", "except", "without", "since", "until", "till",
            "between", "from", "before", "after", "ago", "next", "a", "month", "months", "week", "weeks", "weekend",
            "year", "years", "day", "days", "today", "yesterday", "tomorrow", "last", "past", "over", "under", "me",
            "it", "that", "this", "them",
        ]
        return more.contains(word) || word.contains(where: \.isNumber)
    }

    /// He asks what he spent, in some way the phone can't add up: two months, an average, months ago. Said so. Time he
    /// spent isn't money.
    private static func isUnclear(_ rest: String, months: Int) -> Bool {
        let words = rest.split(whereSeparator: \.isWhitespace).map(String.init)
        guard rest.firstMatch(of: /\b(?:i|we|i've|we've) (?:usually |normally |typically )?(?:spend|spent)\b/) != nil,
              Set(words).isDisjoint(with: ["time", "hours", "minutes", "days", "nights"]) else { return false }
        return months > 1 || words.contains(where: isMore)
    }

    /// The kind with the capitals he gave it: "Sam".
    private static func asSaid(_ kind: String, in said: String) -> String {
        let spoken = said.replacing("’", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
        return kind.split(separator: " ").map { word in
            spoken.first { $0.lowercased() == word && $0.first?.isUppercase == true } ?? String(word)
        }.joined(separator: " ")
    }

    /// The months he names, a day in the middle of each, and the words without them.
    private func months(in text: String, context: TessContext) -> ([Date], String) {
        let calendar = context.calendar
        let current = TesseraDay(calendar: calendar).month(containing: context.now).start.addingTimeInterval(14 * 86400)
        let names = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        var found: [Date] = []
        // swiftlint:disable:next line_length
        let named = /\b(?:in|during|for|of|last|this) (?:the month of )?(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\b(?: (?:of )?(20\d\d)\b)?/
        var rest = text.replacing(named) { match in
            let month = (names.firstIndex(of: String(match.1.prefix(3))) ?? 0) + 1
            let year = match.2.flatMap { Int($0) }
            // Without a year it is the last one that has begun.
            let now = calendar.dateComponents([.year, .month], from: current)
            let usual = (now.year ?? 0) - (month > (now.month ?? 12) ? 1 : 0)
            if let date = calendar.date(from: DateComponents(year: year ?? usual, month: month, day: 15, hour: 12)) {
                found.append(date)
            }
            return " "
        }
        rest = rest.replacing(/\b(?:(?:in|during|for|of) )?(?:the )?(?:(this|the|last|previous) month)\b(?! before)/) { match in
            let isBefore = match.1 == "last" || match.1 == "previous"
            let date = isBefore ? calendar.date(byAdding: .month, value: -1, to: current) : current
            found.append(date ?? current)
            return " "
        }
        return (found, rest)
    }
}
