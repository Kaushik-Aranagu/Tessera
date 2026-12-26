import Foundation

// startTracking and logThing: "track my coffee, how many cups and what kind" makes the kind, its fields, its room and
// its first entry in one op group, so one Undo takes all of it back. "Two cups, a flat white" adds the next one.

/// Makes a kind of thing out of what he said: a class of his own with typed fields, the room it starts with, and
/// anything he already told her.
public struct StartTracking: EngineAction {
    public struct Output: Sendable {
        public let kind: UUID
        public let room: UUID
        /// The room the kind landed in, by the name `RoomBook` finds it by.
        public let roomName: String
        public let title: String
        public let entries: [UUID]
        /// His words that decided something, in the order he said them, and the place each one goes to.
        public let found: [FoundWord]
        /// He named more details than one thing keeps: the ones left out.
        public let left: [String]
    }

    /// A word of his and the place in the room it became.
    public struct FoundWord: Equatable, Sendable {
        public let word: String
        public let place: String
    }

    public static let descriptor = ActionDescriptor(
        name: "startTracking", summary: "Start keeping track of a new kind of thing",
        parameters: [
            .init("kind", .string, "One of them, e.g. Coffee or Plant"),
            .init("title", .string, "The room's title, e.g. Coffee or Plants"),
            .init("shape", .string, "things or entries"),
            .init("fields", .json, "name, kind, unit, options and reads"),
            .init("first", .json, "What he already said: a title and values by field name"),
            .init("glyph", .string, "One of the room kit's symbols", required: false),
            .init("color", .string, "One of the room colors for things he makes", required: false),
            .init("sentence", .string, "What he said", required: false),
        ],
        isOfferedToModel: false
    )

    /// The room he says new things in. It stays the empty one: what he makes gets a room of its own (sheet 395).
    public static let chartRoom = "Chart room"

    public var kind: String
    public var title: String
    public var shape: TrackedShape
    public var fields: [TrackedField]
    public var first: [TrackedEntry]
    public var glyph: String?
    public var color: String?
    public var sentence: String?

    public init(kind: String, title: String, shape: TrackedShape, fields: [TrackedField], first: [TrackedEntry] = [],
                glyph: String? = nil, color: String? = nil, sentence: String? = nil)
    {
        self.kind = kind
        self.title = title
        self.shape = shape
        self.fields = fields
        self.first = first
        self.glyph = glyph
        self.color = color
        self.sentence = sentence
    }

    public func apply(_ transaction: inout Transaction) throws -> Output {
        do {
            return try make(&transaction)
        } catch let refusal as TrackRefusal {
            throw ActionError.invalidArguments(action: Self.descriptor.name, reason: refusal.line)
        }
    }

    @MainActor
    private func make(_ transaction: inout Transaction) throws -> Output {
        let store = transaction.store
        let name = try Self.name(kind, in: store)
        let shownTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let roomTitle = try shownTitle.isEmpty ? name : Self.name(shownTitle, in: store)
        if let taken = store.allClasses().first(where: { TrackedKind.singular($0.name) == TrackedKind.singular(name) }) {
            throw TrackRefusal(line: TrackedKind.isHis(taken) ? "\(taken.name) is already here, so add to it instead"
                : "Tessera already keeps \(roomTitle.lowercased())")
        }
        let (checked, left) = try Self.checked(fields, shape: shape, in: store)
        guard first.count <= Self.maxFirst else {
            throw TrackRefusal(line: "That's more than \(Self.maxFirst) at once")
        }

        let thing = try transaction.classDef(.thing)
        let classDef = transaction.createClass(name: name, parent: thing, symbolName: glyph.flatMap { symbol in
            RoomKit.glyphs.contains(symbol) ? symbol : nil
        } ?? thing.symbolName, colorRole: thing.colorRole)
        var made: [(field: TrackedField, key: String)] = []
        for (field, key) in checked {
            let def = try transaction.createField(field.name, kind: field.kind, on: classDef, key: key,
                                                  unit: field.unit, options: field.options)
            made.append((field, def.key))
        }
        let entries = try first.map { try TrackedKind.add($0, to: classDef, in: &transaction).id }

        let landed = try starter(classDef, title: roomTitle, fields: made, in: &transaction)
        return Output(kind: classDef.id, room: landed.id, roomName: landed.name, title: roomTitle, entries: entries,
                      found: found(made), left: left)
    }

    /// Only words he really said fly, each once, and only as whole words.
    private func found(_ fields: [(field: TrackedField, key: String)]) -> [FoundWord] {
        let said = (sentence ?? "").lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let lead = fields.first { $0.field.kind == .number }?.key
        var out: [(index: Int, word: FoundWord)] = []
        func add(_ word: String?, _ place: String) {
            guard let word = word?.lowercased(), let index = said.firstIndex(of: word),
                  !out.contains(where: { $0.index == index }) else { return }
            out.append((index, FoundWord(word: word, place: place)))
        }
        for word in said where TrackedKind.singular(word) == TrackedKind.singular(kind) {
            add(word, "title")
        }
        for (field, key) in fields {
            add(field.word, key == lead ? "keystone" : "widget")
        }
        return out.sorted { $0.index < $1.index }.map(\.word)
    }

    static let maxFirst = 20

    /// A name he said, tidied; refused when it is a secret, money or a body fact, or too long to be a title.
    @MainActor
    private static func name(_ said: String, in store: ObjectStore) throws -> String {
        let name = KindRules.capitalized(said.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !name.isEmpty else { throw TrackRefusal(line: "It needs a name") }
        guard name.count <= TrackedKind.maxNameLength, !name.contains("."), !name.lowercased().contains(" where ")
        else { throw TrackRefusal(line: "That name is too long, or has a mark a name can't hold") }
        guard !TrackedKind.isSecret(name) else { throw TrackRefusal(line: secretLine) }
        guard !TrackedKind.isWalled(name, in: store) else { throw TrackRefusal(line: wallLine) }
        return name
    }

    /// Money, body facts and secrets have their own rooms and their own rules about where they may go. A kind he makes
    /// can't carry those yet, so it is refused rather than kept with fewer walls.
    public static let wallLine = "Money and health have their own rooms, so I can't keep that as a new kind yet"
    public static let secretLine = "I can't keep that here"

    /// His fields with their keys, checked. The object's own name is never a field, and a moment always has its when.
    @MainActor
    private static func checked(_ fields: [TrackedField], shape: TrackedShape, in store: ObjectStore) throws
        -> (kept: [(TrackedField, String)], left: [String])
    {
        var out: [(TrackedField, String)] = []
        var left: [String] = []
        for raw in fields {
            var field = raw
            field.name = KindRules.capitalized(field.name.trimmingCharacters(in: .whitespacesAndNewlines))
            var key = KindRules.key(for: field.name)
            guard !["name", "title"].contains(key.lowercased()) else { continue }
            guard !key.isEmpty, field.name.count <= TrackedKind.maxNameLength else {
                throw TrackRefusal(line: "Each thing to note needs a short name")
            }
            guard !TrackedKind.isSecret(field.name) else { throw TrackRefusal(line: secretLine) }
            guard !TrackedKind.isWalled(field.name, in: store) else { throw TrackRefusal(line: wallLine) }
            guard TrackedKind.fieldKinds.contains(field.kind) else {
                throw TrackRefusal(line: "\(field.name) can be words, a number, yes or no, a date or a choice")
            }
            field.unit = field.unit?.trimmingCharacters(in: .whitespacesAndNewlines)
            if field.unit?.isEmpty == true || field.kind != .number {
                field.unit = nil
            }
            field.options = try options(of: field)
            if field.kind != .number {
                field.reads = .none
            }
            // The first date of a moment is when it happened.
            if shape == .entries, field.kind == .date, !out.contains(where: { $0.1 == TrackedKind.whenKey }) {
                key = TrackedKind.whenKey
            } else if key == TrackedKind.whenKey || key == KindRules.sourceNoteKey || TrackedKind.roomWords.contains(key) {
                key += "Value"
            }
            guard !out.contains(where: { $0.1.lowercased() == key.lowercased() }) else { continue }
            guard out.count < TrackedKind.maxFields else {
                left.append(field.name)
                continue
            }
            out.append((field, key))
        }
        if shape == .entries, !out.contains(where: { $0.1 == TrackedKind.whenKey }) {
            out.append((TrackedField(name: "When", kind: .date), TrackedKind.whenKey))
        }
        return (out, left)
    }

    private static func options(of field: TrackedField) throws -> [String] {
        guard field.kind == .choice else { return [] }
        var options: [String] = []
        for raw in field.options {
            let option = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !option.isEmpty, !options.contains(where: { $0.caseInsensitiveCompare(option) == .orderedSame }) {
                options.append(option)
            }
        }
        guard (2 ... TrackedKind.maxOptions).contains(options.count),
              options.allSatisfy({ $0.count <= TrackedKind.maxNameLength })
        else { throw TrackRefusal(line: "\(field.name) needs 2 to \(TrackedKind.maxOptions) short choices") }
        return options
    }

    /// The starter room, always the kind's own, written through the validator every room goes through.
    @MainActor
    private func starter(_ classDef: ClassDef, title: String, fields: [(field: TrackedField, key: String)],
                         in transaction: inout Transaction) throws -> (id: UUID, name: String)
    {
        let book = RoomBook(store: transaction.store, classes: transaction.classes)
        let name = Self.free([title, "\(title) room"], in: book)
        let document = RoomDocument(name: name)
        let patch = StarterRoom.patch(room: name, title: title, glyph: glyph, classDef: classDef, fields: fields,
                                      shape: shape, color: StarterRoom.color(color, in: book))
        switch RoomPatchValidator(store: transaction.store, classes: transaction.classes)
            .validate(patch, against: document)
        {
        case let .refused(reason):
            throw TrackRefusal(line: reason)
        case let .ok(after, _):
            let made = try transaction.create(transaction.classDef(.room), title: name)
            try PatchRoom.write(after, over: document, on: made, in: &transaction)
            return (made.id, name)
        }
    }

    @MainActor
    private static func free(_ names: [String], in book: RoomBook) -> String {
        let taken = Set(book.allRooms().map { $0.title.lowercased() })
        if let name = names.first(where: { !taken.contains($0.lowercased()) }) {
            return name
        }
        var number = 2
        while taken.contains("\(names[0]) \(number)".lowercased()) {
            number += 1
        }
        return "\(names[0]) \(number)"
    }

    public func summary(in _: ObjectStore) -> String {
        "Started tracking"
    }

    public func summary(in _: ObjectStore, output: Output) -> String {
        RoomHistory.note(room: output.roomName, sentence: sentence ?? "\(output.title), made")
    }

    public func receipt(in _: ObjectStore, output: Output) -> String? {
        "\(output.title), made"
    }
}

/// Adds to a kind he made, or changes one of its things: "two cups, a flat white", "I watered the fern".
public struct LogThing: EngineAction {
    public struct Output: Sendable {
        public let object: UUID
        public let kind: UUID
        public let isNew: Bool
    }

    public static let descriptor = ActionDescriptor(
        name: "logThing", summary: "Add to a kind of thing he made, or change one",
        parameters: [
            .init("kind", .string, "The kind, e.g. Coffee"),
            .init("thing", .string, "Its name, e.g. Fern; may be empty for a moment"),
            .init("values", .json, "Values by field name"),
        ],
        isOfferedToModel: false
    )

    public var kind: String
    public var thing: String
    public var values: [String: String]

    public init(kind: String, thing: String = "", values: [String: String] = [:]) {
        self.kind = kind
        self.thing = thing
        self.values = values
    }

    public func apply(_ transaction: inout Transaction) throws -> Output {
        do {
            return try log(&transaction)
        } catch let refusal as TrackRefusal {
            throw ActionError.invalidArguments(action: Self.descriptor.name, reason: refusal.line)
        }
    }

    @MainActor
    private func log(_ transaction: inout Transaction) throws -> Output {
        let store = transaction.store
        guard let classDef = TrackedKind.named(kind, in: store) else {
            throw TrackRefusal(line: "You don't keep track of \(kind.lowercased()) yet")
        }
        // A thing he names is the one he has; a moment is always a new one.
        if TrackedKind.shape(of: classDef) == .things, let object = try existing(of: classDef, in: store) {
            guard !values.isEmpty else { throw TrackRefusal(line: "\(object.title) is already here") }
            try TrackedKind.write(values, on: object, of: classDef, in: &transaction)
            return Output(object: object.id, kind: classDef.id, isNew: false)
        }
        let object = try TrackedKind.add(TrackedEntry(title: thing, values: values), to: classDef, in: &transaction)
        return Output(object: object.id, kind: classDef.id, isNew: true)
    }

    /// The one thing he means: its whole name, else the only one whose name has every word he said ("the fern").
    @MainActor
    private func existing(of classDef: ClassDef, in store: ObjectStore) throws -> ObjectRecord? {
        let asked = thing.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !asked.isEmpty else { return nil }
        let all = store.objects(of: classDef)
        let exact = all.filter { $0.title.lowercased() == asked }
        if let only = exact.first, exact.count == 1 {
            return only
        }
        func words(_ text: String) -> Set<String> {
            Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
                .subtracting(["the", "a", "an", "my"])
        }
        let said = words(asked)
        let near = exact.isEmpty ? all.filter { !said.isEmpty && said.isSubset(of: words($0.title)) } : exact
        guard near.count <= 1 else { throw TrackRefusal(line: "More than one \(classDef.name.lowercased()) like that") }
        return near.first
    }

    public func summary(in _: ObjectStore) -> String {
        "Added to something he tracks"
    }

    public func receipt(in store: ObjectStore, output: Output) -> String? {
        guard let object = store.object(id: output.object) else { return nil }
        let name = ObjectPrivacy.shownLabel(of: object, in: store, classes: PrivateWords.systemClasses(in: store.context))
            ?? object.title
        return output.isNew ? "\(name), added" : "\(name), updated"
    }
}
