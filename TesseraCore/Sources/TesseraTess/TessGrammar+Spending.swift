import Foundation
import TesseraCore

/// "What did I spend last month", "how much on coffee in September": the month and the kind he asked about, added up on
/// the phone. What can't be read is said to be unclear, or left to Tess; it is never answered with another sum.
extension TessGrammar {
    nonisolated static let unclearSpending =
        "I'm not sure what to add up. Ask for one month, or one thing in it, like coffee last month"

    func parseMonthQuestion(_ text: String, context: TessContext) -> Parse? {
        let text = text.replacing("’", with: "'")
        guard text.firstMatch(of: /^(?:how much|what|what's|whats)\b/) != nil else { return nil }
        // Only a money question: a money word, or the bare "how much this month". "How much did I lift this month" is
        // not one.
        let hasMoneyWord = text
            .firstMatch(of: /\b(?:spend|spent|spending|logged|money|paid|pay|cost|costs|expenses?)\b/) != nil
        let isBare = ["how much this month", "how much so far this month", "how much last month"].contains(text)
        let (dates, rest) = months(in: text, context: context)
        let saysMonth = text.firstMatch(of: /\bmonths?\b/) != nil
        guard saysMonth || !dates.isEmpty else { return nil }
        let ledger = SpendLedger(store: store, classes: classes)
        let kind = Self.kind(in: rest)
        // "How much on coffee this month" is about money only when he logs coffee; and a named month was always Tess's
        // to answer, so she keeps what isn't plain here ("more in September than in August", "eating out in June").
        if !saysMonth || !(hasMoneyWord || isBare) {
            guard hasMoneyWord || (kind != nil && kind != ""), dates.count == 1, let kind,
                  kind.isEmpty || ledger.knows(kind: kind) else { return nil }
        }
        guard dates.count == 1, let kind else { return .ask(Self.unclearSpending) }
        return .ask(kind.isEmpty ? ledger.monthLine(for: dates[0], now: context.now, calendar: context.calendar)
            : ledger.monthLine(for: dates[0], kind: kind, now: context.now, calendar: context.calendar))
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
        rest = rest.replacing(/\b(?:(?:in|during|for|of) )?(?:(this|the|last|previous) month)\b(?! before)/) { match in
            let isBefore = match.1 == "last" || match.1 == "previous"
            let date = isBefore ? calendar.date(byAdding: .month, value: -1, to: current) : current
            found.append(date ?? current)
            return " "
        }
        return (found, rest)
    }

    /// What is left once the asking is taken away: "" for everything he spent, nil when it says more than a kind.
    private static func kind(in rest: String) -> String? {
        let asking: Set = [
            "how", "much", "what", "what's", "whats", "money", "did", "do", "does", "i", "i've", "we", "have", "has",
            "had", "is", "was", "were", "been", "be", "spend", "spent", "spending", "logged", "log", "pay", "paid",
            "cost", "costs", "expense", "expenses", "so", "far", "in", "total", "all",
            "together", "altogether", "overall", "the", "a", "my", "me", "of", "on", "for", "to", "at", "it", "most",
            "mostly", "really", "tess", "please", "now", "right",
        ]
        // Another sum, another time, or money coming in.
        let other: Set = [
            "more", "less", "than", "compared", "versus", "vs", "difference", "average", "usual", "usually", "typical",
            "typically", "normally", "per", "each", "every", "left", "budget", "save", "saved", "saving", "earn",
            "earned", "get", "got", "make", "made", "come", "came", "receive", "received", "income", "should", "can",
            "could", "will", "would", "and", "or", "not", "except", "without", "since", "until", "till", "between",
            "from", "before", "after", "ago", "next", "month", "months", "week", "weeks", "weekend", "year", "years",
            "day", "days", "today", "yesterday", "last", "past", "over", "under", "owe", "due",
        ]
        let left = rest.replacing(/\b(?:go|goes|went|gone) out\b/, with: "").split(whereSeparator: \.isWhitespace).map {
            String($0).trimmingCharacters(in: CharacterSet(charactersIn: "?.!,"))
        }.filter { !$0.isEmpty && !asking.contains($0) }
        guard left.count <= 3, !left.contains(where: { other.contains($0) || $0.contains(where: \.isNumber) })
        else { return nil }
        return left.joined(separator: " ")
    }
}
