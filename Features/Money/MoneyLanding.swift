import SwiftUI
import TesseraCore

// The Purse (Money) landing (landing contract v2): the index system in the keystone slot (PurseChart.swift), no
// amount anywhere on the page; the categories on the dial; one line about the last spend; "Log" at the foot. Money
// stays on this page: nothing here reaches Home, a widget, a log or Claude, and an undo reads "Reversed".
// The wall holds spend categories only; pay, bills, saving and debts come from `MoneyPlan` (PurseAhead, PursePages).

// MARK: - Facts

/// What the Money landing shows, as data, so the no-amounts and privacy rules have tests. Words only: categories,
/// counts of spends and days. Never a figure of money.
struct MoneyWall: Equatable {
    var words: [WallWord] = []
    /// The header line, longest form first (FitLine).
    var stateLine: [String] = []
    /// Spends this month (a count, never a sum).
    var monthCount = 0
    /// Categories that are walled words, counted, never named.
    var hidden = 0
    /// The newest spend's category ("lunch"), or nil when it is walled or there is none.
    var lastCategory: String?
    var lastAt: Date?
    var lastIsPrivate = false
    /// The categories by use, for the dial's facts.
    var top: [String] = []
    /// How the month runs against the last one, without a figure or a full stop; nil when there is nothing to compare.
    var trend: String?

    static let maxWords = 14

    struct Spend: Equatable {
        let category: String
        let at: Date
        let isPrivate: Bool
    }

    /// `spends` newest first, from the last three months; `monthCount` is this month's count; `trend` is Core's
    /// clause sentence ("October is running a little under September."), which never holds a figure.
    static func build(spends: [Spend], monthCount: Int, monthName: String, trend: String?) -> MoneyWall {
        var wall = MoneyWall()
        wall.monthCount = monthCount
        wall.trend = trend.map { $0.hasSuffix(".") ? String($0.dropLast()) : $0 }
        var uses: [String: (count: Int, newest: Date)] = [:]
        var walled: Set<String> = []
        for spend in spends {
            let key = spend.category.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !Self.looksLikeAmount(key) else { continue }
            if spend.isPrivate {
                walled.insert(key)
                continue
            }
            let old = uses[key]
            uses[key] = ((old?.count ?? 0) + 1, max(old?.newest ?? .distantPast, spend.at))
        }
        wall.hidden = walled.count
        // Ranked by how often and how lately, never by how much.
        let ranked = uses.sorted { lhs, rhs in
            lhs.value.count != rhs.value.count ? lhs.value.count > rhs.value.count : lhs.value.newest > rhs.value.newest
        }
        let most = Double(ranked.first?.value.count ?? 1)
        wall.words = ranked.prefix(maxWords).enumerated().map { index, entry in
            WallWord(id: "category:\(entry.key)", text: NotesLandingPage.short(entry.key.capitalized),
                     weight: max(0.15, 0.5 * Double(entry.value.count) / most + 0.5 * (1 - Double(index) / 14)))
        }
        wall.top = ranked.prefix(3).map(\.key.capitalized)
        if let newest = spends.first {
            wall.lastAt = newest.at
            wall.lastIsPrivate = newest.isPrivate
            let key = newest.category.trimmingCharacters(in: .whitespacesAndNewlines)
            wall.lastCategory = newest.isPrivate || key.isEmpty || looksLikeAmount(key) ? nil : key.lowercased()
        }
        wall.stateLine = stateLine(monthCount: monthCount, monthName: monthName, trend: trend)
        return wall
    }

    /// "October is running a little under September, 12 spends so far." / the trend alone / "12 spends in October."
    /// / "12 spends." Nothing logged this month: "Nothing yet".
    static func stateLine(monthCount: Int, monthName: String, trend: String?) -> [String] {
        guard monthCount > 0 else { return ["Nothing yet"] }
        let spends = monthCount == 1 ? "1 spend" : "\(monthCount) spends"
        var forms: [String] = []
        if let trend {
            let bare = trend.hasSuffix(".") ? String(trend.dropLast()) : trend
            forms.append("\(bare), \(spends) so far")
            forms.append(bare)
        }
        forms.append("\(spends) in \(monthName)")
        forms.append("\(spends)")
        return forms
    }

    /// A category that is itself a figure ("12.40") is never shown: the wall holds no amounts.
    static func looksLikeAmount(_ word: String) -> Bool {
        word.contains { $0.isNumber } || word.contains { "$€£₹¥".contains($0) }
    }
}

// MARK: - The page

struct MoneyLandingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var category = 0
    @State private var index = 0
    @State private var adding = false
    @State private var draft = ""
    @State private var switcherIndex = 0
    @State private var switcherVerticalIndex = 0
    @State private var widgetIndex = 0

    var body: some View {
        let _ = model.revision
        // One source with the standing shell: the facts and words come from PurseRoomContent.
        let facts = PurseRoomContent.Facts.load(model: model, scheme: scheme)
        LandingScaffold(title: "Purse", accent: LandingAccent.money, navWord: "Bridge", onBack: { dismiss() },
                        switcher: facts.switcher, switcherIndex: $switcherIndex,
                        switcherVerticalIndex: $switcherVerticalIndex,
                        needs: facts.needs.indices.contains(switcherIndex) ? facts.needs[switcherIndex] : [],
                        keystone: {
                            LandingKeystone(label: "You are the stock") {
                                PurseIndexView(categories: facts.categories, category: $category, index: $index)
                            }
                        },
                        caption: [facts.caption],
                        widget: facts.widget, widgetIndex: $widgetIndex,
                        glyph: { item in LandingGlyph(item: item, color: LandingAccent.money, room: .purse) },
                        doors: facts.doors, focus: $category,
                        openDoor: { door in
                            TessVoice.shared.say("\(door.name) opens with the full chart soon")
                        },
                        action: LandingFootAction(
                            word: "Log", object: "A spend", hint: "Logs a spend, like 12.40 lunch",
                            alternates: [
                                .init(verb: "Look", object: "The month") { look() },
                            ]
                        ) {
                            draft = ""
                            adding = true
                        })
                        .environment(\.doorSummaryStyle, .meter)
                        .overlay { KeystoneHandover(kind: .purseDot, from: Self.lineEnd()) }
                        .toolbar(.hidden, for: .navigationBar)
                        .onChange(of: category) { _, _ in index = 0 }
                        .alert("Log a spend", isPresented: $adding) {
                            TextField("12.40 lunch", text: $draft)
                            Button("Log") {
                                Self.logSpend(draft, model: model, reduceMotion: reduceMotion)
                                draft = ""
                            }
                            Button("Cancel", role: .cancel) {}
                        }
    }

    /// Today's point on the chart, in design points: the chart runs x 24 to 292 (the index names take the rest).
    static func lineEnd(now: Date = AppClock.now, calendar: Calendar = .current) -> CGPoint {
        let days = Double(calendar.range(of: .day, in: .month, for: now)?.count ?? 30)
        let today = Double(calendar.component(.day, from: now))
        return CGPoint(x: 24 + 268 * (today - 1) / max(days - 1, 1), y: 300)
    }

    /// Look: the chart back on this month's MONTH line.
    private func look() {
        withTesseraAnimation(Theme.Motion.firm, reduceMotion: reduceMotion) {
            category = 0
            index = 0
            switcherIndex = 0
        }
    }

    /// A whole figure with grouping, no symbol and no cents: "2,125".
    static func figure(_ value: Double) -> String {
        PurseRoomContent.Facts.figure(value)
    }

    // MARK: Adding

    /// "12.40 lunch": the amount first, then what it was for. The receipt names the category only, never the amount,
    /// and Undo reads "Reversed". Shared by the landing and the shell.
    @MainActor
    static func logSpend(_ draft: String, model: AppModel, reduceMotion: Bool) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if looksLikeClaudeKey(text) {
            TessVoice.shared.say(claudeKeyLine)
            return
        }
        // Pay, bills, debts, goals and things to follow first; what is left is a plain spend.
        if PurseSay.hear(text, model: model, reduceMotion: reduceMotion) {
            return
        }
        let spoken = text.replacing(/^(?i)(?:spent|spend|paid)\s+/, with: "")
        guard let amount = MoneyAmount.parse(spoken) else {
            TessVoice.shared.say("Start with the amount, like 12.40 lunch")
            return
        }
        let note = MoneyAmount.note(after: spoken)
        let pools = ReviewChoices.shared.value(of: "moneyPools") == "On"
        guard let result = try? model.engine.perform(
            LogSpend(amount: NSDecimalNumber(decimal: amount.amount).doubleValue, typed: amount.typed,
                     currency: amount.currency, note: note.isEmpty ? nil : note, spentAt: AppClock.now,
                     autoPool: pools ? true : nil),
            by: .user
        ) else {
            TessVoice.shared.say("Didn't log that. Try again")
            return
        }
        withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) { model.touch() }
        let word = note.split(separator: " ").first.map { String($0).capitalized }
        let shown = word.map { ObjectPrivacy.isPrivateWord($0, in: model.store) ? "Private spend" : $0 } ?? "Spend"
        TessVoice.shared.say("\(shown), logged", undo: result.record)
    }
}

// MARK: - The indices

/// Reads the ledger into the Purse's categories and indices (279): MONTH and SPEND under This month, a flow per kind
/// under Kinds. Bills, Saving, Debts and Mine are read from `MoneyPlan` on their own pages. One currency is drawn (the
/// month's most used); a figure never leaves as text.
@MainActor
struct PurseBook {
    let model: AppModel
    let now: Date
    var calendar = Calendar.current

    static let names = ["This month", "Bills", "Kinds", "Saving", "Debts", "Mine"]

    func categories() -> [PurseCategory] {
        let ledger = SpendLedger(store: model.store, classes: model.classes)
        let month = ledger.entries(inMonthOf: now, calendar: calendar)
        let priorDate = calendar.date(byAdding: .month, value: -1, to: now) ?? now
        let prior = ledger.entries(inMonthOf: priorDate, calendar: calendar)
        let currency = Dictionary(grouping: month + prior) { $0.currency ?? "" }
            .max { $0.value.count < $1.value.count }?.key ?? ""
        let mine = month.filter { ($0.currency ?? "") == currency }
        let mineBefore = prior.filter { ($0.currency ?? "") == currency }
        let days = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        let priorDays = calendar.range(of: .day, in: .month, for: priorDate)?.count ?? 30
        let today = calendar.component(.day, from: now)

        func daily(_ entries: [SpendLedger.Entry], count: Int, sign: Double) -> [Double] {
            var values = Array(repeating: 0.0, count: count)
            for entry in entries {
                let day = calendar.component(.day, from: entry.spentAt) - 1
                if values.indices.contains(day) {
                    values[day] += sign * (entry.amount as NSDecimalNumber).doubleValue
                }
            }
            return values
        }
        var monthIn = Array(repeating: 0.0, count: days)
        var priorIn = Array(repeating: 0.0, count: priorDays)
        for (date, value) in inflows(currency: currency) {
            let day = calendar.component(.day, from: date) - 1
            if calendar.isDate(date, equalTo: now, toGranularity: .month), monthIn.indices.contains(day) {
                monthIn[day] += value
            } else if calendar.isDate(date, equalTo: priorDate, toGranularity: .month), priorIn.indices.contains(day) {
                priorIn[day] += value
            }
        }
        let outNow = daily(mine, count: days, sign: 1)
        let outBefore = daily(mineBefore, count: priorDays, sign: 1)
        let balance = PurseSeries.build(name: "Month", shape: .balance,
                                        daily: zip(monthIn, outNow).map { $0 - $1 }, today: today, daysInMonth: days,
                                        priorDaily: zip(priorIn, outBefore).map { $0 - $1 })
        // Where the month closes comes from Core, so the chart and "Closes at" never disagree.
        let closing = MoneyPlan(store: model.store, classes: model.classes, now: now, calendar: calendar).closing()
        let monthLine = closing.map { closing in
            closing.currency == (currency.isEmpty ? "USD" : currency)
                ? balance.forecasting(closing.forecast.map { ($0 as NSDecimalNumber).doubleValue }) : balance
        } ?? balance
        let spend = PurseSeries.build(name: "Spend", shape: .flow, daily: outNow, today: today, daysInMonth: days,
                                      priorDaily: outBefore)
        // Kinds: the most used open categories this month, by count (never by size).
        let open = mine.filter { !$0.category.isEmpty && !ObjectPrivacy.isPrivateWord($0.category, in: model.store) }
        let kinds = Dictionary(grouping: open, by: \.category).sorted { $0.value.count > $1.value.count }.prefix(5)
        let kindSeries = kinds.map { kind, entries in
            PurseSeries.build(name: kind, shape: .flow, daily: daily(entries, count: days, sign: 1), today: today,
                              daysInMonth: days,
                              priorDaily: daily(mineBefore.filter { $0.category == kind }, count: priorDays, sign: 1))
        }
        return Self.names.map { name in
            let indices: [PurseSeries] = switch name {
            case "This month": [monthLine, spend]
            case "Kinds": kindSeries
            default: []
            }
            return PurseCategory(id: name.lowercased(), name: name, indices: indices)
        }
    }

    /// Money in, by day: each inflow's typed amount in the drawn currency.
    private func inflows(currency: String) -> [(Date, Double)] {
        guard let inflowClass = model.classes[.inflow] else { return [] }
        return model.store.objects(of: inflowClass).compactMap { object in
            guard !object.isDeleted, let at = model.store.value("at", of: object)?.dateValue,
                  let typed = model.store.value("amountTyped", of: object)?.stringValue,
                  let amount = MoneyAmount.parse(typed), (amount.currency ?? currency) == currency || currency.isEmpty
            else { return nil }
            return (at, (amount.amount as NSDecimalNumber).doubleValue)
        }
    }
}
