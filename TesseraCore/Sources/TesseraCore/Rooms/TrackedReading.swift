import Foundation

/// What a room says about the kind it keeps, read from his things at draw time (sheets 396 and 397): the big number with
/// its unit and the word under it, the line, the caption and up to three details. A value that isn't there is nil and
/// draws as an outline, so a room never claims a zero he didn't say.
public struct TrackedReading: Equatable, Sendable {
    public struct Detail: Equatable, Sendable {
        public let name: String
        /// What goes there, in plain words, until it has a value.
        public let hint: String
        public let value: String?
    }

    public let value: Double?
    /// "cups", "cup" for one, "days", or the things themselves when all there is to say is how many.
    public let unit: String
    /// The word under the unit ("Flat white"), and the field it comes from ("kind") while it has none.
    public let pick: String?
    public let pickName: String?
    public let line: String
    public let caption: String
    public let details: [Detail]
    /// Home's one fact about it.
    public let fact: String
    /// Nothing has been kept in it yet.
    public let isEmpty: Bool
    /// What Tess asks for the first one, and what the Say word says next to it.
    public let ask: String

    public nonisolated static let maxDetails = 3

    /// The part a kind's room is read from: its number, drawn as a block.
    public static func lead(in document: RoomDocument) -> RoomPart? {
        document.parts.first { $0.kind == "number" && $0.text("way") == "block" && $0.bind != nil }
    }

    /// The reading of a room, or nil for one that doesn't lead with a block.
    @MainActor
    public static func read(_ document: RoomDocument, bind: RoomBind) -> TrackedReading? {
        guard let part = lead(in: document), let name = part.bind, let classDef = bind.classDef(for: name) else { return nil }
        return TrackedReader(part: part, title: document.part("title")?.text("text") ?? classDef.name, classDef: classDef,
                             bind: bind).reading
    }

    /// "6", or one decimal when it has one.
    public static func figure(_ value: Double) -> String {
        let tenth = (value * 10).rounded() / 10
        let digits = tenth == tenth.rounded() ? 0 : 1
        return tenth.formatted(.number.precision(.fractionLength(digits)).locale(Locale(identifier: "en_US")))
    }
}

/// Works one reading out.
@MainActor
struct TrackedReader {
    let part: RoomPart
    let title: String
    let classDef: ClassDef
    let bind: RoomBind

    /// Everything it keeps, what he took out included.
    var allFields: [ResolvedField] {
        ClassResolver.effectiveFields(of: classDef).filter { TrackedKind.fieldKinds.contains($0.kind) }
    }

    /// What the room shows of it.
    var fields: [ResolvedField] {
        let out = TrackedKind.takenOut(part)
        return allFields.filter { !out.contains($0.key) }
    }

    var isEntries: Bool {
        TrackedKind.shape(of: classDef) == .entries
    }

    var leadField: ResolvedField? {
        field(part.text("field"))
    }

    var pickField: ResolvedField? {
        field(part.text("pick"))
    }

    /// How the number adds up. Its field taken out leaves how many there are.
    var agg: String {
        leadField == nil ? "count" : part.text("agg") ?? "count"
    }

    func field(_ key: String?) -> ResolvedField? {
        key.flatMap { key in fields.first { $0.key == key } }
    }

    var reading: TrackedReading {
        let rows = rows
        return isEntries ? entries(rows) : things(rows)
    }

    /// His things in the order the room tells them: moments newest first (two in the same moment keep the order they
    /// were said in), things by what has waited longest, or the most.
    var rows: [RoomBind.Row] {
        let all = bind.rows(for: RoomPart(id: part.id, kind: "row", place: part.place, bind: part.bind))
        guard isEntries else {
            return leadField == nil ? all : all.sorted { (rank($0) ?? -.infinity) > (rank($1) ?? -.infinity) }
        }
        return all.enumerated().sorted { left, right in
            let (a, b) = (when(left.element), when(right.element))
            return a == b ? left.offset > right.offset : a > b
        }.map(\.element)
    }

    /// A thing's own number: the days it has waited, or what it holds.
    func rank(_ row: RoomBind.Row) -> Double? {
        guard let leadField, !row.isPrivate else { return nil }
        return agg == "days" ? row.date(leadField.key).map { Double(days(since: $0)) } : row.number(leadField.key)
    }

    // MARK: Moments

    private func entries(_ rows: [RoomBind.Row]) -> TrackedReading {
        let lead = leadField
        let agg = agg
        let today = part.text("span") == "today" && lead != nil
        let shown = today ? rows.filter { bind.calendar.isDate(when($0), inSameDayAs: bind.now()) } : rows
        let numbers = lead.map { lead in shown.compactMap { $0.number(lead.key) } } ?? []
        let value: Double? = switch agg {
        case "sum": numbers.isEmpty ? nil : numbers.reduce(0, +)
        case "avg": numbers.isEmpty ? nil : numbers.reduce(0, +) / Double(numbers.count)
        case "latest": numbers.first
        default: shown.isEmpty ? nil : Double(shown.count)
        }
        let unit = self.unit(for: value, lead: lead)
        let name = lead?.name ?? title
        var caption = switch agg {
        case "sum": today ? "\(name) today" : "\(name) so far"
        case "avg": "\(name), on average"
        case "latest": "\(name), the last one"
        default: today ? "\(name) today" : "\(name) so far"
        }
        if rows.isEmpty {
            caption += ", once you say one"
        }
        let newest = shown.first ?? rows.first
        // Yesterday's coffee is not today's: the word under a number of today's is today's.
        let pick = shown.first.flatMap { words(pickField, in: $0) }
        let ask = pickField.map { "What was the first one, and \(self.ask(for: $0))?" } ?? "What was the first one?"
        return TrackedReading(
            value: value, unit: unit, pick: pick, pickName: pickField?.name.lowercased(),
            line: rows.isEmpty ? emptyLine : line(shown, of: rows, value: value, unit: unit, pick: pickField, today: today,
                                                  agg: agg),
            caption: caption, details: details(newest),
            fact: fact(value, unit: unit, agg: agg, today: today, isEmpty: rows.isEmpty), isEmpty: rows.isEmpty,
            ask: today && agg == "sum"
                ? "How many \(plainUnit(lead)) so far today" + (pickField.map { ", and \(self.ask(for: $0))?" } ?? "?") : ask
        )
    }

    private func line(_ shown: [RoomBind.Row], of rows: [RoomBind.Row], value: Double?, unit: String,
                      pick: ResolvedField?, today: Bool, agg: String) -> String
    {
        guard let newest = shown.first else { return "Nothing yet today" }
        guard agg == "sum" || agg == "count", let value else {
            let time = moment(when(newest))
            return words(pick, in: newest).map { "Last one, \($0), \(time)" } ?? "Last one, \(time)"
        }
        let lead = "\(TrackedReading.figure(value)) \(unit)" + (today ? " today" : "")
        let picks = shown.compactMap { words(pick, in: $0) }
        guard let last = picks.first else { return lead }
        let named = pick?.kind == .bool ? last : last.lowercased()
        guard Set(picks).count == 1, picks.count == shown.count else { return "\(lead), last one \(named)" }
        return value <= 1 ? "\(lead), \(named)" : value == 2 ? "\(lead), both \(named)" : "\(lead), all \(named)"
    }

    private func fact(_ value: Double?, unit: String, agg: String, today: Bool, isEmpty: Bool) -> String {
        guard let value else { return isEmpty ? "Say your first one" : "Nothing yet today" }
        let figure = "\(TrackedReading.figure(value)) \(unit)"
        return switch agg {
        case "avg": "\(figure) on average"
        case "sum", "count": today ? "\(figure) today" : figure
        default: figure
        }
    }

    // MARK: Things

    /// One with no value yet comes after the ones that have.
    private func things(_ ranked: [RoomBind.Row]) -> TrackedReading {
        let lead = leadField
        let isWait = agg == "days"
        let top = ranked.first
        let value = lead == nil ? (ranked.isEmpty ? nil : Double(ranked.count)) : top.flatMap(rank)
        let unit = isWait ? (value == 1 ? "day" : "days") : self.unit(for: value, lead: lead)
        var caption = lead.map { isWait ? "Days since \(waited($0.name))" : measured($0) } ?? "\(title) so far"
        if ranked.isEmpty {
            caption += ", once you say one"
        }
        let pick = top.flatMap { words(pickField, in: $0) }
        let line: String = if let top {
            ranked.count > 1 ? "\(top.title), then \(ranked[1].title)" : pick.map { "\(top.title), \($0)" } ?? top.title
        } else {
            emptyLine
        }
        let fact: String = if let top, let value {
            lead == nil ? "\(TrackedReading.figure(value)) \(unit)" : "\(top.title), \(TrackedReading.figure(value)) \(unit)"
        } else {
            top?.title ?? "Say the first one"
        }
        return TrackedReading(
            value: value, unit: unit, pick: pick, pickName: pickField?.name.lowercased(), line: line, caption: caption,
            details: details(top, named: true), fact: fact, isEmpty: ranked.isEmpty,
            ask: "What's the first one called" + (pickField.map { ", and \(ask(for: $0))?" } ?? "?")
        )
    }

    // MARK: Words

    /// The first three things it keeps; a thing's own name leads.
    private func details(_ row: RoomBind.Row?, named: Bool = false) -> [TrackedReading.Detail] {
        var out: [TrackedReading.Detail] = []
        if named {
            out.append(.init(name: TrackedReading.sentence(classDef.name), hint: "its name", value: row?.title))
        }
        out += fields.map { field in
            .init(name: field.name, hint: hint(field), value: row.flatMap { words(field, in: $0) })
        }
        // When he said it is always the last line that shows, however many there are.
        if !named, out.count > TrackedReading.maxDetails, let index = fields.firstIndex(where: { $0.key == TrackedKind.whenKey }) {
            let when = out.remove(at: index)
            out = Array(out.prefix(TrackedReading.maxDetails - 1)) + [when]
        }
        return Array(out.prefix(TrackedReading.maxDetails))
    }

    func hint(_ field: ResolvedField) -> String {
        switch field.kind {
        case .number: "a number"
        case .bool: "yes or no"
        case .date: field.key == TrackedKind.whenKey ? "on its own" : "a day"
        default: "in your words"
        }
    }

    func words(_ field: ResolvedField?, in row: RoomBind.Row) -> String? {
        guard let field, !row.isPrivate, let value = row.values[field.key] else { return nil }
        switch value {
        case let .number(number): return TrackedReading.figure(number)
        case let .text(text), let .choice(text): return text.isEmpty ? nil : TrackedReading.sentence(text)
        case let .bool(on): return on ? field.name : "Not \(field.name.lowercased())"
        case let .date(date): return moment(date)
        default: return nil
        }
    }

    private func ask(for field: ResolvedField) -> String {
        field.kind == .bool ? "yes or no to \(field.name.lowercased())" : "what \(field.name.lowercased())"
    }

    /// "Cups, and kind": what the room is waiting to hear.
    private var emptyLine: String {
        let names = fields.filter { $0.key != TrackedKind.whenKey }.prefix(2).map(\.name)
        guard let first = names.first else { return "Nothing kept yet" }
        return names.count > 1 ? "\(first), and \(names[1].lowercased())" : "\(first), each time"
    }

    func plainUnit(_ lead: ResolvedField?) -> String {
        guard let lead else { return title.lowercased() }
        return ownUnit(lead) ?? lead.name.lowercased()
    }

    /// The unit he gave it. One that was only its first name again ("cups") follows it when he renames it to mugs.
    func ownUnit(_ field: ResolvedField) -> String? {
        field.unit.map { KindRules.key(for: $0).lowercased() == field.key.lowercased() ? field.name.lowercased() : $0 }
    }

    /// "cups", and "cup" for one; a short unit ("mi", "oz") stays as it is.
    func unit(for value: Double?, lead: ResolvedField?) -> String {
        let unit = plainUnit(lead)
        return value == 1 && unit.count > 3 ? TrackedKind.singular(unit) : unit
    }

    private func measured(_ field: ResolvedField) -> String {
        ownUnit(field).flatMap { $0.caseInsensitiveCompare(field.name) == .orderedSame ? nil : "\(field.name), in \($0)" }
            ?? field.name
    }

    /// "Last watered" is counted as "watered"; "Since" as "then".
    private func waited(_ name: String) -> String {
        let words = name.lowercased().split(separator: " ")
        if words.first == "last", words.count > 1 {
            return words.dropFirst().joined(separator: " ")
        }
        return words == ["since"] ? "then" : name.lowercased()
    }

    func when(_ row: RoomBind.Row) -> Date {
        row.date(TrackedKind.whenKey) ?? .distantPast
    }

    func days(since date: Date) -> Int {
        max(0, bind.calendar.dateComponents([.day], from: bind.calendar.startOfDay(for: date),
                                            to: bind.calendar.startOfDay(for: bind.now())).day ?? 0)
    }

    /// One for every row: making a formatter costs far more than using it.
    private static let formatter = DateFormatter()

    /// "9:20 am" today, "Dec 24" any other day.
    func moment(_ date: Date) -> String {
        let today = bind.calendar.isDate(date, inSameDayAs: bind.now())
        let formatter = Self.formatter
        formatter.calendar = bind.calendar
        formatter.timeZone = bind.calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = today ? "h:mm a" : "MMM d"
        let text = formatter.string(from: date)
        return today ? text.lowercased() : text
    }
}

extension TrackedReading {
    static func sentence(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }
}
