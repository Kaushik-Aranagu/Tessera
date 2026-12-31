import Foundation

public extension ObjectStore {
    /// Whether Tess kept this note to sort later: the inbox's quiet "To sort" label (`CreateNote.isKeptToSort`).
    func isKeptToSort(_ object: ObjectRecord) -> Bool {
        CreateNote.isKeptToSort(object, in: self)
    }
}

/// Notes (M2 slice 5): plain text with @ links to any object. "@Bench Press felt heavy" links the note to Bench
/// Press, so it shows in Bench Press's backlinks. Brackets take any name: "@[Push Day A]".
@MainActor
public struct NoteList {
    public let store: ObjectStore
    public let classes: [SystemCatalog.Key: ClassDef]

    public init(store: ObjectStore, classes: [SystemCatalog.Key: ClassDef]) {
        self.store = store
        self.classes = classes
    }

    /// Newest edit first.
    public func recent(limit: Int = 50) -> [ObjectRecord] {
        guard let noteClass = classes[.note] else { return [] }
        return Array(store.objects(of: noteClass).sorted { $0.updatedAt > $1.updatedAt }.prefix(limit))
    }

    /// Notes that link to an object, or to a class (through its class object), newest first.
    public func notes(about object: ObjectRecord) -> [ObjectRecord] {
        guard let noteClass = classes[.note] else { return [] }
        return store.backlinks(to: object)
            .filter { $0.classDef.map { store.isSubclass($0, ofClassID: noteClass.id) } == true }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    public func notes(about classDef: ClassDef) -> [ObjectRecord] {
        store.classObject(of: classDef).map(notes(about:)) ?? []
    }

    /// Objects an @ mention can name: every titled object (not soft-deleted) and every concrete class. A class
    /// with no class object yet gets one from `classObject` (the transaction's, so it's in the op log); reading
    /// without one links only class objects that exist.
    func resolve(_ name: String, classObject: ((ClassDef) -> ObjectRecord?)? = nil) -> ObjectRecord? {
        let needle = name.lowercased()
        if let classDef = store.allClasses().first(where: { $0.name.lowercased() == needle }) {
            return classObject?(classDef) ?? store.classObject(of: classDef)
        }
        return store.context.all(ObjectRecord.self)
            // A private note is never a mention's target: "@Private note" links nothing (board 0ad, PN-MENTION).
            .filter {
                !$0.isDeleted && !$0.isClassObject && $0.title.lowercased() == needle
                    && store.value("isPrivate", of: $0) != .bool(true)
            }
            .min { $0.createdAt < $1.createdAt }
    }

    /// The objects a body mentions, in order, without repeats. "@[Long Name]" or "@Name", trying the longest
    /// run of up to four words first so "@Bench Press felt heavy" finds Bench Press.
    public func mentions(in body: String) -> [ObjectRecord] {
        mentions(in: body, classObject: nil)
    }

    func mentions(in body: String, classObject: ((ClassDef) -> ObjectRecord?)?) -> [ObjectRecord] {
        var found: [ObjectRecord] = []
        var seen = Set<UUID>()
        func add(_ object: ObjectRecord?) {
            if let object, seen.insert(object.id).inserted {
                found.append(object)
            }
        }
        for match in body.matches(of: /@\[([^\]]+)\]/) {
            add(resolve(String(match.1), classObject: classObject))
        }
        for match in body.matches(of: /@([^\s@\[][^@\n]*)/) {
            // Trim punctuation from the candidate's ends only, so "@Mac & Cheese was great" finds "Mac & Cheese".
            let words = match.1.split(separator: " ").map(String.init)
            for count in stride(from: min(4, words.count), through: 1, by: -1) {
                let candidate = words.prefix(count).joined(separator: " ")
                    .trimmingCharacters(in: .punctuationCharacters)
                if let object = resolve(candidate, classObject: classObject) {
                    add(object)
                    break
                }
            }
        }
        return found
    }
}

/// Writes a note; its @ mentions become links (and backlinks on what it mentions).
public struct CreateNote: EngineAction {
    public static let descriptor = ActionDescriptor(name: "createNote", summary: "Write a note", parameters: [
        .init("body", .string, "The text; @Name links to things"),
        .init("title", .string, "Defaults to the first line", required: false),
        .init("on", .date, "The day it's about, for a log said afterwards", required: false),
    ])

    public var body: String
    public var title: String?
    /// The day it's about, for a log said afterwards ("watered plants sat"); nil is now.
    public var on: Date?
    /// A private note: its title is "Private note", its words stay in the body (secret words, Research 134).
    public var isPrivate: Bool?
    /// A phrase Tess couldn't read, kept to sort later (`TessRouter`): the inbox labels it "To sort". Not a tool
    /// parameter, so neither model can set it.
    public var toSort: Bool?

    public init(body: String, title: String? = nil, on: Date? = nil, isPrivate: Bool? = nil, toSort: Bool? = nil) {
        self.body = body
        self.title = title
        self.on = on
        self.isPrivate = isPrivate
        self.toSort = toSort
    }

    /// The note field that marks a phrase kept to sort later.
    public static let toSortField = "toSort"

    /// A note Tess kept because nothing could read the phrase (Product ruling, 6:10 PM PT Oct 19): the inbox shows a
    /// quiet "To sort" label on it. A deleted note is never to sort.
    @MainActor
    public static func isKeptToSort(_ object: ObjectRecord, in store: ObjectStore) -> Bool {
        !object.isDeleted && store.value(toSortField, of: object) == .bool(true)
    }

    public func apply(_ transaction: inout Transaction) throws -> ObjectRecord {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw ActionError.invalidArguments(action: Self.descriptor.name, reason: "the note is empty")
        }
        // A Claude key never becomes a note (QA B1, backups review): it would ride in every backup and iCloud copy.
        guard !looksLikeClaudeKey(text), !(title.map(looksLikeClaudeKey) ?? false) else {
            throw ActionError.invalidArguments(action: Self.descriptor.name, reason: "refused: looksLikeKey")
        }
        // A line with a secret word, money or a body fact is private whoever writes it: the model and Claude never get
        // to title it (board 0aa and 0ai).
        let isPrivate = isPrivate == true || Self.isPrivateText(text, store: transaction.store)
        let note = try transaction.create(transaction.classDef(.note),
                                          title: isPrivate ? SecretWords.title : title ?? Self.firstLine(text))
        try transaction.set("body", to: .text(text), on: note)
        if toSort == true {
            try transaction.set(Self.toSortField, to: .bool(true), on: note)
        }
        if isPrivate {
            try transaction.set("isPrivate", to: .bool(true), on: note)
        } else {
            try transaction.linkMentions(of: note, body: text)
        }
        if let on {
            note.createdAt = on
        }
        return note
    }

    @MainActor
    static func isPrivateText(_ text: String, store: ObjectStore) -> Bool {
        SecretWords.mentions(text) || PrivateFacts.isWalled(text, lastWeightKg: BodyWeight.lastKg(in: store))
    }

    static func firstLine(_ text: String) -> String {
        let line = text.split(separator: "\n").first.map(String.init) ?? text
        return line.count > 60 ? String(line.prefix(59)) + "…" : line
    }

    public func summary(in store: ObjectStore) -> String {
        isPrivate == true || Self.isPrivateText(body, store: store) ? SecretWords.title : "Noted"
    }
}

/// Changes a note's text (and so its links) or title.
public struct EditNote: EngineAction {
    public static let descriptor = ActionDescriptor(name: "editNote", summary: "Change a note", parameters: [
        .init("note", .object, "The note"),
        .init("body", .string, "New text", required: false),
        .init("title", .string, "New title", required: false),
    ])

    public var note: UUID
    public var body: String?
    public var title: String?

    public init(note: UUID, body: String? = nil, title: String? = nil) {
        self.note = note
        self.body = body
        self.title = title
    }

    public func apply(_ transaction: inout Transaction) throws {
        let note = try transaction.object(note, is: .note)
        guard !(body.map(looksLikeClaudeKey) ?? false), !(title.map(looksLikeClaudeKey) ?? false) else {
            throw ActionError.invalidArguments(action: Self.descriptor.name, reason: "refused: looksLikeKey")
        }
        // A private note stays private, and a code added to a plain note makes it private (QA F1 on #422): the title
        // stays "Private note" and nothing is linked from its words.
        let wasPrivate = transaction.store.value("isPrivate", of: note) == .bool(true)
        // The same one check as CreateNote: a secret word, money or a body fact (a weigh-in) added in an edit (G607).
        let store = transaction.store
        let isPrivate = wasPrivate || body.map { CreateNote.isPrivateText($0, store: store) } == true
            || title.map { CreateNote.isPrivateText($0, store: store) } == true
        if isPrivate {
            if !wasPrivate {
                try transaction.set("isPrivate", to: .bool(true), on: note)
                try transaction.setLinks("about", on: note, to: [])
            }
            if let body {
                try transaction.set("body", to: .text(body), on: note)
            }
            if note.title != SecretWords.title {
                transaction.setTitle(SecretWords.title, on: note)
            }
            return
        }
        if let body {
            // A note he joined by hand is in no words, so new words must not drop it.
            let list = NoteList(store: store, classes: transaction.classes)
            let linked = store.linkedObjects("about", of: note).filter { list.isNote($0) }
            let named = linked.isEmpty ? []
                : Set(list.mentions(in: store.value("body", of: note)?.stringValue ?? "").map(\.id))
            try transaction.set("body", to: .text(body), on: note)
            try transaction.linkMentions(of: note, body: body, keeping: linked.filter { !named.contains($0.id) })
        }
        if let title {
            transaction.setTitle(title, on: note)
        }
    }

    public func summary(in store: ObjectStore) -> String {
        store.object(id: note).map { store.value("isPrivate", of: $0) == .bool(true) } == true
            ? SecretWords.title : "Note updated"
    }
}

extension Transaction {
    mutating func linkMentions(of note: ObjectRecord, body: String, keeping: [ObjectRecord] = []) throws {
        var created: [ClassDef] = []
        let store = store
        // First pass: which classes need a class object; create those through this transaction, then link.
        _ = NoteList(store: store, classes: classes).mentions(in: body) { classDef in
            if store.classObject(of: classDef) == nil {
                created.append(classDef)
            }
            return nil
        }
        for classDef in created {
            ensureClassObject(of: classDef)
        }
        let mentioned = NoteList(store: store, classes: classes).mentions(in: body)
        try setLinks("about", on: note, to: mentioned + keeping.filter { kept in
            !mentioned.contains { $0.id == kept.id }
        })
    }

    /// A class's class object, created in this transaction (so undo removes it) when it's missing.
    @discardableResult
    mutating func ensureClassObject(of classDef: ClassDef) -> ObjectRecord {
        if let existing = store.classObject(of: classDef) {
            return existing
        }
        let object = create(classDef, title: classDef.name)
        object.isClassObject = true
        store.invalidateCaches()
        return object
    }
}
