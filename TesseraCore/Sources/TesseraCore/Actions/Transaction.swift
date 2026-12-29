import Foundation

/// The write surface inside one action. Every change goes through here, applies to the store immediately and
/// is recorded as an `Op`, so the whole action can be undone, redone or rolled back if it throws halfway.
@MainActor
public struct Transaction {
    public let store: ObjectStore
    public let classes: [SystemCatalog.Key: ClassDef]
    public private(set) var ops: [Op] = []
    /// The engine's clock and calendar when this action started (not `Date.now`: the app and the test world set
    /// theirs).
    public let now: Date
    public let calendar: Calendar

    public init(store: ObjectStore, classes: [SystemCatalog.Key: ClassDef], now: Date = .now,
                calendar: Calendar = .current)
    {
        self.store = store
        self.classes = classes
        self.now = now
        self.calendar = calendar
    }

    // MARK: Lookup

    public func object(_ id: UUID) throws -> ObjectRecord {
        guard let object = store.object(id: id), !object.isDeleted else { throw ActionError.objectNotFound(id) }
        return object
    }

    public func object(_ id: UUID, is key: SystemCatalog.Key) throws -> ObjectRecord {
        let object = try object(id)
        guard let expected = classes[key], let classDef = object.classDef,
              store.isSubclass(classDef, ofClassID: expected.id)
        else { throw ActionError.wrongClass(id, expected: key.rawValue) }
        return object
    }

    public func classDef(_ key: SystemCatalog.Key) throws -> ClassDef {
        guard let classDef = classes[key] else { throw ActionError.missingSystemClass(key.rawValue) }
        return classDef
    }

    // MARK: Writes

    @discardableResult
    public mutating func create(_ classDef: ClassDef, title: String = "", parent: ObjectRecord? = nil,
                                id: UUID? = nil) -> ObjectRecord
    {
        let object = store.create(classDef, title: title, parent: parent, id: id)
        ops.append(.create(object: object.id, classID: classDef.id, parent: parent?.id, title: title))
        return object
    }

    public mutating func set(_ key: String, to value: FieldValue?, on object: ObjectRecord) throws {
        guard let field = object.classDef.flatMap({ store.field(key, of: $0) }) else {
            throw ObjectStore.StoreError.unknownField(key)
        }
        let old = object.values[field.id]
        guard old != value else { return }
        try store.set(key, to: value, on: object)
        ops.append(.setValue(object: object.id, field: field.id, old: old, new: value))
    }

    public mutating func setLinks(_ key: String, on object: ObjectRecord, to targets: [ObjectRecord]) throws {
        let fieldID = try linkFieldID(key, of: object)
        let old = store.ownLinkTargets(fieldID: fieldID, of: object)
        let new = targets.map { LinkTarget.object($0.id) }
        guard old != new else { return }
        try store.setLinks(key, on: object, to: targets)
        ops.append(.setLinks(object: object.id, field: fieldID, old: old, new: new))
    }

    public mutating func setClassLink(_ key: String, on object: ObjectRecord, to target: ClassDef?) throws {
        let fieldID = try linkFieldID(key, of: object)
        let old = store.ownLinkTargets(fieldID: fieldID, of: object)
        let new = target.map { [LinkTarget.classDef($0.id)] } ?? []
        guard old != new else { return }
        try store.setClassLink(key, on: object, to: target)
        ops.append(.setLinks(object: object.id, field: fieldID, old: old, new: new))
    }

    public mutating func setSortIndex(_ index: Int, on object: ObjectRecord) {
        guard object.sortIndex != index else { return }
        ops.append(.setSortIndex(object: object.id, old: object.sortIndex, new: index))
        object.sortIndex = index
        store.noteChange(object)
    }

    public mutating func setTitle(_ title: String, on object: ObjectRecord) {
        guard object.title != title else { return }
        ops.append(.setTitle(object: object.id, old: object.title, new: title))
        object.title = title
        object.updatedAt = .now
        store.noteChange(object)
    }

    /// Creates a user class and logs it; undo removes it while nothing uses it.
    @discardableResult
    public mutating func createClass(name: String, parent: ClassDef?, symbolName: String = "circle",
                                     colorRole: String = "neutral") -> ClassDef
    {
        let classDef = store.createClass(name: name, parent: parent, symbolName: symbolName, colorRole: colorRole)
        ops.append(.createClass(classID: classDef.id, parent: parent?.id, name: name, symbolName: symbolName,
                                colorRole: colorRole))
        return classDef
    }

    /// Adds a field to a user class and logs it, last in the class. Its key comes from its name unless given, with a
    /// number when the class already has that key. The action checks the words; built-in classes are refused.
    @discardableResult
    public mutating func createField(_ name: String, kind: FieldKind, on classDef: ClassDef, key: String? = nil,
                                     unit: String? = nil, options: [String] = [], target: ClassDef? = nil,
                                     isRequired: Bool = false, defaultValue: FieldValue? = nil) throws -> FieldDef
    {
        guard classDef.systemKey == nil else { throw ActionError.builtInClass(classDef.name) }
        let base = key ?? KindRules.key(for: name)
        guard !base.isEmpty else { throw ObjectStore.StoreError.unknownField(name) }
        let taken = Set(ClassResolver.effectiveFields(of: classDef).map(\.key))
        var free = base
        var suffix = 2
        while taken.contains(free) {
            free = base + String(suffix)
            suffix += 1
        }
        let last = (classDef.ownFields ?? []).map(\.sortIndex).max()
        let field = FieldDef(name: name, key: free, kind: kind, sortIndex: last.map { $0 + 1 } ?? 0, unit: unit,
                             defaultValue: defaultValue)
        field.isRequired = isRequired
        field.enumOptions = options
        field.targetClassID = target?.id
        store.addField(field, to: classDef)
        ops.append(.createField(classID: classDef.id, field: FieldShape(field)))
        return field
    }

    /// Renames a field of a user class and logs it. Its key and values stay, so rooms and formulas that read it still
    /// do. The action checks the words; a built-in class, a field from another class, an empty name and a name the
    /// class already uses are refused.
    public mutating func renameField(_ field: FieldDef, on classDef: ClassDef, to name: String) throws {
        guard classDef.systemKey == nil else { throw ActionError.builtInClass(classDef.name) }
        let new = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard field.owner === classDef, !new.isEmpty else { throw ObjectStore.StoreError.unknownField(field.name) }
        guard !ClassResolver.effectiveFields(of: classDef).contains(where: {
            $0.id != field.id && $0.name.caseInsensitiveCompare(new) == .orderedSame
        }) else { throw ActionError.fieldNameTaken(new) }
        guard field.name != new else { return }
        ops.append(.renameField(classID: classDef.id, field: field.id, old: field.name, new: new))
        field.name = new
        store.invalidateCaches()
    }

    /// Lets a choice field of a user class hold one more word and logs it. Returns the word as the field has it: the one
    /// already there when only the case differs, and then nothing changes.
    @discardableResult
    public mutating func addChoice(_ choice: String, to field: FieldDef, on classDef: ClassDef) throws -> String {
        guard classDef.systemKey == nil else { throw ActionError.builtInClass(classDef.name) }
        let word = choice.trimmingCharacters(in: .whitespacesAndNewlines)
        guard field.owner === classDef, field.kind == .choice, !word.isEmpty else {
            throw ObjectStore.StoreError.unknownField(field.name)
        }
        if let has = field.enumOptions.first(where: { $0.caseInsensitiveCompare(word) == .orderedSame }) {
            return has
        }
        ops.append(.addChoice(classID: classDef.id, field: field.id, choice: word))
        field.enumOptions.append(word)
        store.invalidateCaches()
        return word
    }

    /// Soft-deletes the object and its children; undo restores them.
    public mutating func delete(_ object: ObjectRecord) {
        guard !object.isDeleted else { return }
        store.softDelete(object)
        ops.append(.softDelete(object: object.id))
    }

    private func linkFieldID(_ key: String, of object: ObjectRecord) throws -> UUID {
        guard let field = object.classDef.flatMap({ store.field(key, of: $0) }) else {
            throw ObjectStore.StoreError.unknownField(key)
        }
        return field.id
    }
}

public enum ActionError: Error, Equatable {
    case unknownAction(String)
    case invalidArguments(action: String, reason: String)
    case objectNotFound(UUID)
    case wrongClass(UUID, expected: String)
    case missingSystemClass(String)
    /// A field can only be added to a class he made.
    case builtInClass(String)
    /// The class already has a field by that name.
    case fieldNameTaken(String)
    case notPending(UUID)
}
