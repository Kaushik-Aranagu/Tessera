import Foundation
import GRDB

// Money, body and health things he keeps by saying so (his yes, Dec 29): they live in their own room on this phone, and
// stay off Home and out of backups, the shared file, logs and widgets. The kind itself carries the mark, a field it
// can't lose, so every thing in it is private however it was made, and a new name never makes it plain again.

@MainActor
public enum PrivateKinds {
    /// The mark: a yes or no on the kind whose default is yes, so the walls that read `isPrivate` hold for each thing.
    nonisolated static let key = "isPrivate"
    nonisolated static let name = "Kept private"
    /// What the history and the Undo list say in place of his words.
    nonisolated static let summary = "Something private, changed"

    /// Whether this kind of his is kept private.
    public static func holds(_ classDef: ClassDef) -> Bool {
        guard classDef.systemKey == nil, let field = ClassResolver.field(key, of: classDef) else { return false }
        return field.defaultValue == .bool(true) && TrackedKind.isHis(classDef)
    }

    static func holds(_ object: ObjectRecord) -> Bool {
        object.classDef.map(holds) ?? false
    }

    /// A note one of its things was kept from: the same words, so it is as private as the thing.
    static func isSource(_ object: ObjectRecord) -> Bool {
        (object.incomingLinks ?? []).contains { link in
            guard let from = link.from, let classDef = from.classDef, holds(classDef) else { return false }
            return ClassResolver.field(KindRules.sourceNoteKey, of: classDef)?.id == link.fieldID
        }
    }

    /// Marks a kind, once. Nothing takes the mark away but Undo of what set it.
    static func mark(_ classDef: ClassDef, in transaction: inout Transaction) throws {
        guard !holds(classDef) else { return }
        try transaction.createField(name, kind: .bool, on: classDef, key: key, defaultValue: .bool(true))
    }

    /// Whether any part of this room reads a private kind.
    static func isPrivate(_ room: RoomDocument, in store: ObjectStore) -> Bool {
        let names = Set(room.parts.compactMap(\.bind).map { RoomDocument.className(of: $0).lowercased() })
        return !names.isEmpty && store.allClasses().contains { names.contains($0.name.lowercased()) && holds($0) }
    }

    public static func isPrivate(roomNamed name: String, in store: ObjectStore) -> Bool {
        let rooms = store.allClasses().filter { $0.systemKey == SystemCatalog.Key.room.systemKey }
        let classes = Dictionary(uniqueKeysWithValues: rooms.map { (SystemCatalog.Key.room, $0) })
        let book = RoomBook(store: store, classes: classes)
        return book.allRooms().contains {
            $0.title.caseInsensitiveCompare(name) == .orderedSame && isPrivate(book.document(of: $0), in: store)
        }
    }

    /// A room's title for a line that is kept; nil for a private one.
    static func shownTitle(of room: UUID, in store: ObjectStore) -> String? {
        store.object(id: room).flatMap { isPrivate(roomNamed: $0.title, in: store) ? nil : $0.title }
    }

    /// Whether a thing's title makes other things with that title private. One in a private kind doesn't: tracking what
    /// coffee costs must not hide Coffee on his grocery list. A title that is private in itself still does.
    static func passesTitleOn(_ object: ObjectRecord, lastWeightKg: Double?) -> Bool {
        !(holds(object) || isSource(object)) || PrivateWords.isPrivateTitle(object.title, lastWeightKg: lastWeightKg)
    }
}

// MARK: Copies

/// Works on the database itself, so it holds for a copy of the open store and for a store file at launch alike.
public extension PrivateKinds {
    /// Every row that belongs to a private kind, by id.
    nonisolated struct Rows: Equatable, Sendable {
        /// The kinds, their things, their rooms and what is in those.
        var ids: Set<UUID> = []
        var kinds: Set<UUID> = []
        /// The history that says a kind is private, dropped with the rest.
        var records: Set<UUID> = []

        var isEmpty: Bool {
            ids.isEmpty && records.isEmpty
        }
    }

    internal nonisolated static func find(in db: Database) throws -> Rows {
        var out = Rows()
        // A store from before there were objects to keep has nothing to find.
        guard try db.tableExists("fieldDef"), try db.tableExists("op") else { return out }
        func uuid(_ row: Row, _ column: String) -> UUID? {
            (row[column] as String?).flatMap(UUID.init(uuidString:))
        }
        let classes = try Row.fetchAll(db, sql: "SELECT id, parentID, name, systemKey FROM classDef")
        let live = Set(classes.compactMap { uuid($0, "id") })
        for row in try Row.fetchAll(db, sql: """
        SELECT f.ownerID AS id, f.defaultValue AS value FROM fieldDef f JOIN classDef c ON c.id = f.ownerID
        WHERE f.key = ? AND c.systemKey IS NULL
        """, arguments: [key]) {
            let value = (row["value"] as Data?).flatMap { try? JSONDecoder().decode(FieldValue.self, from: $0) }
            if value == .bool(true), let id = uuid(row, "id") {
                out.kinds.insert(id)
            }
        }
        // What he made and took back is gone from the store but still in its history.
        let told = try Row.fetchAll(db, sql: """
        SELECT id, action, ops, objectIDs FROM op WHERE action IN ('startTracking', 'changeKeeps', 'logThing')
        """).map { row in
            (id: uuid(row, "id"), ops: (row["ops"] as Data?).flatMap { try? JSONDecoder().decode([Op].self, from: $0) } ?? [])
        }
        for record in told {
            for case let .createField(classID, field) in record.ops
                where field.key == key && field.defaultValue == .bool(true)
            {
                if let id = record.id {
                    out.records.insert(id)
                }
                if !live.contains(classID) {
                    out.kinds.insert(classID)
                }
            }
        }
        guard !out.kinds.isEmpty else { return out }
        var grew = true
        while grew {
            grew = false
            for row in classes {
                if let id = uuid(row, "id"), let parent = uuid(row, "parentID"), out.kinds.contains(parent) {
                    grew = out.kinds.insert(id).inserted || grew
                }
            }
        }
        out.ids = out.kinds
        for record in told {
            // The group that made the kind made its room too.
            if record.ops.contains(where: { op in
                if case let .createClass(id, _, _, _, _) = op { out.kinds.contains(id) } else { false }
            }) {
                out.ids.formUnion(record.ops.map(\.objectID))
            }
            for case let .create(object, classID, _, _) in record.ops where out.kinds.contains(classID) {
                out.ids.insert(object)
            }
        }
        let names = Set(classes.filter { uuid($0, "id").map(out.kinds.contains) ?? false }
            .compactMap { ($0["name"] as String?)?.lowercased() })
        let parents = try Row.fetchAll(db, sql: "SELECT id, classID, parentID FROM object")
        for row in parents {
            if let classID = uuid(row, "classID"), out.kinds.contains(classID), let id = uuid(row, "id") {
                out.ids.insert(id)
            }
        }
        // The notes its things were kept from hold the same words.
        for row in try Row.fetchAll(db, sql: """
        SELECT l.fromID, l.toObjectID FROM link l JOIN fieldDef f ON f.id = l.fieldID WHERE f.key = ?
        """, arguments: [KindRules.sourceNoteKey]) {
            if let from = uuid(row, "fromID"), out.ids.contains(from), let note = uuid(row, "toObjectID") {
                out.ids.insert(note)
            }
        }
        // Any room or page with a part that reads one of them.
        for row in try Row.fetchAll(db, sql: """
        SELECT o.id, o.parentID, o."values" AS said, c.systemKey FROM object o JOIN classDef c ON c.id = o.classID
        WHERE c.systemKey IN (?, ?)
        """, arguments: [SystemCatalog.Key.roomPart.systemKey, SystemCatalog.Key.pageLayer.systemKey]) {
            let said = (row["said"] as Data?).flatMap { try? JSONDecoder().decode(FieldValues.self, from: $0) }
            let words = (said?.storage.values).map { $0.compactMap(\.stringValue) } ?? []
            if row["systemKey"] == SystemCatalog.Key.pageLayer.systemKey {
                if let id = uuid(row, "id"), words.contains(where: { UUID(uuidString: $0).map(out.ids.contains) ?? false }) {
                    out.ids.insert(id)
                }
            } else if words.contains(where: { names.contains(RoomDocument.className(of: $0).lowercased()) }),
                      let room = uuid(row, "parentID")
            {
                out.ids.insert(room)
            }
        }
        grew = true
        while grew {
            grew = false
            for row in parents {
                if let id = uuid(row, "id"), let parent = uuid(row, "parentID"), out.ids.contains(parent) {
                    grew = out.ids.insert(id).inserted || grew
                }
            }
        }
        return out
    }

    /// Takes every private kind out of a copy, so its file holds none of the words, erased pages included.
    internal nonisolated static func leaveOut(of copy: DatabaseQueue) throws {
        let rows = try copy.read(find)
        guard !rows.isEmpty else { return }
        try copy.writeWithoutTransaction { try $0.execute(sql: "PRAGMA secure_delete = ON") }
        try copy.write { try remove(rows, from: $0) }
        try copy.writeWithoutTransaction { try $0.execute(sql: "VACUUM") }
    }

    private nonisolated static func remove(_ rows: Rows, from db: Database) throws {
        try hold(rows, in: db)
        try db.execute(sql: """
        DELETE FROM link WHERE fromID IN (SELECT id FROM privateRow) OR toObjectID IN (SELECT id FROM privateRow)
          OR toClassID IN (SELECT id FROM privateRow);
        DELETE FROM fieldDef WHERE ownerID IN (SELECT id FROM privateRow);
        DELETE FROM viewDef WHERE classID IN (SELECT id FROM privateRow);
        DELETE FROM object WHERE id IN (SELECT id FROM privateRow) OR classID IN (SELECT id FROM privateRow)
          OR parentID IN (SELECT id FROM privateRow);
        DELETE FROM classDef WHERE id IN (SELECT id FROM privateRow);
        DELETE FROM op WHERE \(touches);
        DROP TABLE privateRow;
        """)
    }

    private nonisolated static let touches = """
    id IN (SELECT id FROM privateRow)
      OR EXISTS (SELECT 1 FROM json_each(op.objectIDs) j WHERE j.value IN (SELECT id FROM privateRow))
    """

    /// The ids in a table of their own while a write needs them.
    private nonisolated static func hold(_ rows: Rows, in db: Database) throws {
        try db.execute(sql: "CREATE TEMP TABLE privateRow(id TEXT PRIMARY KEY NOT NULL)")
        for id in rows.ids.union(rows.records) {
            try db.execute(sql: "INSERT INTO privateRow VALUES (?)", arguments: [id.uuidString])
        }
    }

    /// Before a restore takes the store's place: the private kinds it holds go into the staged file, because no copy has
    /// them. All of it or nothing; the store itself is only read.
    internal nonisolated static func carry(from storeURL: URL, into staged: URL) throws {
        let source = try DatabaseQueue(path: storeURL.path)
        defer { try? source.close() }
        let rows = try source.read(find)
        guard !rows.isEmpty else { return }
        let tables = ["classDef", "fieldDef", "object", "link", "viewDef", "op"]
        // Temp tables need a write; nothing in the store's own tables changes.
        let held: [(table: String, rows: [Row])] = try source.write { db in
            try hold(rows, in: db)
            defer { try? db.execute(sql: "DROP TABLE privateRow") }
            let wheres = [
                "classDef": "id IN (SELECT id FROM privateRow)",
                "fieldDef": "ownerID IN (SELECT id FROM privateRow)",
                "object": "id IN (SELECT id FROM privateRow)",
                "link": "fromID IN (SELECT id FROM privateRow) OR toObjectID IN (SELECT id FROM privateRow)"
                    + " OR toClassID IN (SELECT id FROM privateRow)",
                "viewDef": "classID IN (SELECT id FROM privateRow)", "op": touches,
            ]
            return try tables.map { table in
                try (table, Row.fetchAll(db, sql: "SELECT * FROM \(table) WHERE \(wheres[table] ?? "0")"))
            }
        }
        // A copy from an earlier Tessera may not know rooms yet: what a room is comes along when it is missing.
        let keys = [SystemCatalog.Key.thing, .room, .roomPart, .pageLayer].map(\.systemKey)
        let marks = keys.map { _ in "?" }.joined(separator: ",")
        let kits: [(String, [Row])] = try source.read { db in
            try [
                ("classDef", Row.fetchAll(db, sql: "SELECT * FROM classDef WHERE systemKey IN (\(marks))",
                                          arguments: StatementArguments(keys))),
                ("fieldDef", Row.fetchAll(db, sql: """
                SELECT f.* FROM fieldDef f JOIN classDef c ON c.id = f.ownerID WHERE c.systemKey IN (\(marks))
                """, arguments: StatementArguments(keys))),
            ]
        }
        let target = try DatabaseQueue(path: staged.path)
        defer { try? target.close() }
        try TesseraDatabaseSchema.migrator.migrate(target)
        try target.write { db in
            func insert(_ rows: [Row], into table: String, or rule: String) throws {
                let known = try Set(db.columns(in: table).map(\.name))
                for row in rows {
                    let columns = row.columnNames.filter(known.contains)
                    let values = columns.map { row[$0] as DatabaseValue }
                    try db.execute(sql: """
                    INSERT OR \(rule) INTO \(table)(\(columns.map { "\"\($0)\"" }.joined(separator: ",")))
                    VALUES (\(columns.map { _ in "?" }.joined(separator: ",")))
                    """, arguments: StatementArguments(values))
                }
            }
            // The copy may hold one of them from before it was private: what he has now wins.
            try remove(rows, from: db)
            for (table, kit) in kits {
                try insert(kit, into: table, or: "IGNORE")
            }
            for (table, held) in held {
                try insert(held, into: table, or: "REPLACE")
            }
            // A link to something the copy doesn't have would point at nothing.
            try db.execute(sql: """
            DELETE FROM link WHERE (fromID IS NOT NULL AND fromID NOT IN (SELECT id FROM object))
              OR (toObjectID IS NOT NULL AND toObjectID NOT IN (SELECT id FROM object))
              OR (toClassID IS NOT NULL AND toClassID NOT IN (SELECT id FROM classDef))
            """)
        }
    }
}
