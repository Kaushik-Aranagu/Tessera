import Foundation

// "Say what you want to track, and Tess makes it real": the shape of a kind of thing he made by saying so, how the
// words for a value become a field's value, and the room the kind starts with. Everything here is worked out on the
// phone from the fields' kinds, so one model call (or none) is enough to make a thing, its room and its first entry.

/// The two shapes a tracked kind can have.
public enum TrackedShape: String, Codable, Sendable, CaseIterable {
    /// Things that stay and change (plants, films, tools): one object each, updated by name.
    case things
    /// Moments that add up (coffees, runs, moods): one object each time it happens, with when.
    case entries
}

/// One field he named, as the tool carries it.
public struct TrackedField: Codable, Equatable, Sendable {
    /// What a number says about the whole kind, so its room can lead with it.
    public enum Reads: String, Codable, Sendable, CaseIterable {
        case total, average, none
    }

    public var name: String
    public var kind: FieldKind
    public var unit: String?
    /// For a choice: what it can be.
    public var options: [String]
    public var reads: Reads
    /// The word of his that named it, so it can be seen going to its place. Never kept.
    public var word: String?

    public init(name: String, kind: FieldKind, unit: String? = nil, options: [String] = [], reads: Reads = .none,
                word: String? = nil)
    {
        self.word = word
        self.name = name
        self.kind = kind
        self.unit = unit
        self.options = options
        self.reads = reads
    }
}

/// One thing or moment he said: its name (empty for a moment with none) and its values, as words by field name.
public struct TrackedEntry: Codable, Equatable, Sendable {
    public var title: String
    public var values: [String: String]

    public init(title: String = "", values: [String: String] = [:]) {
        self.title = title
        self.values = values
    }
}

/// A plain line about why a sentence could not be kept. It reads back to the model, or to him.
public struct TrackRefusal: Error, Equatable, Sendable {
    public let line: String
}

@MainActor
public enum TrackedKind {
    /// The date every moment carries. A kind he made that has it is a kind of moments.
    static let whenKey = "when"
    /// The kinds of field a sentence can make. Amounts are numbers with a unit, so a total always adds up.
    public nonisolated static let fieldKinds: [FieldKind] = [.text, .number, .bool, .date, .choice]
    /// What he may keep about one thing; "when" comes on top.
    nonisolated static let maxFields = 6
    nonisolated static let maxOptions = 12
    /// How far a choice may grow by what he says.
    nonisolated static let maxGrownOptions = 40
    nonisolated static let maxNameLength = 40
    nonisolated static let maxTextLength = 500
    /// Keys a room's words already use ("{count}", "{top}"), and the name every object has.
    static let roomWords: Set<String> = ["count", "top", "title", PrivateKinds.key]

    /// Words that name money or a body fact on their own, with no amount beside them ("Rent", "Headaches"). The usual
    /// walls read a phrase with a number in it; a kind's name has none, so a new kind is held to the bare word. One of
    /// these makes a kind private (`PrivateKinds`).
    static let walledWords: Set<String> = PrivateFacts.moneyWords.union(TessMemoryScreen.healthWords)
        .subtracting(["tip", "balance", "checking", "pound", "pounds", "rs", "buck", "tight"])
        .union(["money", "bill", "income", "expense", "spending", "debt", "loan", "mortgage", "budget", "wage",
                "payment", "tax", "fee", "medicine", "medication", "meds", "pill", "dose", "symptom", "headache",
                "migraine", "period", "glucose", "calorie", "health", "therapy", "therapist", "doctor", "purchase",
                "deposit", "insulin", "inhaler", "cholesterol", "asthma", "allergy", "vitamin", "bp", "mg", "mmhg"])
        .reduce(into: []) { $0.insert(singular($1)) }

    /// A name that asks for a secret. Refused everywhere: a bare "Password" is one no phrase wall reads as a secret.
    static func isSecret(_ name: String) -> Bool {
        let bare: Set<String> = ["password", "passcode", "passphrase", "ssn", "cvv"]
        return name.split { !$0.isLetter }.contains { bare.contains(singular(String($0))) }
            || !Wall.judge(name, lastWeightKg: nil).isDisjoint(with: [.secret, .key])
    }

    /// What he said for one thing gives a secret away ("door code 4417"), or looks like a key.
    static func holdsSecret(_ words: String) -> Bool {
        SecretWords.isSecretListLine(words) || looksLikeClaudeKey(words)
    }

    /// Whether a kind or a field by this name would hold money, a body fact or a secret.
    static func isWalled(_ name: String, in store: ObjectStore) -> Bool {
        KindRules.isWalled(name, in: store) || saysMoneyOrBody(name)
    }

    /// What people lend that isn't money: "Book loan" is about books. Any other loan is taken for money.
    private static let lentThings: Set<String> = Set(["book", "tool", "game", "film", "movie", "record", "library", "toy"]
        .map(singular))

    /// One of the bare words, in a name or in the sentence he said it in.
    static func saysMoneyOrBody(_ text: String) -> Bool {
        let words = text.split { !$0.isLetter && !$0.isNumber }.map { singular(String($0)) }
        let isLent = words.contains(where: lentThings.contains)
        return text.unicodeScalars.contains { $0.properties.generalCategory == .currencySymbol }
            || words.contains { walledWords.contains($0) && !($0 == "loan" && isLent) }
    }

    /// How something left him feeling. Beside a swim it says how the swim went, so as a choice it isn't a health fact.
    /// Pain, sickness, sleep and anything measured still are.
    private static let feelings: Set<String> = ["tired", "sleepy", "exhausted", "drained", "energy", "rested", "sore"]

    /// Whether a choice makes its kind private. A feeling does only where the feelings are what it keeps ("Mood").
    static func isPrivate(choice: String, of names: [String], in store: ObjectStore) -> Bool {
        guard isWalled(choice, in: store) else { return false }
        func words(_ text: String) -> [String] {
            text.split { !$0.isLetter && !$0.isNumber }.map { singular(String($0)) }
        }
        let about = Set(["feeling", "feel", "mood", "emotion", "body", "day", "morning", "night"].map(singular))
        let plain = words(choice).filter { !feelings.contains($0) }.joined(separator: " ")
        return !about.isDisjoint(with: names.flatMap(words)) || isWalled(plain, in: store)
    }

    /// Whether a field makes its kind (`names`: what the kind and its room are called) private: its name, its unit or
    /// one of its choices.
    static func isPrivate(_ field: TrackedField, of names: [String], in store: ObjectStore) -> Bool {
        isWalled(field.name, in: store) || field.options.contains { isPrivate(choice: $0, of: names, in: store) }
            || field.unit.map { saysMoneyOrBody($0) || Locale.commonISOCurrencyCodes.contains($0.uppercased()) } ?? false
    }

    /// The things a kind keeps, as he sees them: never the mark that keeps it private.
    public static func details(of classDef: ClassDef) -> [ResolvedField] {
        ClassResolver.effectiveFields(of: classDef).filter { fieldKinds.contains($0.kind) && $0.key != PrivateKinds.key }
    }

    /// The kinds he made himself: a class of his own under Thing (or under another of his own).
    public static func all(in store: ObjectStore) -> [ClassDef] {
        store.allClasses().filter(isHis).sorted { $0.name < $1.name }
    }

    static func isHis(_ classDef: ClassDef) -> Bool {
        guard classDef.systemKey == nil else { return false }
        var parent = classDef.parent
        var depth = 0
        while let current = parent, depth < 12 {
            if let key = current.systemKey {
                return key == SystemCatalog.Key.thing.systemKey
            }
            parent = current.parent
            depth += 1
        }
        return false
    }

    public static func shape(of classDef: ClassDef) -> TrackedShape {
        ClassResolver.field(whenKey, of: classDef)?.kind == .date ? .entries : .things
    }

    /// One of his kinds by name, a plural included ("coffees" finds Coffee).
    public static func named(_ name: String, in store: ObjectStore) -> ClassDef? {
        let asked = singular(name)
        return all(in: store).first { singular($0.name) == asked }
    }

    /// A rough singular, only ever used to compare two names: both sides go through it, so "watch" and "watches" meet
    /// at "watch", and "headache" and "headaches" at "headach".
    public nonisolated static func singular(_ name: String) -> String {
        var word = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if word.hasSuffix("ies"), word.count > 4 {
            return word.dropLast(3) + "y"
        }
        if word.hasSuffix("s"), !word.hasSuffix("ss"), word.count > 3 {
            word.removeLast()
        }
        if ["che", "she", "xe", "sse"].contains(where: word.hasSuffix) {
            word.removeLast()
        }
        return word
    }

    /// A field he named, by its name or key, in any case.
    static func field(_ name: String, of classDef: ClassDef) -> ResolvedField? {
        let key = KindRules.key(for: name).lowercased()
        let fields = details(of: classDef)
        return fields.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            ?? fields.first { $0.key.lowercased() == key }
    }

    // MARK: Values

    /// The words for a value as the field holds it. Empty words clear it; words that don't fit are refused in a line.
    static func value(_ words: String, for field: ResolvedField, now: Date, calendar: Calendar) throws -> FieldValue? {
        let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        switch field.kind {
        case .text:
            guard !holdsSecret(text) else { throw TrackRefusal(line: StartTracking.secretLine) }
            guard text.count <= maxTextLength else {
                throw TrackRefusal(line: "\(field.name) holds \(maxTextLength) characters")
            }
            return .text(text)
        case .number:
            guard let number = number(in: text) else { throw TrackRefusal(line: "\(field.name) needs a number") }
            return .number(number)
        case .bool:
            switch text.lowercased() {
            case "yes", "true", "y", "1": return .bool(true)
            case "no", "false", "n", "0": return .bool(false)
            default: throw TrackRefusal(line: "\(field.name) is yes or no")
            }
        case .date:
            guard let date = date(in: text, now: now, calendar: calendar) else {
                throw TrackRefusal(line: "\(field.name) needs a date, like today or 2026-12-26")
            }
            return .date(date)
        case .choice:
            guard let option = sameChoice(as: text, among: field.enumOptions) else { throw notAChoice(field) }
            return .choice(option)
        default:
            throw TrackRefusal(line: "\(field.name) can't be set by saying it")
        }
    }

    private static func notAChoice(_ field: ResolvedField) -> TrackRefusal {
        TrackRefusal(line: "\(field.name) is one of \(field.enumOptions.joined(separator: ", "))")
    }

    /// The choice he already has for this word, when it is clearly the same one: only its case, accents, spaces, a
    /// plural or a doubled letter differ ("flat-white", "Lattes", "capuccino"). Nothing looser, because the nearest
    /// word is often another word; a real slip that gets by is a new choice, which Undo takes back.
    nonisolated static func sameChoice(as word: String, among options: [String]) -> String? {
        func plain(_ text: String) -> [String] {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
                .split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        if let exact = options.first(where: { $0.caseInsensitiveCompare(word) == .orderedSame }) {
            return exact
        }
        let said = plain(word)
        guard !said.isEmpty else { return nil }
        if let same = options.first(where: { plain($0).joined() == said.joined() }) {
            return same
        }
        let near = options.filter { plain($0).map(rough) == said.map(rough) }
        return near.count == 1 ? near[0] : nil
    }

    /// A word with its plural and, when it is long enough that no other word is one letter away, its doubled letters
    /// evened out.
    private nonisolated static func rough(_ word: String) -> String {
        let one = word.count > 4 ? singular(word) : word
        guard one.count >= 8 else { return one }
        return one.reduce(into: "") { out, letter in
            if out.last != letter {
                out.append(letter)
            }
        }
    }

    /// Whether every word of a choice is in his sentence, so a word of hers never becomes one of his.
    private nonisolated static func said(_ choice: String, in sentence: String) -> Bool {
        func words(_ text: String) -> [String] {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .split { !$0.isLetter && !$0.isNumber }.map { rough(String($0)) }
        }
        let has = Set(words(sentence))
        return words(choice).allSatisfy(has.contains)
    }

    /// A word a choice doesn't have yet becomes one of them, in the same change. One about money or his body turns the
    /// kind private, like a detail that is.
    private static func grow(_ field: ResolvedField, by word: String, on classDef: ClassDef, sentence: String?,
                             in transaction: inout Transaction) throws
    {
        let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isSecret(word), !holdsSecret(word) else { throw TrackRefusal(line: StartTracking.secretLine) }
        guard let own = classDef.ownFields?.first(where: { $0.id == field.id }), word.contains(where: \.isLetter),
              sentence.map({ said(word, in: $0) }) ?? true
        else { throw notAChoice(field) }
        guard word.count <= maxNameLength, own.enumOptions.count < maxGrownOptions else {
            throw TrackRefusal(line: "\(field.name) holds \(maxGrownOptions) short choices")
        }
        try transaction.addChoice(KindRules.capitalized(word), to: own, on: classDef)
        if isPrivate(choice: word, of: [classDef.name], in: transaction.store) {
            try PrivateKinds.mark(classDef, in: &transaction)
        }
    }

    /// "2", "2 cups" and "1,250.5 mi" lead with a number; "a few" does not.
    static func number(in text: String) -> Double? {
        guard let match = text.firstMatch(of: /^-?(?:\d{1,3}(?:,\d{3})+|\d+)?(?:\.\d+)?/) else { return nil }
        let value = Double(match.output.replacingOccurrences(of: ",", with: ""))
        guard let value, value.isFinite, abs(value) < 1e12 else { return nil }
        // "10:30" and "3/4" start with a number but are not one.
        let rest = text[match.range.upperBound...]
        guard rest.isEmpty || rest.first?.isLetter == true || [" ", "%", "°"].contains(rest.first) else { return nil }
        return value
    }

    static func date(in text: String, now: Date, calendar: Calendar) -> Date? {
        switch text.lowercased() {
        case "now", "today": return now
        case "yesterday": return calendar.date(byAdding: .day, value: -1, to: now)
        case "tomorrow": return calendar.date(byAdding: .day, value: 1, to: now)
        default: break
        }
        if let match = text.wholeMatch(of: /(\d{4})-(\d{2})-(\d{2})/),
           let year = Int(match.1), let month = Int(match.2), let day = Int(match.3)
        {
            let parts = DateComponents(year: year, month: month, day: day, hour: 12)
            // A day that doesn't exist (February 30) is refused, never rolled into the next month.
            guard let date = calendar.date(from: parts), calendar.component(.day, from: date) == day,
                  calendar.component(.month, from: date) == month else { return nil }
            return date
        }
        let local = Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day()
            .time(includingFractionalSeconds: false).timeSeparator(.colon)
        return (try? Date(text, strategy: .iso8601)) ?? (try? Date(text, strategy: local))
    }

    static func isBlank(_ words: String) -> Bool {
        words.allSatisfy(\.isWhitespace)
    }

    /// A moment with nothing in it but when, of a kind that keeps more than that. A kind that keeps only when is whole
    /// without a word more, and so is one with a name of its own.
    static func isBare(_ values: [String: String], title: String, of classDef: ClassDef) -> Bool {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard shape(of: classDef) == .entries, name.isEmpty || singular(name) == singular(classDef.name),
              details(of: classDef).contains(where: { $0.key != whenKey }) else { return false }
        return !values.contains { !isBlank($0.value) && field($0.key, of: classDef)?.key != whenKey }
    }

    /// Writes an entry's values on an object, refusing a field the kind doesn't have. A choice it doesn't have is added,
    /// when it is a word of his `sentence`.
    static func write(_ values: [String: String], on object: ObjectRecord, of classDef: ClassDef,
                      sentence: String? = nil, in transaction: inout Transaction) throws
    {
        // A blank means "not given", so it never wipes what is there.
        for (name, words) in values.sorted(by: { $0.key < $1.key }) where !isBlank(words) {
            guard var field = field(name, of: classDef) else {
                let names = details(of: classDef).map(\.name).joined(separator: ", ")
                throw TrackRefusal(line: "\(classDef.name) has no field called \(name), it has \(names)")
            }
            if field.kind == .choice, sameChoice(as: words, among: field.enumOptions) == nil
            {
                try grow(field, by: words, on: classDef, sentence: sentence, in: &transaction)
                field = self.field(name, of: classDef) ?? field
            }
            let value = try value(words, for: field, now: transaction.now, calendar: transaction.calendar)
            try transaction.set(field.key, to: value, on: object)
        }
    }

    /// One new object: a thing by its name, or a moment (named after its kind when he gave it none) with when.
    static func add(_ entry: TrackedEntry, to classDef: ClassDef, sentence: String? = nil,
                    in transaction: inout Transaction) throws -> ObjectRecord
    {
        let title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let shape = shape(of: classDef)
        guard shape == .entries || !title.isEmpty else {
            throw TrackRefusal(line: "Which \(classDef.name.lowercased())? It needs a name")
        }
        guard title.count <= RoomKit.maxText else { throw TrackRefusal(line: "A name holds \(RoomKit.maxText) characters") }
        guard !holdsSecret(title) else { throw TrackRefusal(line: StartTracking.secretLine) }
        let object = transaction.create(classDef, title: title.isEmpty ? classDef.name : KindRules.capitalized(title))
        try write(entry.values, on: object, of: classDef, sentence: sentence, in: &transaction)
        if shape == .entries, transaction.store.value(whenKey, of: object)?.dateValue == nil {
            try transaction.set(whenKey, to: .date(transaction.now), on: object)
        }
        return object
    }
}

/// The room a kind starts with, from its shape and its fields (sheet 396's table). It only ever reads: a room that may
/// write waits for his Allow, so a write is something he asks for later. He changes any of it by saying so.
public enum StarterRoom {
    /// `title` is the room's word ("Lent books"); `glyph` one of `RoomKit.glyphs`, or nil for none.
    @MainActor
    public static func patch(room: String, title: String, glyph: String?, classDef: ClassDef,
                             fields: [(field: TrackedField, key: String)], shape: TrackedShape,
                             color: String? = nil) -> RoomPatch
    {
        let kind = classDef.name
        var steps: [RoomPatch.Step] = [
            .init(op: "add", id: "title", kind: "title", place: "title", props: ["text": .string(title)]),
        ]
        func add(_ id: String, _ part: String, _ place: String, _ props: [String: RawJSON], bind: Bool = true) {
            steps.append(.init(op: "add", id: id, kind: part, place: place, props: props, bind: bind ? kind : nil))
        }
        var number: [String: RawJSON] = ["way": .string("block")]
        let numbers = fields.filter { $0.field.kind == .number }
        let day = fields.first { $0.field.kind == .date && $0.key != TrackedKind.whenKey }
        if shape == .things, let day {
            number["field"] = .string(day.key)
            number["agg"] = .string("days")
        } else if let lead = numbers.first(where: { $0.field.reads != .none }) ?? numbers.first {
            number["field"] = .string(lead.key)
            switch (shape, lead.field.reads) {
            case (.entries, .total):
                number["agg"] = .string("sum")
                number["span"] = .string("today")
            case (.entries, .average): number["agg"] = .string("avg")
            case (.entries, .none): number["agg"] = .string("latest")
            case (.things, _): number["agg"] = .string("max")
            }
        } else {
            number["agg"] = .string("count")
        }
        // The word under the unit: what he'd say it was.
        if let pick = fields.first(where: { [.choice, .text].contains($0.field.kind) })
            ?? fields.first(where: { $0.field.kind == .bool })
        {
            number["pick"] = .string(pick.key)
        }
        add("line", "line", "switcher", ["text": .string("{reading}")])
        add("number", "number", "keystone", number)
        add("caption", "line", "caption", ["text": .string("{figure}")])
        add("details", "list", "widget", ["way": .string("latest")])
        var doors: [String: RawJSON] = [:]
        if shape == .things, let more = fields.first(where: { $0.key != day?.key && $0.field.kind != .bool }) {
            // A door says one more thing about each: the first field the number doesn't already show.
            doors["summary"] = .string(more.key)
        }
        add("doors", "doors", "dial", doors)
        if let glyph, RoomKit.glyphs.contains(glyph) {
            add("glyph", "glyph", "glyph", ["symbol": .string(glyph)], bind: false)
        }
        if let color {
            steps.append(.init(op: "look", trait: "color", value: color))
        }
        return RoomPatch(room: room, say: "\(title), made", ops: steps)
    }

    /// The color a new thing takes: the one asked for when it is free, else the first free one (sheet 400).
    @MainActor
    public static func color(_ wanted: String?, in book: RoomBook) -> String {
        let made = book.rooms().sorted { $0.createdAt < $1.createdAt }.map { book.document(of: $0).color }
            .filter(RoomKit.madeColors.contains)
        let free = RoomKit.madeColors.filter { !made.contains($0) }
        if let wanted, free.contains(wanted) {
            return wanted
        }
        // All six used: they go round again, and never the same as the one beside it.
        return free.first ?? RoomKit.madeColors.min { left, right in
            let (a, b) = (made.lastIndex(of: left) ?? -1, made.lastIndex(of: right) ?? -1)
            return a < b
        } ?? "slate"
    }
}
