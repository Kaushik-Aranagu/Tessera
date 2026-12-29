import SwiftUI
import TesseraCore

/// What is behind the doors of a room he made, read for the route on screen: plain values, so `DocumentRoom` stays pure.
/// A door for each pick, then every one of them, then what it keeps (sheet 397).
struct MadeRoomPages {
    var kind = ""
    var doors: [TrackedPages.Door] = []
    /// The open door's rows; empty on the landing.
    var rows: [TrackedPages.Row] = []
    var keeps: [TrackedPages.Keep] = []

    static let keepPrefix = "keep:"
    /// A page of up to seven rows fills its block by rank; past that it is a list he scrolls.
    static let ranked = RankedLayout.maxRows

    /// The doors that open a page here. A thing's own door opens the thing.
    var pages: [TrackedPages.Door] {
        doors.filter {
            if case .thing = $0.kind { false } else { true }
        }
    }

    func dial(accent: Color) -> [DialDoor] {
        doors.map { door in
            DialDoor(id: door.id, name: door.name, color: door.kind == .keeps ? Theme.Colors.Accent.chart : accent,
                     lines: door.lines)
        }
    }

    /// "a number" as a line of its own: "A number".
    static func sentence(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }

    func focus(_ door: TrackedPages.Door) -> Int? {
        doors.firstIndex { $0.id == door.id }
    }
}

extension DocumentRoom {
    /// A page behind a door: the title, keystone and caption stay as they are, and the page takes the rest.
    func level(_ route: ShellRoute, title: String?, keystone: SlotContent?, caption: SlotContent?) -> Screen? {
        guard let pages, let id = route.door, let door = pages.pages.first(where: { $0.id == id }) else { return nil }
        let isItem = route.level > 1
        let item = isItem ? pages.keeps.first { MadeRoomPages.keepPrefix + $0.key == route.item } : nil
        if isItem, item == nil {
            return nil
        }
        return Screen(layout: route.layout, slots: [
            .title: title.map {
                SlotContent(id: "chart.title.title", kind: .text, payload: .title($0, accent: accent))
            },
            .navWord: SlotContent(id: isItem ? "chart.nav.keeps" : "chart.nav.doors", kind: .text,
                                  payload: .navWord(isItem ? door.name : "Doors")),
            .doorTitle: SlotContent(id: ContentID("chart.\(route.description).title"), kind: .text,
                                    payload: .pageTitle(item.map { itemTitle($0, door: door, in: pages, route: route) }
                                        ?? doorTitle(door, in: pages, route: route))),
            .keystone: keystone,
            .caption: caption,
            .page: item.map { itemPage($0, route: route) } ?? doorPage(door, in: pages, route: route),
            .actionWord: item.map(itemFoot) ?? levelFoot(door),
            .tess: nil,
        ])
    }

    private func doorTitle(_ door: TrackedPages.Door, in pages: MadeRoomPages, route: ShellRoute) -> PageTitle {
        let all = pages.pages
        let line = door.lines.joined(separator: ", ")
        guard all.count > 1, let at = all.firstIndex(where: { $0.id == door.id }) else {
            return PageTitle(name: door.name, line: line)
        }
        let (previous, next) = (all[(at + all.count - 1) % all.count], all[(at + 1) % all.count])
        return PageTitle(name: door.name, line: line, previous: .door(route.room, previous.id),
                         next: .door(route.room, next.id), previousFocus: pages.focus(previous),
                         nextFocus: pages.focus(next))
    }

    private func itemTitle(_ keep: TrackedPages.Keep, door: TrackedPages.Door, in pages: MadeRoomPages,
                           route: ShellRoute) -> PageTitle
    {
        let all = pages.keeps
        let line = keep.isOut ? "Taken out, what you said is kept" : MadeRoomPages.sentence(keep.hint)
        guard all.count > 1, let at = all.firstIndex(of: keep) else {
            return PageTitle(name: keep.name, line: line, isItem: true)
        }
        func stop(_ index: Int) -> ShellRoute {
            .item(route.room, door.id, MadeRoomPages.keepPrefix + all[index % all.count].key)
        }
        return PageTitle(name: keep.name, line: line, previous: stop(at + all.count - 1), next: stop(at + 1),
                         isItem: true)
    }

    private func doorPage(_ door: TrackedPages.Door, in pages: MadeRoomPages, route: ShellRoute) -> SlotContent {
        let id = ContentID("chart.\(route.description).page")
        if door.kind == .keeps {
            let rows = pages.keeps.map { keep in
                LevelRow(id: MadeRoomPages.keepPrefix + keep.key, title: keep.name,
                         sub: keep.isOut ? "Taken out, what you said is kept" : keep.hint)
            }
            return SlotContent(id: id, kind: .rows, payload: .ranked(RankedPageData(rows: rows, accent: accent)))
        }
        guard pages.rows.count <= MadeRoomPages.ranked else {
            let rows = pages.rows.map { row in
                let amount = row.value.isEmpty ? "" : "\(row.value) \(row.unit)"
                return ShellRow(id: row.id.uuidString, title: row.title,
                                detail: [amount, row.sub].filter { !$0.isEmpty }.joined(separator: ", "),
                                isPrivate: row.isPrivate)
            }
            return SlotContent(id: id, kind: .list, payload: .list(rows))
        }
        let rows = pages.rows.map { row in
            LevelRow(id: row.id.uuidString, title: row.title, value: row.value, unit: row.unit, sub: row.sub,
                     isPrivate: row.isPrivate)
        }
        return SlotContent(id: id, kind: .rows, payload: .ranked(RankedPageData(rows: rows, accent: accent)))
    }

    private func itemPage(_ keep: TrackedPages.Keep, route: ShellRoute) -> SlotContent {
        let facts = keep.count == 0 ? []
            : [ItemFact(number: "\(keep.said)", unit: "of \(keep.count)", label: "have it")]
        let body = keep.recent.isEmpty ? "Nothing said for it yet" : keep.recent.joined(separator: "\n")
        return SlotContent(id: ContentID("chart.\(route.description).page"), kind: .rows,
                           payload: .item(ItemPageData(facts: facts, body: .text(TextBody(text: body)),
                                                       accent: accent)))
    }

    private func levelFoot(_ door: TrackedPages.Door) -> SlotContent {
        let object = door.kind == .keeps ? "what else to keep" : "the next one, or a change"
        return SlotContent(id: ContentID("chart.action.level.\(door.kind == .keeps)"), kind: .action,
                           payload: .action([ShellStep(id: "say", verb: "Say", object: object)], accent: accent))
    }

    private func itemFoot(_ keep: TrackedPages.Keep) -> SlotContent {
        var steps: [ShellStep] = []
        if keep.canGo {
            steps.append(keep.isOut
                ? ShellStep(id: "back:\(keep.key)", verb: "Put back", object: "with what you said")
                : ShellStep(id: "out:\(keep.key)", verb: "Take out", object: "what you said stays"))
        }
        if !keep.isOut {
            steps.append(ShellStep(id: "name:\(keep.key)", verb: "Rename", object: "what you said stays"))
        }
        steps.append(ShellStep(id: "say", verb: "Say", object: "what to change"))
        return SlotContent(id: ContentID("chart.action.\(steps[0].id)"), kind: .action,
                           payload: .action(steps, accent: accent))
    }
}

extension ChartRoomModel {
    /// The doors of the room on screen, and what the open one holds; nil for a room that isn't one of his kinds.
    func pages(for route: ShellRoute?) -> MadeRoomPages? {
        guard let engine else { return nil }
        var bind = RoomBind(store: engine.store, classes: engine.classes)
        bind.now = { AppClock.now }
        guard let tracked = TrackedPages(shown.core, bind: bind) else { return nil }
        var pages = MadeRoomPages(kind: tracked.kind, doors: tracked.doors)
        guard let id = route?.door, let door = pages.doors.first(where: { $0.id == id }) else { return pages }
        if door.kind == .keeps {
            pages.keeps = tracked.keeps
        } else {
            pages.rows = tracked.rows(of: door)
        }
        return pages
    }

    /// Gives a detail the name he typed. A name it can't take is said in the room, and the old one stays.
    func rename(_ keep: TrackedPages.Keep, to name: String) {
        guard let engine, pending == nil, let kind = pages(for: nil)?.kind else { return }
        do {
            let done = try engine.perform(ChangeKeeps(kind: kind, rename: [.init(keep.key, to: name)]), by: .user)
            reload()
            tick()
            showReceipt(done.output.say) { [weak self] in
                engine.undo(done.record)
                self?.reload()
            }
        } catch let ActionError.invalidArguments(_, reason) {
            refuse(reason)
        } catch {
            refuse("That did not change its name")
        }
    }

    /// Takes a detail out of the room, or puts it back. What he said for it is never touched.
    func setKeep(_ key: String, out: Bool) {
        guard let engine, pending == nil, let kind = pages(for: nil)?.kind else { return }
        do {
            let change = ChangeKeeps(kind: kind, out: out ? [key] : [], back: out ? [] : [key])
            let done = try engine.perform(change, by: .user)
            reload()
            tick()
            // The landing's own receipt is a level up, so Tess's line says it here, with Undo.
            TessVoice.shared.say(done.output.say, takeBack: { [weak self] in
                engine.undo(done.record)
                self?.reload()
            })
        } catch let ActionError.invalidArguments(_, reason) {
            TessVoice.shared.say(reason)
        } catch {
            TessVoice.shared.say("That did not change what it keeps")
        }
    }
}
