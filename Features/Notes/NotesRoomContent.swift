import SwiftUI
import TesseraCore

/// The Log as content for the standing shell (sheet 283 v5): level 0 is the landing (the same content as
/// `NotesLandingPage`), level 1 a door page (All notes, Pinned, Private): the Door title and a ranked Page; level 2 a
/// note's words or a list's checks. Private notes never reach the wall or a page as words. Pure: no views, no store
/// reads.
struct NotesRoomContent: RoomContent {
    static let room = "log"

    struct Facts: Equatable {
        var words: [WallWord] = []
        var doors: [DialDoor] = []
        /// The needs' first line (the subtitle sentence) and the open notes' dates, for the switcher's windows.
        var sentence = "Write the first thing down"
        var openDates: [Date] = []
        /// When the oldest note was written; nil with fewer than two.
        var firstWritten: Date?
        /// When each list last changed, counted beside the notes.
        var listDates: [Date] = []
        var widget: [WidgetItem] = []
        /// The switcher's words, each with its own widget; empty shows `widget` under "Newest".
        var windows: [LogWindow] = []
        /// Sheet 284: each door's ranked page and each note's and list's own page.
        var pages = LogPages()
        var now = Date.now
        var hasNotes: Bool {
            !pages.doors.values.allSatisfy(\.rows.isEmpty)
        }
    }

    let facts: Facts
    var accent: Color = NotesRoomContent.violet

    /// The Log's violet, his pick Oct 27.
    static let violet = Color(light: 0x5B2277, dark: 0xBB70E1)

    /// A shown line never ends on a full stop (Kaushik, Oct 26).
    static func unstopped(_ line: String) -> String {
        var line = line
        while line.hasSuffix(".") {
            line.removeLast()
        }
        return line
    }

    static let vertical = ["Today", "This week", "Earlier"]

    func screen(for route: ShellRoute, state: RoomState) -> Screen {
        switch route.level {
        case 0: landing(state)
        case 1: door(route.door ?? "all")
        default: item(door: route.door ?? "all", id: route.item ?? "")
        }
    }

    // MARK: Level 0

    private var windows: [LogWindow] {
        facts.windows.isEmpty ? [LogWindow(name: LogWindow.newest, line: facts.sentence, items: facts.widget)]
            : facts.windows
    }

    private func landing(_ state: RoomState) -> Screen {
        let across = windows.indices.contains(state.switcherIndex) ? state.switcherIndex : 0
        let shown = windows[across]
        // Past the end after a list got shorter: the last one, as the widget itself does.
        let item = shown.items.isEmpty ? nil : shown.items[min(max(state.widgetIndex, 0), shown.items.count - 1)]
        let focused = facts.doors.isEmpty ? nil
            : facts.doors[((state.dialFocus % facts.doors.count) + facts.doors.count) % facts.doors.count]
        let window = Self.vertical.indices.contains(state.switcherVerticalIndex) ? state.switcherVerticalIndex : 0
        return Screen(layout: .landing, flip: .rows, slots: [
            .title: title,
            .navWord: SlotContent(id: "log.nav.bridge", kind: .text, payload: .navWord("Bridge")),
            .switcher: SlotContent(id: "log.switcher", kind: .switcher,
                                   payload: .switcher(across: windows.map(\.name), vertical: Self.vertical)),
            .needs: SlotContent(id: ContentID("log.needs.\(shown.name).\(window)"), kind: .text,
                                payload: .lines(needs(shown.line, window))),
            .keystone: keystone,
            .caption: caption,
            .widget: shown.items.isEmpty ? nil
                : SlotContent(id: "log.widget", kind: .widget, payload: .widget(shown.items)),
            .glyph: item.map { SlotContent(
                id: ContentID("log.glyph.\($0.id)"),
                kind: .glyph,
                payload: .glyph($0, color: accent)
            ) },
            .dial: facts.doors.isEmpty ? nil : SlotContent(id: "log.dial", kind: .dial, payload: .dial(facts.doors)),
            .doorSummary: focused.flatMap { door in
                door.label == nil && door.lines.isEmpty ? nil
                    : SlotContent(id: ContentID("log.summary.\(door.id)"), kind: .summary, payload: .summary(door))
            },
            .actionWord: action,
            .tess: nil,
        ])
    }

    /// The window's own line, then how many notes and lists the up-and-down span holds.
    private func needs(_ line: String, _ window: Int) -> [String] {
        guard facts.hasNotes else { return [Self.unstopped(facts.sentence)] }
        let calendar = Calendar.current
        func count(_ dates: [Date]) -> Int {
            dates.count { date in
                switch window {
                case 0: calendar.isDate(date, inSameDayAs: facts.now)
                case 1: calendar.isDate(date, equalTo: facts.now, toGranularity: .weekOfYear)
                default: !calendar.isDate(date, equalTo: facts.now, toGranularity: .weekOfYear)
                }
            }
        }
        let notes = count(facts.openDates), lists = count(facts.listDates)
        let span = ["today", "this week", "before this week"][window]
        let parts = [(notes, "note"), (lists, "list")].filter { $0.0 > 0 }
            .map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }
        return [
            Self.unstopped(line),
            parts.isEmpty ? "No notes \(span)" : "\(parts.joined(separator: ", ")) \(span)",
        ]
    }

    // MARK: Level 1

    /// Each door's own keystone hint (sheet 284).
    static let doorCaptions = [
        "all": "Tap a word on the wall to jump to its note",
        "pinned": "Pinned words sit at the top of the wall",
    ]

    private func door(_ id: String) -> Screen {
        let doors = facts.doors
        let door = doors.first { $0.id == id }
        let page = facts.pages.doors[id]
        let place = doors.firstIndex { $0.id == id }
        let previous = place.flatMap { doors.count > 1 ? ($0 + doors.count - 1) % doors.count : nil }
        let next = place.flatMap { doors.count > 1 ? ($0 + 1) % doors.count : nil }
        let title = PageTitle(
            name: door?.name ?? Self.unlisted(id), line: page?.line ?? "Nothing here yet",
            previous: previous.map { .door(Self.room, doors[$0].id) },
            next: next.map { .door(Self.room, doors[$0].id) },
            previousFocus: previous, nextFocus: next
        )
        return Screen(layout: .door, flip: .rows, slots: [
            .title: self.title,
            .navWord: SlotContent(id: "log.nav.doors", kind: .text, payload: .navWord("Doors")),
            .doorTitle: SlotContent(id: ContentID("log.door.\(id).title"), kind: .text, payload: .pageTitle(title)),
            .keystone: keystone,
            .caption: doorCaption(id),
            .page: SlotContent(id: ContentID("log.door.\(id).page"), kind: .rows,
                               payload: .ranked(RankedPageData(rows: page?.rows ?? [], accent: accent,
                                                               moreID: LogPages.moreID(id)))),
            .actionWord: doorFoot(id, name: door?.name ?? Self.unlisted(id)),
            .tess: nil,
        ])
    }

    /// A page that isn't on the dial: what a search found.
    private static func unlisted(_ id: String) -> String {
        id == LogPages.foundDoor ? "Found" : "All notes"
    }

    private func doorCaption(_ id: String) -> SlotContent? {
        Self.doorCaptions[id].map {
            SlotContent(id: ContentID("log.caption.\(id)"), kind: .text, payload: .lines([$0]))
        }
    }

    /// Add to All notes and look in it; every door can ask Tess.
    private func doorFoot(_ id: String, name: String) -> SlotContent {
        var steps = [ShellStep(id: "ask", verb: "Ask", object: "Tess about \(name)")]
        if id == "all" {
            steps.insert(ShellStep(id: "write", verb: "Add", object: "to \(name)"), at: 0)
        }
        if id == "all" || id == LogPages.foundDoor {
            // Found leads with looking again; All notes with adding.
            steps.insert(ShellStep(id: "find", verb: "Find", object: id == "all" ? "a note" : "something else"),
                         at: id == "all" ? 1 : 0)
        }
        return SlotContent(id: "log.action.door", kind: .action, payload: .action(steps, accent: accent))
    }

    // MARK: Level 2

    private func item(door id: String, id itemID: String) -> Screen {
        let door = facts.doors.first { $0.id == id }
        let rows = facts.pages.doors[id]?.rows ?? []
        let place = rows.firstIndex { $0.id == itemID }
        let previous = place.flatMap { rows.count > 1 ? ($0 + rows.count - 1) % rows.count : nil }
        let next = place.flatMap { rows.count > 1 ? ($0 + 1) % rows.count : nil }
        let page = facts.pages.items[itemID]
        let body: ItemBody = switch page?.kind {
        case let .list(_, lines): .checks(ChecksBody(lines: lines))
        case let .note(_, text): .text(TextBody(text: text))
        case nil: .siblings(SiblingsBody.make(rows: rows, current: itemID))
        }
        let title = PageTitle(
            name: page?.title ?? "Nothing here", line: page?.line ?? "",
            previous: previous.map { .item(Self.room, id, rows[$0].id) },
            next: next.map { .item(Self.room, id, rows[$0].id) }, isItem: true
        )
        return Screen(layout: .door, flip: .rows, slots: [
            .title: self.title,
            .navWord: SlotContent(id: ContentID("log.nav.door.\(id)"), kind: .text,
                                  payload: .navWord(door?.name ?? Self.unlisted(id))),
            .doorTitle: SlotContent(id: ContentID("log.item.\(id).\(itemID).title"), kind: .text,
                                    payload: .pageTitle(title)),
            .keystone: keystone,
            .caption: doorCaption(id),
            .page: SlotContent(id: ContentID("log.item.\(id).\(itemID).page"), kind: .rows,
                               payload: .item(ItemPageData(facts: page?.facts ?? [], body: body, accent: accent))),
            .actionWord: itemFoot(page),
            .tess: nil,
        ])
    }

    private func itemFoot(_ page: LogPages.Item?) -> SlotContent {
        let steps: [ShellStep] = switch page?.kind {
        // An empty list has nothing to check, so adding comes first.
        case let .list(_, lines) where lines.isEmpty: [ShellStep(id: "addLine", verb: "Add", object: "something to it")]
        case .list: [ShellStep(id: "checkNext", verb: "Check", object: "the next thing"),
                     ShellStep(id: "addLine", verb: "Add", object: "something to it")]
        case .note: [ShellStep(id: "edit", verb: "Write", object: "more")]
            + (page?.linked ?? []).prefix(3).map { ShellStep(id: $0.id, verb: "Open", object: $0.name) }
            + [ShellStep(id: "plan", verb: "Plan", object: "make it a list")]
        case nil: [ShellStep(id: "ask", verb: "Ask", object: "Tess about this")]
        }
        return SlotContent(id: "log.action.item", kind: .action, payload: .action(steps, accent: accent))
    }

    // MARK: Shared by both levels (same ids: the keystone, title, caption and action are not touched)

    private var title: SlotContent {
        SlotContent(id: "log.title", kind: .text, payload: .title("Log", accent: accent))
    }

    private var keystone: SlotContent {
        SlotContent(id: "log.wall", kind: .wall, payload: .wall(facts.words, label: "Your notes"))
    }

    private var caption: SlotContent {
        var hint = RoomHint(
            "Slide to lean the wall, tap a word to open it", .wallLean, .wallOpen,
            fact: facts.firstWritten.map { "Your first note is from \(LogPages.day($0, now: facts.now))" }
        )
        if facts.words.count(where: \.joins) > 1 {
            hint.then = [RoomHint("Hold a note and put it on another", .wallJoin)]
        }
        return SlotContent(id: "log.caption", kind: .text, payload: .hint(hint))
    }

    private var action: SlotContent {
        SlotContent(id: "log.action", kind: .action, payload: .action([
            ShellStep(id: "write", verb: "Write", object: "A note"),
            ShellStep(id: "speak", verb: "Speak", object: "To Tess"),
            ShellStep(id: "list", verb: "List", object: "A checklist"),
        ], accent: accent))
    }
}

extension NotesRoomContent.Facts {
    /// The Log's facts from the store, the same reads as `NotesLandingPage.load()`. Private notes are counted, never
    /// worded: a private row reads "Private note" and its time.
    @MainActor
    static func load(model: AppModel, scheme: ColorScheme) -> Self {
        let store = model.store
        let classes = model.classes
        let landing = NotesLanding(store: store, classes: classes)
        let notes = NoteList(store: store, classes: classes).recent(limit: 60)
        let unsorted = notes.filter { !landing.isPrivate($0) }
        let isPinned: (ObjectRecord) -> Bool = { store.value("pinned", of: $0) == .bool(true) }
        let open = unsorted.filter(isPinned) + unsorted.filter { !isPinned($0) }
        let hidden = notes.count - open.count
        let lists = NotesLandingFacts.load(store: store, classes: classes, lastSeen: nil, linkSuggest: false)
        let now = AppClock.now
        var facts = Self()
        facts.now = now
        let slate = scheme == .dark ? Color(hex: 0xA7BCD6) : Color(hex: 0x34506F)
        var pages = LogPages.load(model: model, now: now)
        for id in pages.doors.keys {
            let rows = pages.doors[id]?.rows.map { $0.shortened(by: LogWindow.shortName) } ?? []
            pages.doors[id]?.rows = rows
        }
        facts.words = wall(open, pages: pages, model: model)
        // The count and lines are the All notes page's own, so the dial and the page agree.
        let all = pages.doors["all"]?.rows ?? []
        var doors = [DialDoor(id: "all", name: "All notes", count: all.isEmpty ? nil : "\(all.count)",
                              color: Theme.Colors.ink,
                              label: open.first
                                  .map { "Newest \(NotesCopy.when($0.updatedAt, now: now, spoken: true))" },
                              lines: all.prefix(3).map { NotesLandingPage.phrase($0.title) })]
        for (id, name, color) in [
            ("tess", "From Tess", Theme.Colors.tess),
            ("pinned", "Pinned", NotesRoomContent.violet),
            ("mentions", "Mentions", Theme.Colors.ink),
        ] {
            let rows = pages.doors[id]?.rows ?? []
            doors.append(DialDoor(id: id, name: name, count: rows.isEmpty ? nil : "\(rows.count)", color: color,
                                  // An empty door says nothing beside the dial.
                                  lines: rows.prefix(3).map { NotesLandingPage.phrase($0.title) }))
        }
        if hidden > 0 || lists.hasPrivate {
            doors.append(DialDoor(id: "private", name: "Private", count: hidden > 0 ? "\(hidden)" : nil, color: slate,
                                  lines: ["\(max(hidden, 1)) private \(hidden == 1 ? "note" : "notes")"]))
        }
        facts.doors = doors
        let top = Array(lists.things.prefix(2).map(\.name))
        facts.sentence = notes.isEmpty ? "Write the first thing down"
            // Two short words that fit beside the switcher, never a sentence cut off.
            : top.first.map { "Mostly \($0)" }
            ?? NotesLandingWords.subtitle(hasNotes: lists.hasNotes, topThings: top).text
        facts.openDates = open.map(\.updatedAt)
        let written = NoteList(store: store, classes: classes).recent(limit: .max)
            .filter { !landing.isPrivate($0) }.map(\.createdAt)
        facts.firstWritten = written.count > 1 ? written.min() : nil
        facts.listDates = ListContents(store: model.store, classes: model.classes).lists()
            .filter { !$0.isDeleted && $0.id != Groceries.listID }.map(\.updatedAt)
        facts.widget = open.prefix(4).enumerated().map { index, note in
            let title = note.title.replacingOccurrences(of: "@", with: "")
            // The note's next line, which its title doesn't say; without one, what a tap does.
            let rest = NotesRoomContent.unstopped(
                LogPages.rest(of: store.value("body", of: note)?.stringValue ?? "")
            )
            return WidgetItem(id: note.id.uuidString, header: "Newest", big: title,
                              // Short enough to stay whole at large text.
                              middle: GalleyPages.capitalized(NotesCopy.when(note.updatedAt, now: now, spoken: true)),
                              small: rest.isEmpty ? "Tap to open it" : rest,
                              bigColor: WordWallView.color(WordWallLayout.colorIndex(index), scheme: scheme),
                              strikeable: false, bigShort: LogWindow.shortName(title))
        }
        facts.pages = pages
        facts.windows = windows(facts, model: model)
        return facts
    }

    /// Every note and every list with something left, pinned first and then newest first. A private one supplies no
    /// word.
    @MainActor
    private static func wall(_ notes: [ObjectRecord], pages: LogPages, model: AppModel) -> [WallWord] {
        let byID = Dictionary(notes.map { ("note:\($0.id.uuidString)", $0) }, uniquingKeysWith: { first, _ in first })
        let pinned = (pages.doors["pinned"]?.rows ?? []).map(\.id)
        let rest = (pages.doors["all"]?.rows ?? []).map(\.id).filter { !pinned.contains($0) }
        let shown = (pinned + rest).filter { id in
            guard case let .list(_, lines)? = pages.items[id]?.kind else { return byID[id] != nil }
            return pages.items[id]?.title != RecipeStock.privateItem && lines.contains { !$0.done }
        }.prefix(60)
        let list = NoteList(store: model.store, classes: model.classes)
        // Linked notes share a color, when both are on the wall.
        let sharing = WallLinks.sharing(Dictionary(uniqueKeysWithValues: shown.compactMap { byID[$0] }.map { note in
            (note.id.uuidString, list.linked(from: note).filter { byID["note:\($0.id.uuidString)"] != nil }
                .map(\.id.uuidString))
        }))
        return shown.enumerated().compactMap { index, id in
            let weight = 1 - Double(index) / Double(shown.count)
            if let note = byID[id] {
                var word = NotesWallWords.word(note, weight: weight, store: model.store, classes: model.classes)
                word.joins = true
                word.sharing = sharing[word.id]
                word.linked = list.joined(to: note).map { LogPages.linkName($0) }
                return word
            }
            guard let page = pages.items[id], case let .list(_, lines) = page.kind else { return nil }
            return WallWord(id: id, text: page.title, weight: weight, once: true, firstLine: LogWindow.leftLine(lines))
        }
    }

    /// What is on today comes first, then the newest, then what is left to do. A word with nothing in it is left out.
    @MainActor
    private static func windows(_ facts: Self, model: AppModel) -> [LogWindow] {
        let training = model.session?.workout ?? model.tonightWorkout(around: facts.now)
            ?? model.triedRoutine(now: facts.now)
            // The plan's own day, so a rest day brings back nothing about training.
            ?? model.plan.flatMap { model.ledger.dueToday(in: $0, now: facts.now) }
        let back = NotesBack(store: model.store, classes: model.classes).today(training: training, now: facts.now)
        let door = { (id: String) in facts.pages.doors[id]?.rows ?? [] }
        let left = LogWindow.left(in: facts.pages)
        var today = LogWindow.forToday(back, now: facts.now)
        // Beside a returning note, the line says what is next here: the list he is in the middle of.
        if let left {
            today?.line = left.line
        }
        return [
            today,
            facts.widget.isEmpty ? LogWindow.trySaying(line: facts.sentence)
                : LogWindow(name: LogWindow.newest, line: facts.sentence, items: facts.widget),
            left,
            LogWindow.rows(LogWindow.pinned, door("pinned"), many: { "\($0) pinned" },
                           small: { "Last changed \($0.value)" }),
            LogWindow.rows(LogWindow.tess, door("tess"), many: { "\($0) to sort" },
                           small: { _ in "Tap to sort it" }),
        ].compactMap(\.self)
    }
}

/// The Log as a room the standing shell holds (sheet 283 v5): its content, its intents and what it presents (the
/// note editor, the New note ask). Taps come back as intents: a door pushes its route, a word or row opens its
/// note, the action word writes, and back pops (restoring every place).
@MainActor
@Observable
final class NotesRoomDriver: ShellRoomDriver {
    let room = NotesRoomContent.room
    var accent: Color {
        NotesRoomContent.violet
    }

    let tessRoom: AppID? = .notes
    let flip = KeystoneFlip.rows
    let glyphRoom: GlyphKind.Room? = .log

    struct OpenNote: Identifiable {
        let id: UUID
    }

    var opened: OpenNote?
    var writing = false
    /// Naming a new list.
    var naming = false
    var draft = ""
    /// Asking what to look for, and what he last looked for.
    var looking = false
    @ObservationIgnored private var query = ""
    /// What was found, kept until something is written, so a redraw never searches again.
    @ObservationIgnored private var found: (query: String, revision: Int, pages: LogPages)?
    /// The list a line is being added to.
    var adding: UUID?
    var privatePage = false
    var allPage = false
    /// The wall (sheet 407). It lives here, so loading the room again never restarts it.
    @ObservationIgnored let wall = LeaningWall()

    var leaningWall: LeaningWall? {
        wall
    }

    var keystoneLine: String? {
        wall.line
    }

    var keystonePiece: (any KeystonePiece)? {
        wall
    }
    @ObservationIgnored weak var model: AppModel?
    @ObservationIgnored private weak var navigator: ShellNavigator?
    @ObservationIgnored private var facts = NotesRoomContent.Facts()

    func content(model: AppModel, scheme: ColorScheme) -> any RoomContent {
        logContent(model: model, scheme: scheme)
    }

    func logContent(model: AppModel, scheme: ColorScheme) -> NotesRoomContent {
        self.model = model
        wall.join = { [weak self] in self?.join($0, to: $1) }
        facts = .load(model: model, scheme: scheme)
        if !query.isEmpty {
            if found?.query != query || found?.revision != model.revision {
                found = (query, model.revision, .found(query, model: model, now: AppClock.now))
            }
            if let pages = found?.pages {
                facts.pages.doors.merge(pages.doors) { $1 }
                facts.pages.items.merge(pages.items) { mine, _ in mine }
            }
        }
        return NotesRoomContent(facts: facts)
    }

    func comingBack(model _: AppModel) -> RoomBack? {
        LogWindow.leftOff(in: facts.pages)
    }

    func handle(_ intent: ShellIntent, navigator: ShellNavigator) -> Bool {
        switch intent {
        case .done, .notNow:
            break
        case .back:
            return false
        case let .openDoor(id):
            navigator.push(.door(room, id))
        case let .openItem(id):
            open(id, navigator: navigator)
        case let .action(id):
            step(id, navigator: navigator)
        }
        return true
    }

    private func open(_ id: String, navigator: ShellNavigator) {
        let route = navigator.route
        // A word on the wall names its note by itself; the pages know it as a row.
        let id = route.level > 0 && UUID(uuidString: id) != nil ? "note:\(id)" : id
        if let item = LogPages.uuid(id, kind: "check") {
            toggle(item)
        } else if id == LogPages.privateRow {
            privatePage = true
        } else if id.hasPrefix("more:") {
            allPage = true
        } else if id == LogWindow.sayItem {
            draft = ""
            writing = true
        } else if route.level == 0 {
            if let uuid = UUID(uuidString: id) ?? LogPages.uuid(id, kind: "note") {
                opened = OpenNote(id: uuid)
            } else if facts.pages.items[id] != nil {
                // A list opens on its own page, with All notes behind it.
                navigator.go([.door(room, "all"), .item(room, "all", id)])
            }
        } else if route.level == 1 {
            navigator.push(.item(route.room, route.door ?? "all", id))
        } else {
            navigator.replace(.item(route.room, route.door ?? "all", id))
        }
    }

    private func step(_ id: String, navigator: ShellNavigator) {
        let page = navigator.route.item.flatMap { facts.pages.items[$0] }
        if let linked = LogPages.uuid(id, kind: "note") {
            // A note this one is linked with: its own page, or the editor for one older than the pages hold.
            if facts.pages.items[id] == nil {
                opened = OpenNote(id: linked)
            } else {
                open(id, navigator: navigator)
            }
            return
        }
        switch (id, page?.kind) {
        case (LogWindow.openBack, _):
            if let back = LogWindow.leftOff(in: facts.pages) {
                open(back.id, navigator: navigator)
            }
        case ("speak", _): TessVoice.shared.say("Say \"note: ...\" and I'll keep it")
        case ("ask", _): TessVoice.shared.say("Hold me and ask. I will answer about what is on this page")
        case let ("edit", .note(note, _)): opened = OpenNote(id: note)
        case let ("plan", .note(_, text)): makeList(text, navigator: navigator)
        case let ("checkNext", .list(_, lines)):
            if let next = lines.first(where: { !$0.done }) {
                toggle(next.id)
            } else {
                TessVoice.shared.say("Nothing left on it")
            }
        case let ("addLine", .list(list, _)):
            draft = ""
            adding = list
        case ("write", _):
            draft = ""
            writing = true
        case ("find", _):
            draft = ""
            self.navigator = navigator
            looking = true
        case ("list", _):
            draft = ""
            self.navigator = navigator
            naming = true
        default: break
        }
    }

    /// One note put on another on the wall: linked, with Undo.
    private func join(_ first: String, to second: String) {
        guard let model, let from = UUID(uuidString: first).flatMap({ model.store.object(id: $0) }),
              let other = UUID(uuidString: second).flatMap({ model.store.object(id: $0) }) else { return }
        let notes = NoteList(store: model.store, classes: model.classes)
        guard !notes.joined(to: from).contains(where: { $0.id == other.id }) else {
            TessVoice.shared.say("Already linked")
            return
        }
        guard let result = try? model.engine.perform(LinkNotes(note: from.id, to: other.id), by: .user) else {
            TessVoice.shared.say("Didn't save that. Try again")
            return
        }
        model.touch()
        TessVoice.shared.say(WallLinks.line(WallCarry.name(LogPages.linkName(from)),
                                            WallCarry.name(LogPages.linkName(other))), undo: result.record)
    }

    private func toggle(_ item: UUID) {
        guard let model, let object = model.store.object(id: item) else { return }
        let done = model.store.value("isDone", of: object) != .bool(true)
        guard let result = try? model.engine.perform(CheckListItem(item: item, done: done, time: AppClock.now),
                                                     by: .user)
        else {
            TessVoice.shared.say("Didn't save that. Try again")
            return
        }
        model.touch()
        TessVoice.shared.say(done ? "Checked" : "Unchecked", undo: result.record)
    }

    /// A note's lines become a list of the same name; one Undo takes it all back.
    private func makeList(_ text: String, navigator: ShellNavigator) {
        guard let model else { return }
        var lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard lines.count > 1 else {
            TessVoice.shared.say("Write one thing on each line first")
            return
        }
        let name = lines.removeFirst()
        guard let made = try? model.engine.perform(CreateList(name: name), by: .user) else {
            TessVoice.shared.say("Didn't save that. Try again")
            return
        }
        var records = [made.record]
        for line in lines {
            if let added = try? model.engine.perform(AddListItem(list: made.output.id, text: line), by: .user) {
                records.append(added.record)
            }
        }
        model.touch()
        TessVoice.shared.say("Made a list", takeBack: {
            for record in records.reversed() {
                model.engine.undo(record)
            }
            model.touch()
        })
        navigator.replace(.item(room, navigator.route.door ?? "all", "list:\(made.output.id.uuidString)"))
    }

    /// The foot's List: a new list by name, opened so its first thing can be added.
    func nameList() {
        guard let model else { return }
        let name = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = ""
        guard !name.isEmpty else { return }
        if looksLikeClaudeKey(name) {
            TessVoice.shared.say(claudeKeyLine)
            return
        }
        guard let made = try? model.engine.perform(CreateList(name: name), by: .user) else {
            TessVoice.shared.say("Didn't save that. Try again")
            return
        }
        // Groceries lives in the Galley, so it has no page here.
        guard made.output.id != Groceries.listID else {
            TessVoice.shared.say("Groceries is in the Galley")
            return
        }
        model.touch()
        if CreateList.wasRepeat(made.record) {
            TessVoice.shared.say("You already have that list")
        } else {
            TessVoice.shared.say("Made a list", undo: made.record)
        }
        navigator?.go([.door(room, "all"), .item(room, "all", "list:\(made.output.id.uuidString)")])
    }

    /// The foot's Find: every note and list that has his words, on a page of their own over All notes.
    func find() {
        let words = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = ""
        guard let model, !words.isEmpty else { return }
        if looksLikeClaudeKey(words) {
            TessVoice.shared.say(claudeKeyLine)
            return
        }
        query = words
        model.touch()
        navigator?.go([.door(room, LogPages.foundDoor)])
    }

    func addLine() {
        guard let model, let list = adding else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = ""
        guard !text.isEmpty else { return }
        if looksLikeClaudeKey(text) {
            TessVoice.shared.say(claudeKeyLine)
            return
        }
        guard let result = try? model.engine.perform(AddListItem(list: list, text: text), by: .user) else {
            TessVoice.shared.say("Didn't save that. Try again")
            return
        }
        model.touch()
        TessVoice.shared.say("Added", undo: result.record)
    }

    func presenter() -> AnyView {
        AnyView(NotesRoomPresenter(driver: self))
    }

    func write(reduceMotion: Bool) {
        guard let model else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if looksLikeClaudeKey(text) {
            draft = ""
            TessVoice.shared.say(claudeKeyLine)
            return
        }
        guard let result = try? model.engine.perform(CreateNote(body: text), by: .user) else {
            TessVoice.shared.say("Didn't save that. Try again")
            return
        }
        let isPrivate = model.store.value("isPrivate", of: result.output) == .bool(true)
        withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) {
            draft = ""
            model.touch()
        }
        TessVoice.shared.say(isPrivate ? "Private note, kept" : "Note kept", undo: result.record)
    }
}

/// The Log's presentations: the note editor and the New note ask.
private struct NotesRoomPresenter: View {
    @Bindable var driver: NotesRoomDriver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .sheet(item: $driver.opened) { note in
                NavigationStack { NoteEditor(noteID: note.id) }
            }
            .alert("New note", isPresented: $driver.writing) {
                TextField("", text: $driver.draft)
                Button("Keep") { driver.write(reduceMotion: reduceMotion) }
                Button("Cancel", role: .cancel) {}
            }
            .alert("New list", isPresented: $driver.naming) {
                TextField("", text: $driver.draft)
                Button("Make it") { driver.nameList() }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Find a note", isPresented: $driver.looking) {
                TextField("", text: $driver.draft)
                Button("Find") { driver.find() }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Add to the list", isPresented: Binding(get: { driver.adding != nil },
                                                           set: {
                                                               if !$0 {
                                                                   driver.adding = nil
                                                               }
                                                           })) {
                TextField("", text: $driver.draft)
                Button("Add") { driver.addLine() }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(isPresented: $driver.privatePage) {
                NavigationStack { PrivateNotesCover() }
            }
            .sheet(isPresented: $driver.allPage) { NotesView() }
    }
}

/// The private notes, as the old page draws them, opened from the Private door's count.
private struct PrivateNotesCover: View {
    @Namespace private var zoom
    @State private var note: NotesRoomDriver.OpenNote?

    var body: some View {
        NotesDoorPage(door: .privates, zoom: zoom) { note = .init(id: $0) }
            .sheet(item: $note) { note in
                NavigationStack { NoteEditor(noteID: note.id) }
            }
    }
}

/// The Log alone in the standing shell (`-shell` on the simulator, and the registry's Log entry).
struct NotesShellHost: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var navigator = ShellNavigator(root: .landing(NotesRoomContent.room))
    @State private var driver = NotesRoomDriver()

    var body: some View {
        let _ = model.revision
        ShellView(room: AnyRoomContent(base: driver.content(model: model, scheme: scheme)), navigator: navigator,
                  accent: driver.accent, act: handle)
            .environment(\.shellGlyphRoom, driver.glyphRoom)
            .background { driver.presenter() }
        #if DEBUG
            .task {
                NotesDemo.seedIfRequested(model)
                await ShellStills.walk(navigator, room: NotesRoomContent.room)
            }
        #endif
    }

    private func handle(_ intent: ShellIntent) {
        if !driver.handle(intent, navigator: navigator), intent == .back {
            navigator.pop()
        }
    }
}

#if DEBUG
    /// `-shellDoor all` (simulator only, LaunchFlags): opens that door 2 s after launch and, with `-shellBack`,
    /// comes back 3 s later, so stills and recordings can catch the merge and the split.
    @MainActor
    enum ShellStills {
        static func walk(_ navigator: ShellNavigator, room: String) async {
            guard let door = LaunchFlags.value(after: "-shellDoor") else { return }
            try? await Task.sleep(for: .seconds(2))
            navigator.push(.door(room, door))
            guard LaunchFlags.has("-shellBack") else { return }
            try? await Task.sleep(for: .seconds(3))
            navigator.pop()
        }

        /// `-shellWalk log` (simulator only): from Bridge into that room 3 s after launch, its All notes door 2.5 s
        /// later, back up, and back to Bridge, 2.5 s apart; for recordings of every move.
        static func walkRoot(_ navigator: ShellNavigator) async {
            guard let room = LaunchFlags.value(after: "-shellWalk") else { return }
            try? await Task.sleep(for: .seconds(3))
            navigator.push(.landing(room))
            if let door = LaunchFlags.value(after: "-shellDoor") {
                try? await Task.sleep(for: .seconds(2.5))
                navigator.push(.door(room, door))
                guard LaunchFlags.has("-shellBack") else { return }
                try? await Task.sleep(for: .seconds(2.5))
                navigator.pop()
            }
            guard LaunchFlags.has("-shellBack") else { return }
            try? await Task.sleep(for: .seconds(2.5))
            navigator.pop()
        }
    }
#endif
