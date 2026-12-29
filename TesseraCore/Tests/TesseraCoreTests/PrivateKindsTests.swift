import Foundation
import GRDB
@testable import TesseraCore
import Testing

/// Money, body and health things he keeps by saying so: in their own room by name, and nowhere else. Every copy, the
/// shared file, Home and the kept history are read for his words.
@MainActor
struct PrivateKindsTests {
    let store = ObjectStore.open(inMemory: true)
    let engine: ActionEngine

    init() throws {
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
    }

    // MARK: What he says

    /// Words no other row in a store has, so finding one in a file is finding his.
    static let words = ["Zebrarent", "Quillfeather", "Marblewick", "8462.5"]

    static let rent = StartTracking(
        kind: "Zebrarent payment", title: "Zebrarent", shape: .entries,
        fields: [TrackedField(name: "Amount", kind: .number, unit: "dollars", reads: .total),
                 TrackedField(name: "Who", kind: .text)],
        first: [TrackedEntry(title: "Quillfeather", values: ["Amount": "8462.5", "Who": "Marblewick"])],
        sentence: "Track my zebrarent payments, I paid Marblewick 8462.5 dollars"
    )
    static let coffee = StartTracking(
        kind: "Coffee", title: "Coffee", shape: .entries,
        fields: [TrackedField(name: "Cups", kind: .number, reads: .total), TrackedField(name: "Kind", kind: .text)],
        first: [TrackedEntry(values: ["Cups": "2", "Kind": "Flat white"])], sentence: "Track my coffee"
    )

    private func kind(_ name: String, in store: ObjectStore? = nil) -> ClassDef? {
        (store ?? self.store).allClasses().first { $0.name == name }
    }

    private func made(_ store: ObjectStore, _ classes: [SystemCatalog.Key: ClassDef]) -> MadeRooms {
        MadeRooms(bind: RoomBind(store: store, classes: classes))
    }

    /// Which of his words a file holds, erased pages and all.
    private func leaks(_ url: URL, _ words: [String] = words) throws -> [String] {
        let data = try Data(contentsOf: url)
        return words.filter { word in
            [word, word.lowercased()].contains { data.range(of: Data($0.utf8)) != nil }
        }
    }

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("private-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A store in a file with whatever `fill` does to it, saved.
    @discardableResult
    private func fileStore(_ url: URL, _ fill: (ActionEngine) throws -> Void) throws -> ObjectStore {
        let store = try ObjectStore(context: TesseraContext(url: url))
        let engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        try fill(engine)
        try store.context.save()
        return store
    }

    // MARK: Made

    @Test(arguments: ["Rent", "Salary", "Late fees", "Headaches", "Body weight", "Weigh-ins", "Pills", "Sleep", "Blood pressure"])
    func aMoneyOrBodyThingIsMadeAndMarked(_ name: String) throws {
        let output = try engine.perform(StartTracking(kind: name, title: name, shape: .entries, fields: [
            TrackedField(name: "How much", kind: .number),
        ]), by: .tess).output
        let made = try #require(store.classDef(id: output.kind))
        #expect(output.isPrivate && PrivateKinds.holds(made), "\(name)")
        #expect(output.say == "\(name), made and kept off Home")
        #expect(TrackedKind.details(of: made).map(\.name) == ["How much", "When"])
    }

    @Test func whatMakesOnePrivate() throws {
        func isPrivate(_ kind: String, _ field: TrackedField, _ sentence: String? = nil) throws -> Bool {
            try engine.perform(StartTracking(kind: kind, title: kind, shape: .things, fields: [field], sentence: sentence),
                               by: .tess).output.isPrivate
        }
        #expect(try isPrivate("Film", TrackedField(name: "Price", kind: .number)))
        #expect(try isPrivate("Takeaway", TrackedField(name: "Total", kind: .number, unit: "USD")))
        #expect(try isPrivate("Snack", TrackedField(name: "Total", kind: .number, unit: "$")))
        #expect(try isPrivate("Meal", TrackedField(name: "Energy", kind: .number, unit: "kcal")))
        #expect(try isPrivate("Morning", TrackedField(name: "How", kind: .choice, options: ["Fine", "Headache"])))
        #expect(try isPrivate("Dinner", TrackedField(name: "Figure", kind: .number), "Track dinners and what they cost"))
        #expect(try isPrivate("Car loan", TrackedField(name: "Left", kind: .number)))
        #expect(try isPrivate("Loan", TrackedField(name: "Left", kind: .number)))
        #expect(try !isPrivate("Book loan", TrackedField(name: "Due back", kind: .date), "Keep track of books I lend"))
        #expect(try isPrivate("Tool loan", TrackedField(name: "Deposit", kind: .number)))
        #expect(try !isPrivate("Mood", TrackedField(name: "Feeling", kind: .text), "Track my mood"))
        #expect(try !isPrivate("Balance board", TrackedField(name: "Minutes", kind: .number, unit: "min")))
        #expect(try !isPrivate("Vote", TrackedField(name: "Is private", kind: .bool)), "his own yes or no is not the mark")
    }

    @Test func howASwimFeltIsNoHealthFactButPainIs() throws {
        func isPrivate(_ kind: String, _ options: [String], name: String = "Felt") throws -> Bool {
            try engine.perform(StartTracking(kind: kind, title: kind, shape: .entries, fields: [
                TrackedField(name: name, kind: .choice, options: options),
            ], sentence: "I want to keep track of my swims, how far and how they felt"), by: .tess).output.isPrivate
        }
        #expect(try !isPrivate("Swim", ["Great", "Good", "Okay", "Tired", "Bad"]))
        #expect(try !isPrivate("Ride", ["Strong", "Sore", "Very tired"]))
        #expect(try isPrivate("Row", ["Good", "Knee pain"]))
        #expect(try isPrivate("Hike", ["Good", "Tired and sick"]))
        #expect(try isPrivate("Climb", ["Yes", "No"], name: "Tired"))
        #expect(try isPrivate("Mood", ["Good", "Tired"]), "there the feelings are what it keeps")
        // A word added by saying it goes by the same rule.
        let swim = try #require(store.classDef(named: "Swim")), ride = try #require(store.classDef(named: "Ride"))
        try engine.perform(LogThing(kind: "Swim", values: ["Felt": "Exhausted"], sentence: "A swim, exhausted"), by: .tess)
        try engine.perform(LogThing(kind: "Ride", values: ["Felt": "Sick"], sentence: "A ride, sick"), by: .tess)
        #expect(!PrivateKinds.holds(swim) && PrivateKinds.holds(ride))
    }

    @Test func itsOwnRoomReadsItByName() throws {
        try engine.perform(Self.rent, by: .tess)
        let bind = RoomBind(store: store, classes: engine.classes)
        let book = RoomBook(store: store, classes: engine.classes)
        let document = try book.document(of: #require(book.room(named: "Zebrarent")))
        let read = try #require(TrackedReading.read(document, bind: bind))
        #expect(read.value == 8462.5 && read.pick == "Marblewick", "\(read)")
        #expect(!read.details.map(\.name).contains(PrivateKinds.name))
        let pages = try #require(TrackedPages(document, bind: bind))
        #expect(pages.keeps.map(\.name) == ["Amount", "Who", "When"])
        let every = try #require(pages.doors.first { $0.kind == .every })
        #expect(pages.rows(of: every).first?.isPrivate == false)
        let added = try engine.perform(LogThing(kind: "Zebrarent payment", thing: "June", values: ["Amount": "10"]), by: .tess)
        #expect(added.output.say == "June, added" && added.record.receipt == nil)
        let taken = #expect(throws: ActionError.self) {
            try engine.perform(ChangeKeeps(kind: "Zebrarent payment", out: ["Kept private"]), by: .tess)
        }
        #expect(taken != nil && kind("Zebrarent payment").map(PrivateKinds.holds) == true)
    }

    @Test func aNewNameNeverMakesItPlain() throws {
        try engine.perform(StartTracking(kind: "Film", title: "Films", shape: .things,
                                         fields: [TrackedField(name: "Price", kind: .number)]), by: .tess)
        try engine.perform(ChangeKeeps(kind: "Film", rename: [.init("Price", to: "Score")]), by: .tess)
        try engine.perform(ChangeKeeps(kind: "Film", out: ["Score"]), by: .tess)
        #expect(kind("Film").map(PrivateKinds.holds) == true && made(store, engine.classes).home.isEmpty)
    }

    // MARK: Home and what is kept beside it

    @Test func homeNeverHearsOfIt() throws {
        try engine.perform(Self.coffee, by: .tess)
        try engine.perform(Self.rent, by: .tess)
        let day: [TrackedField] = [TrackedField(name: "Due", kind: .date), TrackedField(name: "Amount", kind: .number, unit: "dollars")]
        try engine.perform(StartTracking(kind: "Loan", title: "Loans", shape: .things, fields: day,
                                         first: [TrackedEntry(title: "Car", values: ["Due": "2020-01-01"])]), by: .tess)
        let rooms = made(store, engine.classes)
        #expect(rooms.all.count == 3 && rooms.home.map(\.title) == ["Coffee"])
        #expect(rooms.named("zebrarent")?.isPrivate == true, "he can still open it by name")
        #expect(OneThingMade.thing(engine: engine, now: .now, calendar: .current) == nil)
        let loan = try #require(kind("Loan").flatMap { store.objects(of: $0).first })
        #expect(ObjectPrivacy.shownLabel(of: loan, in: store, classes: engine.classes) != nil)
        // The five Home shows are five plain ones, however lately he opened the others.
        for name in ["Bird", "Film", "Boat", "Kite", "Tree"] {
            try engine.perform(StartTracking(kind: name, title: name, shape: .things, fields: []), by: .tess)
        }
        let home = made(store, engine.classes).home
        #expect(home.count == 5 && home.allSatisfy { !$0.isPrivate })
    }

    @Test func theHistoryKeepsNoneOfHisWords() throws {
        let start = try engine.perform(Self.rent, by: .tess)
        try engine.perform(ChangeKeeps(kind: "Zebrarent payment", add: [TrackedField(name: "Late fee", kind: .number)],
                                       sentence: "Zebrarent late fee too"), by: .tess)
        try engine.perform(PatchRoom(patch: RoomPatch(room: "Zebrarent", say: "Zebrarent, set", ops: [
            .init(op: "set", id: "caption", kind: "line", place: "caption", props: ["text": .string("So far")]),
        ]), sentence: "Say so far under zebrarent"), by: .tess)
        try engine.perform(TakeDownRoom(room: start.output.room), by: .user)
        for record in store.context.all(OpRecord.self) {
            let kept = [record.summary, record.receipt ?? ""].joined(separator: " ").lowercased()
            #expect(!Self.words.contains { kept.contains($0.lowercased()) }, "\(record.action): \(kept)")
        }
    }

    @Test func itsRoomStillHasAHistoryItCanGoBackIn() throws {
        try engine.perform(Self.rent, by: .tess)
        try engine.perform(ChangeKeeps(kind: "Zebrarent payment", out: ["Who"]), by: .tess)
        let entries = RoomHistory.entries(of: "Zebrarent", engine: engine)
        #expect(entries.map(\.note) == ["What it keeps, changed", "Made"])
        #expect(try RoomHistory.goBack(room: "Zebrarent", to: #require(entries.last), label: "Back", engine: engine) != nil)
        #expect(RoomHistory.entries(of: "Zebrarent", engine: engine).first?.note == "Put back how it was")
        #expect(RoomHistory.entries(of: "Coffee", engine: engine).isEmpty)
    }

    @Test func trackingWhatCoffeeCostsLeavesCoffeeOnHisListAlone() throws {
        var priced = Self.coffee
        priced.fields.append(TrackedField(name: "Price", kind: .number))
        try engine.perform(priced, by: .tess)
        let note = try engine.perform(CreateNote(body: "Plain"), by: .user).record.objectIDs.first
        let plain = try #require(note.flatMap(store.object(id:)))
        plain.title = "Coffee"
        #expect(PrivateWords.labels(in: store.context)[plain.id] == nil)
        // The same when it is folded in one write at a time.
        try engine.perform(LogThing(kind: "Coffee", values: ["Cups": "1"]), by: .tess)
        #expect(PrivateWords.labels(in: store.context)[plain.id] == nil)
    }

    // MARK: Copies

    @Test(arguments: [false, true])
    func noCopyHoldsIt(_ leavingOutPrivate: Bool) throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let live = try fileStore(dir.appendingPathComponent("tessera.sqlite")) { engine in
            try engine.perform(Self.coffee, by: .tess)
            let start = try engine.perform(Self.rent, by: .tess)
            // Made and taken back: it still sits in the log.
            let gone = try engine.perform(LogThing(kind: "Zebrarent payment", thing: "Quillfeather", values: [:]), by: .tess)
            engine.undo(gone.record)
            try engine.perform(TakeDownRoom(room: start.output.room), by: .user)
            try engine.perform(CreateNote(body: "Plain words"), by: .user)
        }
        let file = dir.appendingPathComponent("copy.tessera")
        try TesseraBackup.write(from: live.context, to: file, leavingOutPrivate: leavingOutPrivate)
        #expect(try leaks(file).isEmpty)
        #expect(try TesseraBackup.inspect(file).migrations.isEmpty == false)
        let copy = try ObjectStore(context: TesseraContext(url: file))
        let classes = try copy.prepareCatalog()
        #expect(made(copy, classes).all.map(\.title) == ["Coffee"] && kind("Coffee", in: copy) != nil)
        #expect(kind("Zebrarent payment") == nil && kind("Zebrarent payment", in: live) != nil, "his own store keeps it")
        // The words are in the store itself, so the search above would have found them.
        #expect(copy.context.all(OpRecord.self).count < live.context.all(OpRecord.self).count)
    }

    @Test func aChoiceAboutMoneyTurnsTheKindPrivateAndItsWordStaysHere() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let live = try fileStore(dir.appendingPathComponent("tessera.sqlite")) { engine in
            let store = engine.store
            let kind = try engine.perform(StartTracking(kind: "Letter", title: "Letters", shape: .entries, fields: [
                TrackedField(name: "About", kind: .choice, options: ["Family", "Work"]),
            ]), by: .tess).output.kind
            let classDef = try #require(store.classDef(id: kind))
            try engine.perform(LogThing(kind: "Letter", values: ["About": "Quillfeather"]), by: .tess)
            #expect(!PrivateKinds.holds(classDef))
            let done = try engine.perform(LogThing(kind: "Letter", values: ["About": "Marblewick mortgage"]), by: .tess)
            #expect(PrivateKinds.holds(classDef) && done.output.say.hasSuffix("letter is off Home now"))
            #expect(done.record.summary != done.output.say)
            engine.undo(done.record)
            #expect(!PrivateKinds.holds(classDef) && TrackedKind.field("About", of: classDef)?.enumOptions.count == 3)
            engine.redo(done.record)
            #expect(PrivateKinds.holds(classDef))
        }
        for leavingOut in [false, true] {
            let file = dir.appendingPathComponent("copy-\(leavingOut).tessera")
            try TesseraBackup.write(from: live.context, to: file, leavingOutPrivate: leavingOut)
            #expect(try leaks(file).isEmpty)
        }
        let text = try String(decoding: TesseraExport(context: live.context).encoded(), as: UTF8.self)
        #expect(!Self.words.contains { text.localizedCaseInsensitiveContains($0) })
    }

    @Test(arguments: [true, false])
    func aNoteKeptInOneGoesWithIt(_ isPrivateFirst: Bool) throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let live = try fileStore(dir.appendingPathComponent("tessera.sqlite")) { engine in
            let store = engine.store
            let kind = try engine.perform(StartTracking(kind: "Visit", title: "Visits", shape: .things, fields: [
                TrackedField(name: "Note", kind: .text), TrackedField(name: isPrivateFirst ? "Price" : "Stars", kind: .number),
            ]), by: .tess).output.kind
            let note = try #require(try engine.perform(CreateNote(body: "Quillfeather and Marblewick"), by: .user)
                .record.objectIDs.first)
            try engine.perform(CreateNote(body: "Plain words"), by: .user)
            try engine.perform(KeepNoteAsObject(note: note, kind: kind), by: .user)
            if !isPrivateFirst {
                #expect(PrivateWords.labels(in: store.context)[note] == nil)
                try engine.perform(ChangeKeeps(kind: "Visit", add: [TrackedField(name: "Price", kind: .number)]), by: .tess)
            }
            #expect(PrivateWords.labels(in: store.context)[note] == "Private note")
            #expect(store.object(id: note).flatMap { store.value("body", of: $0)?.stringValue }
                == "Quillfeather and Marblewick", "his note itself is as he wrote it")
        }
        for leavingOut in [false, true] {
            let file = dir.appendingPathComponent("copy-\(leavingOut).tessera")
            try TesseraBackup.write(from: live.context, to: file, leavingOutPrivate: leavingOut)
            #expect(try leaks(file).isEmpty && leaks(file, ["Plain words"]).count == 1)
        }
        let text = try String(decoding: TesseraExport(context: live.context).encoded(), as: UTF8.self)
        #expect(!Self.words.contains { text.localizedCaseInsensitiveContains($0) } && text.contains("Plain words"))
        // A restore brings the note along with the rest.
        let storeURL = dir.appendingPathComponent("tessera.sqlite")
        _ = try TesseraBackup.stageRestore(from: dir.appendingPathComponent("copy-false.tessera"), storeURL: storeURL)
        defer { TesseraSchema.clearLaunchNote() }
        #expect(TesseraBackup.applyPendingRestore(to: storeURL, keepIn: dir.appendingPathComponent("Kept")))
        let now = try ObjectStore(context: TesseraContext(url: storeURL))
        #expect(now.context.all(ObjectRecord.self).contains { now.value("body", of: $0)?.stringValue == "Quillfeather and Marblewick" })
    }

    @Test func oneTakenBackWholeIsInNoCopyEither() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let live = try fileStore(dir.appendingPathComponent("tessera.sqlite")) { engine in
            try engine.undo(engine.perform(Self.rent, by: .tess).record)
            try engine.perform(Self.coffee, by: .tess)
        }
        let file = dir.appendingPathComponent("copy.tessera")
        try TesseraBackup.write(from: live.context, to: file)
        #expect(try leaks(file).isEmpty)
        let copy = try ObjectStore(context: TesseraContext(url: file))
        #expect(try made(copy, copy.prepareCatalog()).all.map(\.title) == ["Coffee"])
    }

    @Test func oneThatTurnsPrivateLaterIsLeftOutOfTheNextCopy() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let live = try fileStore(dir.appendingPathComponent("tessera.sqlite")) { engine in
            var birds = Self.coffee
            (birds.kind, birds.title, birds.sentence) = ("Zebrarent bird", "Zebrarent", "Track zebrarent birds")
            try engine.perform(birds, by: .tess)
        }
        let engine = try ActionEngine(store: live, classes: live.prepareCatalog())
        let (before, after, undone) = (dir.appendingPathComponent("1.tessera"), dir.appendingPathComponent("2.tessera"),
                                       dir.appendingPathComponent("3.tessera"))
        try TesseraBackup.write(from: live.context, to: before)
        #expect(try leaks(before) == ["Zebrarent"], "a plain kind is in the copy, so this search finds words")
        #expect(made(live, engine.classes).home.count == 1)
        let change = try engine.perform(ChangeKeeps(kind: "Zebrarent bird", add: [TrackedField(name: "Price", kind: .number)]),
                                        by: .tess)
        #expect(change.output.say == "Price, added, and zebrarent bird is off Home now")
        try TesseraBackup.write(from: live.context, to: after)
        #expect(try leaks(after).isEmpty && made(live, engine.classes).home.isEmpty)
        // Taken back, it is plain again: back on Home and in the copy, without the change's own words.
        engine.undo(change.record)
        try TesseraBackup.write(from: live.context, to: undone)
        #expect(made(live, engine.classes).home.count == 1)
        #expect(try leaks(undone) == ["Zebrarent"])
    }

    @Test func theSharedFileHasNoTraceOfIt() throws {
        try engine.perform(Self.coffee, by: .tess)
        try engine.perform(Self.rent, by: .tess)
        let export = try TesseraExport(context: store.context)
        let text = try String(decoding: export.encoded(), as: UTF8.self)
        #expect(!Self.words.contains { text.localizedCaseInsensitiveContains($0) })
        #expect(!text.contains(PrivateKinds.name) && text.contains("Flat white"))
    }

    // MARK: Restoring

    /// A store with rent and coffee in it, and a copy to restore over it.
    private func staged(_ dir: URL, copy: (ActionEngine) throws -> Void) throws -> (store: URL, kept: URL) {
        let storeURL = dir.appendingPathComponent("tessera.sqlite")
        try fileStore(storeURL) { engine in
            try engine.perform(Self.coffee, by: .tess)
            try engine.perform(Self.rent, by: .tess)
            try engine.perform(LogThing(kind: "Zebrarent payment", thing: "June", values: ["Amount": "10"]), by: .tess)
        }
        let file = dir.appendingPathComponent("copy.tessera")
        let source = try fileStore(dir.appendingPathComponent("source.sqlite"), copy)
        try TesseraBackup.write(from: source.context, to: file)
        _ = try TesseraBackup.stageRestore(from: file, storeURL: storeURL)
        return (storeURL, dir.appendingPathComponent("Kept"))
    }

    private func total(_ store: ObjectStore, _ classes: [SystemCatalog.Key: ClassDef]) throws -> Double? {
        let book = RoomBook(store: store, classes: classes)
        let room = try #require(book.room(named: "Zebrarent"))
        #expect(room.children?.isEmpty == false)
        let rows = try #require(kind("Zebrarent payment", in: store)).objects ?? []
        return rows.compactMap { store.number("amount", of: $0) }.reduce(0, +)
    }

    @Test func aRestoreKeepsThemWithTheirRoomTheirEntriesAndTheirHistory() throws {
        let dir = try folder()
        defer {
            try? FileManager.default.removeItem(at: dir)
            TesseraSchema.clearLaunchNote()
        }
        let (storeURL, kept) = try staged(dir) { try $0.perform(CreateNote(body: "From the copy"), by: .user) }
        #expect(TesseraBackup.applyPendingRestore(to: storeURL, keepIn: kept))
        let now = try ObjectStore(context: TesseraContext(url: storeURL))
        let classes = try now.prepareCatalog()
        #expect(made(now, classes).all.map(\.title) == ["Zebrarent"], "coffee went with the store the copy replaced")
        #expect(try total(now, classes) == 8472.5)
        #expect(now.context.all(ObjectRecord.self).contains { $0.title == "From the copy" || now.value("body", of: $0)?.stringValue == "From the copy" })
        let engine = ActionEngine(store: now, classes: classes)
        #expect(RoomHistory.entries(of: "Zebrarent", engine: engine).map(\.note) == ["Made"])
        // It still works: it takes another entry, and Undo takes its last one back.
        try engine.perform(LogThing(kind: "Zebrarent payment", thing: "July", values: ["Amount": "1"]), by: .tess)
        #expect(try total(now, classes) == 8473.5)
        // What was here before is kept without it, and restoring that brings it along again.
        let before = try #require(FileManager.default.contentsOfDirectory(at: kept, includingPropertiesForKeys: nil).first)
        #expect(try leaks(before).isEmpty)
        try now.context.save()
        _ = try TesseraBackup.stageRestore(from: before, storeURL: storeURL)
        #expect(TesseraBackup.applyPendingRestore(to: storeURL, keepIn: kept, now: .now.addingTimeInterval(60)))
        let again = try ObjectStore(context: TesseraContext(url: storeURL))
        let known = try again.prepareCatalog()
        #expect(made(again, known).all.map(\.title) == ["Coffee", "Zebrarent"])
        #expect(try total(again, known) == 8473.5)
    }

    @Test func whatHeHasNowWinsOverAnOlderPlainCopyOfIt() throws {
        let dir = try folder()
        defer {
            try? FileManager.default.removeItem(at: dir)
            TesseraSchema.clearLaunchNote()
        }
        let storeURL = dir.appendingPathComponent("tessera.sqlite"), file = dir.appendingPathComponent("copy.tessera")
        try fileStore(storeURL) { engine in
            try engine.perform(Self.coffee, by: .tess)
            try TesseraBackup.write(from: engine.store.context, to: file)
            try engine.perform(ChangeKeeps(kind: "Coffee", add: [TrackedField(name: "Price", kind: .number)]), by: .tess)
            try engine.perform(LogThing(kind: "Coffee", values: ["Cups": "1", "Price": "5"]), by: .tess)
        }
        _ = try TesseraBackup.stageRestore(from: file, storeURL: storeURL)
        #expect(TesseraBackup.applyPendingRestore(to: storeURL, keepIn: dir.appendingPathComponent("Kept")))
        let now = try ObjectStore(context: TesseraContext(url: storeURL))
        let classes = try now.prepareCatalog()
        let coffee = now.allClasses().filter { $0.name == "Coffee" }
        #expect(coffee.count == 1 && coffee.first.map(PrivateKinds.holds) == true)
        #expect(coffee.first.map { now.objects(of: $0).count } == 2)
        #expect(made(now, classes).all.count == 1 && made(now, classes).home.isEmpty)
    }

    @Test func oneThatCannotComeAlongStopsTheRestoreAndNothingIsTouched() throws {
        let dir = try folder()
        defer {
            try? FileManager.default.removeItem(at: dir)
            TesseraSchema.clearLaunchNote()
        }
        let (storeURL, kept) = try staged(dir) { try $0.perform(CreateNote(body: "From the copy"), by: .user) }
        let pending = TesseraBackup.pendingURL(for: storeURL)
        // The staged file refuses the last thing carried into it, halfway through.
        let queue = try DatabaseQueue(path: pending.path)
        try queue.write { try $0.execute(sql: """
        CREATE TRIGGER stop BEFORE INSERT ON op BEGIN SELECT RAISE(ABORT, 'full'); END
        """) }
        try queue.close()
        let was = try ObjectStore(context: TesseraContext(url: storeURL)).context.all(ObjectRecord.self).count
        #expect(!TesseraBackup.applyPendingRestore(to: storeURL, keepIn: kept))
        do {
            let now = try ObjectStore(context: TesseraContext(url: storeURL))
            let classes = try now.prepareCatalog()
            #expect(now.context.all(ObjectRecord.self).count == was && made(now, classes).all.count == 2)
            #expect(try total(now, classes) == 8472.5)
        }
        let half = try DatabaseQueue(path: pending.path)
        #expect(try half.read(PrivateKinds.find).isEmpty, "all of it or nothing")
        try half.close()
        // The next launch tries again, and this time it can.
        let mended = try DatabaseQueue(path: pending.path)
        try mended.write { try $0.execute(sql: "DROP TRIGGER stop") }
        try mended.close()
        #expect(TesseraBackup.applyPendingRestore(to: storeURL, keepIn: kept, now: .now.addingTimeInterval(60)))
        let now = try ObjectStore(context: TesseraContext(url: storeURL))
        #expect(try total(now, now.prepareCatalog()) == 8472.5)
    }

    @Test func aRestoreOntoNothingWorks() throws {
        let dir = try folder()
        defer {
            try? FileManager.default.removeItem(at: dir)
            TesseraSchema.clearLaunchNote()
        }
        let file = dir.appendingPathComponent("copy.tessera")
        let source = try fileStore(dir.appendingPathComponent("source.sqlite")) { try $0.perform(Self.coffee, by: .tess) }
        try TesseraBackup.write(from: source.context, to: file)
        // No store at all, then one with only what a first launch puts in it.
        for name in ["none", "fresh"] {
            let home = dir.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            let storeURL = home.appendingPathComponent("tessera.sqlite")
            if name == "fresh" {
                try fileStore(storeURL) { _ in }
            }
            _ = try TesseraBackup.stageRestore(from: file, storeURL: storeURL)
            #expect(TesseraBackup.applyPendingRestore(to: storeURL, keepIn: home.appendingPathComponent("Kept")), "\(name)")
            let now = try ObjectStore(context: TesseraContext(url: storeURL))
            #expect(try made(now, now.prepareCatalog()).all.map(\.title) == ["Coffee"], "\(name)")
        }
    }

    @Test func aCopyFromBeforeRoomsStillRestoresAndTakesThemIn() throws {
        let dir = try folder()
        defer {
            try? FileManager.default.removeItem(at: dir)
            TesseraSchema.clearLaunchNote()
        }
        let (storeURL, kept) = try staged(dir) { try $0.perform(CreateNote(body: "Old words"), by: .user) }
        // As an earlier Tessera wrote it: no such thing as a room, and none of the later columns' migrations.
        let pending = try DatabaseQueue(path: TesseraBackup.pendingURL(for: storeURL).path)
        try pending.write { db in
            try db.execute(sql: """
            DELETE FROM fieldDef WHERE ownerID IN
              (SELECT id FROM classDef WHERE systemKey IN ('system.room', 'system.roomPart', 'system.pageLayer'));
            DELETE FROM classDef WHERE systemKey IN ('system.room', 'system.roomPart', 'system.pageLayer');
            """)
            #expect(db.changesCount > 0, "the keys above name real classes")
        }
        try pending.close()
        #expect(TesseraBackup.applyPendingRestore(to: storeURL, keepIn: kept))
        let now = try ObjectStore(context: TesseraContext(url: storeURL))
        let classes = try now.prepareCatalog()
        #expect(try total(now, classes) == 8472.5 && made(now, classes).all.count == 1)
    }
}
