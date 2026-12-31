import Foundation

/// A sentence about his money, read on the phone with no model: pay, a bill, a payment, a debt, a saving goal, a bill
/// that stopped, something to follow. Every one becomes one action with one Undo.
///
/// Two places read it. In the Purse, where everything typed is about money, the short forms are enough ("rent 1450 on
/// the 1st"). Anywhere else a sentence must say it is a bill, a pay or a debt, or name one he has, so a task
/// ("pay rent 650 fri") or a spend ("spent 12.40 lunch") keeps its own reading.
public enum PurseSaid: Equatable, Sendable {
    case pay(MoneyAmount, source: String, at: Date?)
    case bill(name: String, MoneyAmount, day: Int)
    /// A bill he has, with a new amount or day.
    case billChange(UUID, amount: MoneyAmount?, day: Int?)
    /// `at` is the day he says it went out, nil for now.
    case billPaid(UUID, amount: MoneyAmount?, due: Date?, at: Date?)
    case billStops(UUID)
    case debt(name: String, MoneyAmount, monthly: MoneyAmount?, day: Int?, ends: Date?)
    case debtChange(UUID, balance: MoneyAmount, monthly: MoneyAmount?, day: Int?, ends: Date?)
    case debtPaid(UUID, amount: MoneyAmount?, at: Date?)
    case saving(name: String, MoneyAmount, by: Date?, monthly: MoneyAmount?, day: Int?)
    case savingChange(UUID, MoneyAmount, by: Date?, monthly: MoneyAmount?, day: Int?)
    case follow(name: String, words: [String])
    /// It is about money, and one thing is missing: her question.
    case ask(String)
}

/// Reads `PurseSaid` against the bills, debts and pools he has.
@MainActor
public struct PurseReader {
    let plan: MoneyPlan
    let inPurse: Bool

    public init(plan: MoneyPlan, inPurse: Bool) {
        self.plan = plan
        self.inPurse = inPurse
    }

    /// Nil when the sentence is not one of these; another reader gets it.
    public func read(_ sentence: String) -> PurseSaid? {
        let text = Self.tidy(sentence)
        guard !text.isEmpty, text.count <= 160, !sentence.contains("?") else { return nil }
        if let early = paidEarly(text) {
            return early
        }
        guard !Self.isAhead(text) else { return nil }
        return pay(text) ?? stops(text) ?? owed(text) ?? saving(text) ?? paid(text) ?? billLine(text) ?? follow(text)
    }

    // MARK: Pay

    private static let paySources = [
        "paycheck": "paycheck", "paycheque": "paycheck", "salary": "paycheck", "payroll": "paycheck",
        "wages": "paycheck", "payday": "paycheck", "freelance": "freelance", "gift": "gift", "refund": "refund",
        "sale": "sale",
    ]

    /// "got paid 2150", "I got paid 2,150 yesterday", "paycheck 2150", "got 60 refund", "salary came in, 2150".
    private func pay(_ text: String) -> PurseSaid? {
        let (body, day) = pastDay(text)
        if let match = body.wholeMatch(of: /(?i)(?:i )?(?:just )?(?:got|was|been) paid (.+)/) {
            return bare(String(match.1)).map { .pay($0, source: "paycheck", at: day) }
        }
        if let match = body.wholeMatch(of: /(?i)(?:my )?([a-z]+)(?: (?:came in|came|landed|is in|was|of))?,? (\S+(?: [a-z]+)?)/),
           let source = Self.paySources[match.1.lowercased()], let amount = bare(String(match.2))
        {
            return .pay(amount, source: source, at: day)
        }
        if let match = body.wholeMatch(of: /(?i)(?:i )?(?:got|received|earned) (.+?)(?: (?:from|for|as))?(?: (?:my|a|the))? ([a-z]+)/),
           let source = Self.paySources[match.2.lowercased()], let amount = bare(String(match.1))
        {
            return .pay(amount, source: source, at: day)
        }
        return nil
    }

    // MARK: Bills

    /// "rent is 1450 on the 1st", "netflix 15.99 a month on the 12th", "add a bill, phone 45, due the 3rd".
    private func billLine(_ text: String) -> PurseSaid? {
        var body = text
        var sure = inPurse
        if let match = body.firstMatch(of: /^(?i)(?:add|new)(?: a| my)?(?: new)?(?: monthly)? bill(?: for| called)?[:,]?[ ]/) {
            body = String(body[match.range.upperBound...])
            sure = true
        }
        let day = Self.dueDay(in: &body)
        let isMonthly = Self.takeMonthly(&body)
        body = Self.trimmed(body)
        // swiftlint:disable:next line_length
        guard let match = body.wholeMatch(of: /(?i)(?:my |the )?(.+?)(?: bill)?(,? (?:is|are|costs?|goes up to|went up to|went down to|will be|=)(?: now)?|,|:)? (\S+(?: (?:eur|euros?|gbp|quid|usd|dollars|bucks|inr|rs|rupees))?)(?: now)?/),
              let amount = bare(String(match.3)), let name = Self.name(String(match.1))
        else { return nil }
        let says = match.2 != nil
        if let known = bill(named: name) {
            // "rent is 1500 now" changes it; "rent 1450" alone is a payment, for the spend reader.
            guard says || day != nil || isMonthly else { return nil }
            return .billChange(known.id, amount: amount, day: day)
        }
        // Outside the Purse the sentence has to say it comes back every month, on a day.
        guard Self.isBillName(name), sure || isMonthly || (says && day != nil) else { return nil }
        guard let day else {
            // "lunch 12.40" is a spend; only one said to come monthly is a bill without its day.
            return isMonthly ? .ask("Which day is \(Self.lead(name)) due? Say it like \(name) \(amount.typed) on the 12th") : nil
        }
        return .bill(name: Self.lead(name), amount, day: day)
    }

    /// "paid rent", "rent is paid", "paid the phone bill 49", "paid 320 on the car loan", "paid rent on Friday".
    private func paid(_ text: String) -> PurseSaid? {
        let (body, day) = pastDay(text)
        // "Rent is paid on the 1st" tells when it is due as well as it tells of a payment: only the Purse takes it so.
        let mayBeRule = /(?i)(?: is|'s)(?: all)? paid(?: off)? (?!off\b|today\b|yesterday\b)/
        guard day == nil || inPurse || text.firstMatch(of: mayBeRule) == nil else { return nil }
        var name: String?
        var amount: MoneyAmount?
        if let match = body.wholeMatch(of: /(?i)(?:the |my )?(.+?)(?: is| was| got|'s)?(?: all)? paid(?: off)?/) {
            name = String(match.1)
        } else if let match = body.wholeMatch(of: /(?i)(?:i )?(?:just |already )?paid (.+)/) {
            let rest = String(match.1)
            if let first = MoneyAmount.parse(rest) {
                amount = first
                name = String(MoneyAmount.note(after: rest).trimmingPrefix(/(?i)(?:on|for|to|toward|towards|off)[ ]/))
            } else if let last = rest.split(separator: " ").last.map(String.init), let said = bare(last) {
                amount = said
                name = Self.trimmed(String(rest.dropLast(last.count)))
            } else {
                name = rest
            }
        }
        guard let name = name.flatMap(Self.name) else { return nil }
        if let bill = bill(named: name) {
            if let again = alreadyPaid(bill.id, on: day) {
                return again
            }
            return .billPaid(bill.id, amount: amount, due: lateDay(of: bill, on: day ?? plan.now), at: day)
        }
        guard let debt = debt(named: name) else { return nil }
        // An amount he says may be extra, so it always goes through.
        if amount == nil, let again = alreadyPaid(debt.id, on: day) {
            return again
        }
        return .debtPaid(debt.id, amount: amount, at: day)
    }

    /// "Rent is paid", said again within a day of paying it, is that payment said twice: she says so and names the next
    /// day owed, and nothing changes. The next month has its own words (`paidEarly`). No name: a private one is never
    /// said back.
    ///
    /// With a day he names, a payment already there within a day of it is the same one, however long ago.
    private func alreadyPaid(_ id: UUID, on day: Date?) -> PurseSaid? {
        let payments = plan.payments(toward: id)
        let same = day.flatMap { day in payments.first { abs($0.at.timeIntervalSince(day)) < 86400 } }
        guard let paid = (same ?? payments.first)?.at else { return nil }
        let when = plan.tessera.isSameDay(paid, plan.now) ? "today"
            : plan.tessera.isSameDay(paid, plan.now.addingTimeInterval(-86400)) ? "yesterday" : "on \(shownDay(paid))"
        guard let due = plan.bills().first(where: { $0.id == id }) else {
            // Its last payment is in and nothing is owed on any day.
            guard same != nil || plan.wasPaidToday(id) else { return nil }
            // No day to name next: more toward it takes an amount.
            guard plan.undated(id) == nil else {
                return .ask("Already paid \(when). To pay more, say how much too")
            }
            return .ask("Already paid \(when), nothing is left to pay")
        }
        guard same != nil || plan.wasJustPaid(due) else { return nil }
        let next = shownDay(due.due)
        guard plan.wasJustPaid(due) else { return .ask("Already paid \(when), the next one is \(next)") }
        return .ask("Already paid \(when), the next one is \(next). To pay that too, say pay \(next) early")
    }

    /// "Pay Jan 31 early", with or without the bill's name: only for one paid within the last day, whose next day that
    /// is. Anything else that starts with "pay" stays something to do.
    private func paidEarly(_ text: String) -> PurseSaid? {
        let shape = /(?i)pay (?:(.+?) )?(?:for )?([a-z]{3,9}) (\d{1,2})(?:st|nd|rd|th)? early/
        guard let match = text.wholeMatch(of: shape), let day = Int(match.3) else { return nil }
        let month = match.2.lowercased()
        let named = match.1.map(String.init).flatMap(Self.name)
        guard match.1 == nil || named != nil else { return nil }
        let found = plan.bills().filter { due in
            let words = shownDay(due.due, "MMMM d").lowercased().split(separator: " ")
            return plan.wasJustPaid(due) && Int(words[1]) == day && (words[0] == month || words[0].prefix(3) == month)
                && (named.map { bill(named: $0)?.id == due.id || debt(named: $0)?.id == due.id } ?? true)
        }
        guard let due = found.first else { return nil }
        guard found.count == 1 else { return .ask("More than one is due then. Say its name too") }
        switch due.kind {
        case .bill: return .billPaid(due.id, amount: nil, due: due.due, at: nil)
        case .debt: return .debtPaid(due.id, amount: nil, at: nil)
        }
    }

    /// "Jan 31".
    private func shownDay(_ date: Date, _ pattern: String = "MMM d") -> String {
        plan.words(for: date, pattern)
    }

    /// The late day a payment made on `day` is for: when it is nearer than the bill's next one. Nil pays the next. Both
    /// as they stood that day: rent paid on the 26th was never late for the 28th.
    private func lateDay(of bill: ObjectRecord, on day: Date) -> Date? {
        let plan = MoneyPlan(store: self.plan.store, classes: self.plan.classes, now: day,
                             calendar: self.plan.calendar)
        guard let late = plan.late().first(where: { $0.id == bill.id })?.due else { return nil }
        guard let next = plan.nextDrops().first(where: { $0.id == bill.id })?.due else { return late }
        return plan.now.timeIntervalSince(late) <= next.timeIntervalSince(plan.now) ? late : nil
    }

    /// "cancelled netflix", "stopped the gym", and in the Purse "stop netflix".
    private func stops(_ text: String) -> PurseSaid? {
        guard let match = text.wholeMatch(of: /(?i)(?:i )?(?:just )?(stop|cancel|end|remove|stopped|cancell?ed|ended|no more) (?:paying )?(?:for )?(?:the |my )?(.+?)(?: bill)?/)
        else { return nil }
        // "cancel netflix" anywhere else is something to do.
        let isDone = match.1.lowercased().hasSuffix("ed") || match.1.lowercased() == "no more"
        guard isDone || inPurse, let name = Self.name(String(match.2)), let bill = bill(named: name) else { return nil }
        return .billStops(bill.id)
    }

    // MARK: Debts

    /// "I owe 7480 on the car loan, 320 a month on the 28th until May 2028", "I owe Sam 40".
    private func owed(_ text: String) -> PurseSaid? {
        guard let head = text.firstMatch(of: /^(?i)(?:i )?(?:still )?owe[ ]/) else { return nil }
        var body = String(text[head.range.upperBound...])
        let ends = lastMonth(in: &body, after: #"(?:until|till|through|ends?(?: in)?|by)"#)
        let day = Self.dueDay(in: &body)
        let monthly = Self.monthlyAmount(in: &body)
        body = Self.trimmed(body)
        let amount: MoneyAmount, said: String
        if let first = MoneyAmount.parse(body) {
            amount = first
            said = String(MoneyAmount.note(after: body).trimmingPrefix(/(?i)(?:on|to|for)[ ]/))
        } else if let last = body.split(separator: " ").last.map(String.init), let found = bare(last) {
            amount = found
            said = String(body.dropLast(last.count))
        } else {
            return nil
        }
        guard let name = Self.name(said) else { return inPurse ? .ask("Who or what is it owed to?") : nil }
        if let known = debt(named: name) {
            return .debtChange(known.id, balance: amount, monthly: monthly, day: day, ends: ends)
        }
        return .debt(name: Self.lead(name), amount, monthly: monthly, day: day, ends: ends)
    }

    // MARK: Saving

    /// "save 4200 for Japan by May, 300 a month on the 2nd", "saving for a bike, 900".
    private func saving(_ text: String) -> PurseSaid? {
        guard let head = text.firstMatch(of: /^(?i)(?:i(?:'m| am)? )?(?:want to |need to |start )?(?:save|saving)(?: up)?[ ]/)
        else { return nil }
        var body = String(text[head.range.upperBound...])
        let until = lastMonth(in: &body, after: "(?:by|before|until|in time for)")
        let day = Self.dueDay(in: &body)
        let monthly = Self.monthlyAmount(in: &body)
        body = Self.trimmed(body)
        let amount: MoneyAmount, said: String
        if let match = body.wholeMatch(of: /(?i)(.+?) (?:for|toward|towards|to go to) (.+)/), let first = bare(String(match.1)) {
            (amount, said) = (first, String(match.2))
        } else if let match = body.wholeMatch(of: /(?i)for (.+?),? (\S+)/), let last = bare(String(match.2)) {
            (amount, said) = (last, String(match.1))
        } else {
            return nil
        }
        guard let name = Self.name(said) else { return nil }
        if let pool = plan.savings().first(where: { Self.isSame($0.name, name) }) {
            return .savingChange(pool.id, amount, by: until, monthly: monthly, day: day)
        }
        return .saving(name: Self.lead(name), amount, by: until, monthly: monthly, day: day)
    }

    // MARK: Following

    /// In the Purse only: "track badminton", "follow family in India".
    private func follow(_ text: String) -> PurseSaid? {
        guard inPurse, let match = text.wholeMatch(of: /(?i)(?:track|follow|count|watch) (?:everything |all )?(?:i spend |i send )?(?:on |for |to |in )?(?:my |the )?(.+)/),
              let name = Self.name(String(match.1)), name.split(separator: " ").count <= 4 else { return nil }
        return .follow(name: Self.lead(name), words: [name.lowercased()])
    }

    // MARK: What he has

    private func bill(named name: String) -> ObjectRecord? {
        plan.allBills().first { bill in
            Self.isSame(bill.title, name) && !isEnded(bill)
        }
    }

    private func isEnded(_ bill: ObjectRecord) -> Bool {
        plan.store.value("endedAt", of: bill)?.dateValue.map { $0 <= plan.now } ?? false
    }

    /// "car" is the "Car loan" when no other debt starts the same.
    private func debt(named name: String) -> ObjectRecord? {
        let all = plan.allDebts()
        if let whole = all.first(where: { Self.isSame($0.title, name) }) {
            return whole
        }
        let near = all.filter { Self.isSame($0.title, name + " loan") || Self.isSame($0.title + " loan", name) }
        return near.count == 1 ? near[0] : nil
    }

    static func isSame(_ held: String, _ said: String) -> Bool {
        MoneyPlan.key(held) == MoneyPlan.key(said)
    }
}

// MARK: - Words

extension PurseReader {
    static func tidy(_ text: String) -> String {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacing("’", with: "'").replacing(/\s+/, with: " ")
        text = String(text.trimmingPrefix(/(?i)(?:ok(?:ay)?|hey)?,? ?tess[,.:]?[ ]/))
        while let last = text.last, ".!,;".contains(last) {
            text.removeLast()
        }
        return text
    }

    /// Something still to do is a task, never a change to his money.
    static func isAhead(_ text: String) -> Bool {
        text.firstMatch(of: /^(?i)(?:remind|remember|don't|do not|pay |call |ask |should|can |could |how |what |when |if )/) != nil
            || text.firstMatch(of: /(?i)\b(?:tomorrow|tonight|next (?:week|month|year))\b/) != nil
    }

    static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:"))
    }

    /// The whole of `text` as an amount: "2150", "$2,150", "20 eur". Never "2150 lunch".
    func bare(_ text: String) -> MoneyAmount? {
        let text = Self.trimmed(text.replacing(/^(?i)(?:about |around )/, with: ""))
        guard let amount = MoneyAmount.parse(text), amount.amount > 0, MoneyAmount.note(after: text).isEmpty
        else { return nil }
        return amount
    }

    /// Letters, no second number, not a sentence.
    static func name(_ text: String) -> String? {
        let name = trimmed(text).replacing(/^(?i)(?:the|my|a|an)[ ]/, with: "")
        guard name.contains(where: \.isLetter), !name.contains(where: \.isNumber), name.count <= 40,
              name.split(separator: " ").count <= 5 else { return nil }
        return name
    }

    /// Words that open a spend, a receipt or a wish, never a bill's name.
    static func isBillName(_ name: String) -> Bool {
        let first = name.lowercased().split(separator: " ").first.map(String.init) ?? ""
        return !["spent", "spend", "paid", "bought", "got", "total", "i", "it", "this", "that", "add", "move", "moved",
                 "sent", "weight", "bench", "squat", "bw"].contains(first)
    }

    /// Capital first letter, the rest as he wrote it.
    static func lead(_ name: String) -> String {
        name.prefix(1).uppercased() + name.dropFirst()
    }

    /// Takes "on the 1st", "due the 3rd", "every 28th" out of the sentence.
    static func dueDay(in text: inout String) -> Int? {
        // swiftlint:disable:next line_length
        let shape = /(?i),?\s*(?:(?:is |it's )?due |goes out |comes out )?(?:on |every |each |by )?(?:the )?\b(\d{1,2})(?:st|nd|rd|th)\b(?: of (?:the|each|every) month| (?:every|each|a|of every) month)?/
        guard let match = text.firstMatch(of: shape), let day = Int(match.1), (1 ... 31).contains(day) else { return nil }
        let isMonthly = match.0.lowercased().contains("month")
        text.replaceSubrange(match.range, with: isMonthly ? " monthly " : " ")
        text = text.replacing(/\s+/, with: " ")
        return day
    }

    static func takeMonthly(_ text: inout String) -> Bool {
        guard let match = text.firstMatch(of: /(?i),?\s*(?:\b(?:a|per|every|each) month\b|\bmonthly\b|\/ ?mo(?:nth)?\b)/)
        else { return false }
        text.replaceSubrange(match.range, with: " ")
        text = text.replacing(/\s+/, with: " ")
        return true
    }

    /// Takes "320 a month" out of the sentence.
    static func monthlyAmount(in text: inout String) -> MoneyAmount? {
        let shape = /(?i),?\s*(?:and |paying |i pay |adding )?([$€£₹]?\d[\d,]*(?:\.\d{1,2})?)\s*(?:(?:a|per|every|each) month\b|monthly\b|\/ ?mo(?:nth)?\b)/
        guard let match = text.firstMatch(of: shape), let amount = MoneyAmount.parse(String(match.1)) else { return nil }
        text.replaceSubrange(match.range, with: " ")
        text = text.replacing(/\s+/, with: " ")
        return amount
    }

    /// Takes "until May 2028" out: the last day of that month, the next one to come when no year is said.
    func lastMonth(in text: inout String, after lead: String) -> Date? {
        let names = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        let full = "january|february|march|april|may|june|july|august|september|october|november|december"
        guard let shape = try? Regex(#"(?i),?\s*\b"# + lead + #" (?:the end of )?("# + full + "|"
                + names.joined(separator: "|") + #")\b(?: (\d{4}))?"#, as: (Substring, Substring, Substring?).self),
            let match = text.firstMatch(of: shape),
            let month = names.firstIndex(of: String(match.output.1.lowercased().prefix(3)))
        else { return nil }
        let today = plan.calendar.dateComponents([.year, .month], from: plan.now)
        var parts = DateComponents(year: match.output.2.flatMap { Int($0) } ?? today.year, month: month + 1, day: 15)
        if match.output.2 == nil, month + 1 <= (today.month ?? 1) {
            parts.year = (parts.year ?? 2026) + 1
        }
        guard let middle = plan.calendar.date(from: parts),
              let days = plan.calendar.range(of: .day, in: .month, for: middle)?.count else { return nil }
        parts.day = days
        parts.hour = 12
        text.replaceSubrange(match.range, with: " ")
        text = text.replacing(/\s+/, with: " ")
        return plan.calendar.date(from: parts)
    }

    /// "today", "yesterday", "on the 1st", "on Friday", "last Friday", "Dec 28": noon on the most recent such day.
    func pastDay(_ text: String) -> (String, Date?) {
        if let named = weekday(text) ?? monthDay(text) {
            return named
        }
        guard let match = text.firstMatch(of: /(?i),? (today|yesterday|(?:on )?the (\d{1,2})(?:st|nd|rd|th))$/)
        else { return (text, nil) }
        let body = String(text[..<match.range.lowerBound])
        let calendar = plan.calendar, now = plan.now
        if match.1.lowercased() == "today" {
            return (body, nil)
        }
        if match.1.lowercased() == "yesterday" {
            return (body, calendar.date(byAdding: .day, value: -1, to: now)
                .flatMap { calendar.date(bySettingHour: 12, minute: 0, second: 0, of: $0) })
        }
        guard let day = match.2.flatMap({ Int($0) }), (1 ... 31).contains(day) else { return (text, nil) }
        for month in [now, plan.month(before: now)] {
            if let at = plan.dayOf(day, in: plan.tessera.month(containing: month)) {
                let noon = at.addingTimeInterval(12 * 3600)
                if noon <= now || calendar.isDate(noon, inSameDayAs: now) {
                    return (body, min(noon, now))
                }
            }
        }
        return (text, nil)
    }
}

private extension PurseReader {
    /// "on Friday", "last fri": today when it is that day, "last" always one gone by.
    func weekday(_ text: String) -> (String, Date?)? {
        // swiftlint:disable:next line_length
        let shape = /(?i),? (?:on )?(last )?(mon(?:day)?|tue(?:s(?:day)?)?|wed(?:nesday)?|thu(?:rs?(?:day)?)?|fri(?:day)?|sat(?:urday)?|sun(?:day)?)$/
        guard let match = text.firstMatch(of: shape),
              let named = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
              .firstIndex(of: String(match.2.lowercased().prefix(3)))
        else { return nil }
        let today = plan.calendar.startOfDay(for: plan.now)
        let back = (plan.calendar.component(.weekday, from: today) - 1 - named + 7) % 7
        let body = String(text[..<match.range.lowerBound])
        guard back > 0 || match.1 != nil else { return (body, nil) }
        return (body, noon(plan.calendar.date(byAdding: .day, value: -(back == 0 ? 7 : back), to: today)))
    }

    /// "Dec 28", "on December 28th": this year's, or last year's when that is still to come.
    func monthDay(_ text: String) -> (String, Date?)? {
        // swiftlint:disable:next line_length
        let shape = /(?i),? (?:on )?(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?) (\d{1,2})(?:st|nd|rd|th)?$/
        let names = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        guard let match = text.firstMatch(of: shape), let day = Int(match.2),
              let month = names.firstIndex(of: String(match.1.lowercased().prefix(3))) else { return nil }
        let calendar = plan.calendar, today = plan.calendar.startOfDay(for: plan.now)
        let body = String(text[..<match.range.lowerBound])
        for back in 0 ... 1 {
            let parts = DateComponents(year: calendar.component(.year, from: today) - back, month: month + 1, day: day)
            // The 31st of a shorter month rolls over: no such day.
            guard let found = calendar.date(from: parts), calendar.component(.day, from: found) == day else { continue }
            if found == today {
                return (body, nil)
            }
            if found < today {
                return (body, noon(found))
            }
        }
        return nil
    }

    func noon(_ day: Date?) -> Date? {
        day.flatMap { plan.calendar.date(bySettingHour: 12, minute: 0, second: 0, of: $0) }
    }
}

// MARK: - Doing it

public extension PurseSaid {
    /// Runs it as one record; nil for a question, which changes nothing.
    @MainActor
    func perform(by actor: Actor, pending: Bool = false, engine: ActionEngine) throws -> OpRecord? {
        func digits(_ amount: MoneyAmount?) -> String? {
            amount.map { "\($0.amount)" }
        }
        switch self {
        case let .pay(amount, source, at):
            return try engine.perform(LogInflow(amount: "\(amount.amount)", currency: amount.currency, source: source,
                                                at: at ?? engine.now()), by: actor, pending: pending).record
        case let .bill(name, amount, day):
            return try engine.perform(AddBill(name: name, amount: "\(amount.amount)", day: day,
                                              currency: amount.currency), by: actor, pending: pending).record
        case let .billChange(id, amount, day):
            return try engine.perform(EditBill(bill: id, amount: digits(amount), day: day), by: actor,
                                      pending: pending).record
        case let .billPaid(id, amount, due, at):
            return try engine.perform(PayBill(bill: id, amount: digits(amount), at: at, due: due), by: actor,
                                      pending: pending).record
        case let .billStops(id):
            return try engine.perform(StopBill(bill: id), by: actor, pending: pending).record
        case let .debt(name, amount, monthly, day, ends):
            return try engine.perform(AddDebt(name: name, balance: "\(amount.amount)", monthly: digits(monthly),
                                              day: day, endsOn: ends, currency: amount.currency), by: actor,
                                      pending: pending).record
        case let .debtChange(id, balance, monthly, day, ends):
            return try engine.perform(EditDebt(debt: id, balance: "\(balance.amount)", monthly: digits(monthly),
                                               day: day, endsOn: ends), by: actor, pending: pending).record
        case let .debtPaid(id, amount, at):
            // No amount is the monthly payment, for the day owed next as of the day he paid; an amount may be extra,
            // and moves no day.
            let plan = MoneyPlan(store: engine.store, classes: engine.classes, now: at ?? engine.now(),
                                 calendar: engine.calendar())
            let due = amount != nil ? nil : plan.bills().first { $0.id == id }?.due
            // As with a bill, a day he names pays that month or the next, never one further on or before he had it.
            // One with no set day takes any day since the month he had it.
            if let at, amount == nil, let debt = engine.store.object(id: id),
               engine.store.value("monthlyTyped", of: debt) != nil
            {
                let end = plan.tessera.month(containing: plan.month(after: at)).end
                let began = engine.store.value("startedAt", of: debt)?.dateValue ?? .distantPast
                let isAnyDay = engine.store.value("day", of: debt) == nil
                    && at >= plan.tessera.month(containing: began).start
                guard isAnyDay || due.map({ $0 < end }) == true else {
                    let today = MoneyPlan(store: engine.store, classes: engine.classes, now: engine.now(),
                                          calendar: engine.calendar())
                    throw MoneyPlanRules.refused(PayDebt.descriptor, today.whyNotOwed(id, for: at))
                }
            }
            return try engine.perform(PayDebt(debt: id, amount: digits(amount), at: at, due: due), by: actor,
                                      pending: pending).record
        case let .saving(name, amount, until, monthly, day):
            return try engine.perform(StartSaving(name: name, target: "\(amount.amount)", by: until,
                                                  monthly: digits(monthly), day: day, currency: amount.currency),
                                      by: actor, pending: pending).record
        case let .savingChange(id, amount, until, monthly, day):
            return try engine.perform(SetSavingGoal(pool: id, target: "\(amount.amount)", by: until,
                                                    monthly: digits(monthly), day: day), by: actor,
                                      pending: pending).record
        case let .follow(name, words):
            return try engine.perform(MakeIndex(name: name, rule: MoneyRule(words: words)), by: actor,
                                      pending: pending).record
        case .ask:
            return nil
        }
    }
}
