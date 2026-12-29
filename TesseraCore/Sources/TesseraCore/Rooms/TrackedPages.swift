import Foundation

/// The doors of a room he made (sheet 397): one for each pick, newest first, then every one of them, then what it
/// keeps. Read from his things at draw time; a door's rows are read only when it is open.
@MainActor
public struct TrackedPages {
    public enum DoorKind: Equatable, Sendable {
        /// The ones he called this ("Flat white").
        case pick(String)
        /// One thing of its own ("Fern"), for a kind with no pick.
        case thing(UUID)
        case every
        case keeps
    }

    public struct Door: Equatable, Sendable, Identifiable {
        public let id: String
        public let kind: DoorKind
        public let name: String
        /// Up to three short facts, the first the one that matters.
        public let lines: [String]
    }

    public struct Row: Equatable, Sendable, Identifiable {
        public let id: UUID
        public let title: String
        public let value: String
        public let unit: String
        public let sub: String
        public let isPrivate: Bool
    }

    /// One thing it keeps about each.
    public struct Keep: Equatable, Sendable, Identifiable {
        public var id: String {
            key
        }

        public let key: String
        public let name: String
        /// "a number, in miles", "hot or iced".
        public let hint: String
        public let isOut: Bool
        /// When a moment happened is kept for every one.
        public let canGo: Bool
        /// How many hold a value, of how many there are.
        public let said: Int
        public let count: Int
        /// The last few things he said for it, newest first, each once.
        public let recent: [String]
    }

    public nonisolated static let maxPicks = 12
    public nonisolated static let everyID = "every"
    public nonisolated static let keepsID = "keeps"

    private let reader: TrackedReader
    private let rows: [RoomBind.Row]

    /// Nil for a room that doesn't lead with a block.
    public init?(_ document: RoomDocument, bind: RoomBind) {
        guard let part = TrackedReading.lead(in: document), let name = part.bind, let classDef = bind.classDef(for: name)
        else { return nil }
        reader = TrackedReader(part: part, title: document.part("title")?.text("text") ?? classDef.name,
                               classDef: classDef, bind: bind)
        rows = reader.rows
    }

    /// The kind it keeps, by name.
    public var kind: String {
        reader.classDef.name
    }

    /// The kind's own class, for the page that lists all of them.
    public var kindID: UUID {
        reader.classDef.id
    }

    public var doors: [Door] {
        var out: [Door] = []
        if !rows.isEmpty {
            if reader.pickField != nil {
                out += picks.prefix(Self.maxPicks).map { pick in
                    Door(id: "pick:" + pick.name.lowercased(), kind: .pick(pick.name), name: pick.name,
                         lines: lines(pick.rows))
                }
            } else if !reader.isEntries {
                out += rows.prefix(Self.maxPicks).map { row in
                    Door(id: "thing:" + row.id.uuidString, kind: .thing(row.id), name: row.title,
                         lines: [figure(reader.rank(row))].filter { !$0.isEmpty })
                }
            }
            out.append(Door(id: Self.everyID, kind: .every, name: "Every \(kind.lowercased())", lines: lines(rows)))
        }
        out.append(Door(id: Self.keepsID, kind: .keeps, name: "What it keeps",
                        lines: Array(reader.fields.map(\.name).prefix(3))))
        return out
    }

    /// What a door opens on, in the room's order.
    public func rows(of door: Door) -> [Row] {
        switch door.kind {
        case let .pick(name): (picks.first { $0.name == name }?.rows ?? []).map { row($0, under: name) }
        case .every: rows.map { row($0, under: nil) }
        case .thing, .keeps: []
        }
    }

    public var keeps: [Keep] {
        let out = TrackedKind.takenOut(reader.part)
        return reader.allFields.map { field in
            let said = rows.compactMap { reader.words(field, in: $0) }
            var recent: [String] = []
            for words in said where recent.count < 5 && !recent.contains(words) {
                recent.append(words)
            }
            return Keep(key: field.key, name: field.name, hint: hint(field), isOut: out.contains(field.key),
                        canGo: field.key != TrackedKind.whenKey, said: said.count, count: rows.count, recent: recent)
        }
    }

    // MARK: Words

    private var picks: [(name: String, rows: [RoomBind.Row])] {
        var order: [String] = []
        var found: [String: (name: String, rows: [RoomBind.Row])] = [:]
        for row in rows {
            guard let name = reader.words(reader.pickField, in: row) else { continue }
            let key = name.lowercased()
            if found[key] == nil {
                order.append(key)
            }
            found[key, default: (name, [])].rows.append(row)
        }
        return order.compactMap { found[$0] }
    }

    private func lines(_ rows: [RoomBind.Row]) -> [String] {
        guard reader.isEntries else { return Array(rows.map(\.title).prefix(3)) }
        let numbers = reader.leadField.map { lead in rows.compactMap { $0.number(lead.key) } } ?? []
        let many = rows.count == 1 ? "Once" : "\(rows.count) times"
        let first = reader.agg == "sum" && !numbers.isEmpty ? figure(numbers.reduce(0, +)) : many
        return [first, rows.first.map { "Last one \(reader.moment(reader.when($0)))" }].compactMap(\.self)
    }

    /// "4 cups", or nothing.
    private func figure(_ value: Double?) -> String {
        guard let value else { return "" }
        return "\(TrackedReading.figure(value)) \(unit(value))"
    }

    private func unit(_ value: Double) -> String {
        reader.agg == "days" ? (value == 1 ? "day" : "days") : reader.unit(for: value, lead: reader.leadField)
    }

    private func row(_ row: RoomBind.Row, under pick: String?) -> Row {
        guard !row.isPrivate else {
            return Row(id: row.id, title: row.title, value: "", unit: "", sub: "", isPrivate: true)
        }
        let value = reader.isEntries ? reader.leadField.flatMap { row.number($0.key) } : reader.rank(row)
        let own = row.title == kind ? nil : row.title
        let said = pick == nil ? reader.words(reader.pickField, in: row) : nil
        let title: String
        var sub: String?
        if reader.isEntries {
            let time = reader.moment(reader.when(row))
            title = said ?? own.flatMap { $0 == pick ? nil : $0 } ?? time
            sub = title == time ? nil : time
        } else {
            title = row.title
            sub = said
        }
        return Row(id: row.id, title: title, value: value.map(TrackedReading.figure) ?? "",
                   unit: value.map(unit) ?? "", sub: sub ?? "", isPrivate: false)
    }

    private func hint(_ field: ResolvedField) -> String {
        if field.kind == .number, let unit = reader.ownUnit(field) {
            return "a number, in \(unit)"
        }
        guard field.kind == .choice, field.enumOptions.count > 1 else { return reader.hint(field) }
        let options = field.enumOptions.map { $0.lowercased() }
        return options.count > 4 ? "one of \(options.count) words"
            : options.dropLast().joined(separator: ", ") + " or " + options[options.count - 1]
    }
}

extension TrackedKind {
    /// The fields he took out of a room, by key. What they hold is kept.
    static func takenOut(_ part: RoomPart) -> Set<String> {
        guard case let .array(keys)? = part.props["out"] else { return [] }
        return Set(keys.compactMap { key in
            if case let .string(text) = key {
                text
            } else {
                nil
            }
        })
    }
}

/// Changes what a kind of his keeps: "note the size too", "stop asking for the kind", "call cups mugs". A new name
/// changes nothing he said. Something taken out is only put
/// away: what he said for it stays with each one and comes back with it.
public struct ChangeKeeps: EngineAction {
    public struct Output: Equatable, Sendable {
        public let kind: UUID
        public let roomName: String
        /// "Size, added".
        public let say: String
    }

    /// A field and what he calls it from now on.
    public struct Rename: Codable, Equatable, Sendable {
        public var field: String
        public var name: String

        public init(_ field: String, to name: String) {
            self.field = field
            self.name = name
        }
    }

    public static let descriptor = ActionDescriptor(
        name: "changeKeeps", summary: "Change what a kind of thing he made keeps",
        parameters: [
            .init("kind", .string, "The kind, e.g. Coffee"),
            .init("add", .json, "Fields to add: name, kind, unit and options"),
            .init("out", .json, "Names of fields to take out"),
            .init("back", .json, "Names of fields to put back"),
            .init("rename", .json, "Fields to rename: field and name", required: false),
            .init("sentence", .string, "What he said", required: false),
        ],
        isOfferedToModel: false
    )

    public var kind: String
    public var add: [TrackedField]
    public var out: [String]
    public var back: [String]
    public var rename: [Rename]
    public var sentence: String?

    public init(kind: String, add: [TrackedField] = [], out: [String] = [], back: [String] = [],
                rename: [Rename] = [], sentence: String? = nil)
    {
        self.kind = kind
        self.add = add
        self.out = out
        self.back = back
        self.rename = rename
        self.sentence = sentence
    }

    public func apply(_ transaction: inout Transaction) throws -> Output {
        do {
            return try change(&transaction)
        } catch let refusal as TrackRefusal {
            throw ActionError.invalidArguments(action: Self.descriptor.name, reason: refusal.line)
        }
    }

    @MainActor
    private func change(_ transaction: inout Transaction) throws -> Output {
        let store = transaction.store
        guard let classDef = TrackedKind.named(kind, in: store) else {
            throw TrackRefusal(line: "You don't keep track of \(kind.lowercased()) yet")
        }
        let book = RoomBook(store: store, classes: transaction.classes)
        guard let (room, before, lead) = Self.room(of: classDef, in: book) else {
            throw TrackRefusal(line: "\(classDef.name) has no room of its own to change")
        }
        var taken = TrackedKind.takenOut(lead)
        var said: [String] = []
        // Renames go first, so the rest of his sentence can use either name.
        for change in rename {
            try said.append(Self.rename(change, of: classDef, in: &transaction))
        }
        for name in out {
            let field = try Self.field(name, of: classDef)
            guard field.key != TrackedKind.whenKey else { throw TrackRefusal(line: "When is kept for every one") }
            taken.insert(field.key)
            said.append("\(field.name), taken out")
        }
        for name in back {
            let field = try Self.field(name, of: classDef)
            taken.remove(field.key)
            said.append("\(field.name), back")
        }
        var part = lead
        // Checked as a thing's fields, so a date he adds is never taken for when it happened.
        let (checked, left) = try StartTracking.checked(add, shape: .things)
        // Said of what he adds or renames, never of what he takes out.
        var turnsPrivate = !(add.isEmpty && rename.isEmpty) && (sentence.map(TrackedKind.saysMoneyOrBody) ?? false)
            || checked.contains { TrackedKind.isPrivate($0.0, of: [classDef.name], in: store) }
            || rename.contains { TrackedKind.isWalled($0.name, in: store) }
        turnsPrivate = turnsPrivate && !PrivateKinds.holds(classDef)
        for (field, key) in checked {
            if let has = Self.sameField(as: field.name, of: classDef) {
                // One he took out comes back with what it held.
                guard taken.remove(has.key) != nil else {
                    throw TrackRefusal(line: "\(classDef.name) already keeps \(has.name.lowercased())")
                }
                said.append("\(has.name), back")
                continue
            }
            let made = try transaction.createField(field.name, kind: field.kind, on: classDef, key: key,
                                                   unit: field.unit, options: field.options)
            said.append("\(field.name), added")
            // The first word it keeps goes under the number.
            if part.text("pick") == nil, [.choice, .text].contains(field.kind) {
                part.props["pick"] = .string(made.key)
            }
        }
        guard !said.isEmpty else { throw TrackRefusal(line: Self.emptyLine) }
        if turnsPrivate {
            try PrivateKinds.mark(classDef, in: &transaction)
        }
        let kept = TrackedKind.details(of: classDef).filter { $0.key != TrackedKind.whenKey && !taken.contains($0.key) }
        guard left.isEmpty, kept.count <= TrackedKind.maxFields || add.isEmpty && back.isEmpty else {
            throw TrackRefusal(line: "\(classDef.name) keeps \(TrackedKind.maxFields) things at most, take one out first")
        }
        part.props["out"] = taken.isEmpty ? nil : .array(taken.sorted().map { .string($0) })
        var after = before
        after.parts = before.parts.map { $0.id == part.id ? part : $0 }
        try PatchRoom.write(after, over: before, on: room, in: &transaction)
        let say = said.count == 1 ? said[0] : "\(classDef.name), changed"
        // What he has kept so far leaves Home with it, so it says so.
        return Output(kind: classDef.id, roomName: room.title,
                      say: turnsPrivate ? "\(say), and \(classDef.name.lowercased()) is off Home now" : say)
    }

    /// She asked for a change and named none.
    public static let emptyLine = "Say what to add, rename or take out"

    /// The new name is held to the same words as a new field's.
    @MainActor
    private static func rename(_ change: Rename, of classDef: ClassDef, in transaction: inout Transaction) throws
        -> String
    {
        let field = try field(change.field, of: classDef)
        let name = KindRules.capitalized(change.name.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !KindRules.key(for: name).isEmpty, name.count <= TrackedKind.maxNameLength,
              !["name", "title"].contains(name.lowercased())
        else { throw TrackRefusal(line: "\(field.name) needs a short name of its own") }
        guard !TrackedKind.isSecret(name) else { throw TrackRefusal(line: StartTracking.secretLine) }
        guard name != field.name else { throw TrackRefusal(line: "It's called \(name.lowercased()) already") }
        guard let own = (classDef.ownFields ?? []).first(where: { $0.key == field.key }) else {
            throw TrackRefusal(line: "\(field.name) can't be renamed")
        }
        do {
            try transaction.renameField(own, on: classDef, to: name)
        } catch ActionError.fieldNameTaken {
            throw TrackRefusal(line: "\(classDef.name) already keeps \(name.lowercased())")
        }
        return "\(field.name) is now \(name.lowercased())"
    }

    /// The field that already is what he asks to add. One he renamed away from that word isn't.
    @MainActor
    private static func sameField(as name: String, of classDef: ClassDef) -> ResolvedField? {
        guard let field = TrackedKind.field(name, of: classDef) else { return nil }
        let wasRenamed = KindRules.key(for: field.name).lowercased() != field.key.lowercased()
        return wasRenamed && field.name.caseInsensitiveCompare(name) != .orderedSame ? nil : field
    }

    @MainActor
    private static func field(_ name: String, of classDef: ClassDef) throws -> ResolvedField {
        guard let field = TrackedKind.field(name, of: classDef) else {
            throw TrackRefusal(line: "\(classDef.name) doesn't keep \(name.lowercased())")
        }
        return field
    }

    @MainActor
    private static func room(of classDef: ClassDef, in book: RoomBook) -> (ObjectRecord, RoomDocument, RoomPart)? {
        for room in book.rooms() {
            let document = book.document(of: room)
            if let lead = TrackedReading.lead(in: document), let bind = lead.bind,
               RoomDocument.className(of: bind).caseInsensitiveCompare(classDef.name) == .orderedSame
            {
                return (room, document, lead)
            }
        }
        return nil
    }

    public func summary(in _: ObjectStore) -> String {
        "Changed what a kind keeps"
    }

    public func summary(in store: ObjectStore, output: Output) -> String {
        RoomHistory.note(room: output.roomName, sentence: sentence ?? output.say, in: store)
    }

    public func receipt(in store: ObjectStore, output: Output) -> String? {
        store.classDef(id: output.kind).map(PrivateKinds.holds) == true ? nil : output.say
    }
}
