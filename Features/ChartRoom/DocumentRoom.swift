import SwiftUI
import TesseraCore

/// The Chart room as content for the standing shell (R1 spec section 6): a `RoomContent` that answers
/// `screen(for:state:)` from a document's parts, so the shell, its moves and back work unchanged. Parts that fit an
/// existing `SlotPayload` use it (title, caption, needs, doors, the action word); free compositions use the one new
/// `SlotKind.parts`. Pure: no views, no store reads; the caller resolves binds and passes the nodes.
struct DocumentRoom: RoomContent {
    static let room = "chart"

    /// The places the blank frame outlines (sheet 357), in reading order, with the name each carries.
    static let outlined: [(place: Place, name: String)] = [
        (.title, "Title"), (.switcher, "Line"), (.keystone, "Keystone"), (.caption, "Caption"), (.widget, "Widget"),
        (.dial, "Doors"),
    ]

    /// What goes in each, in his words rather than ours (sheet 395); an example says what it would put there.
    static let plain: [Place: String] = [
        .title: "Its name", .switcher: "How it's going", .keystone: "The number that matters",
        .caption: "What the number means", .widget: "What you said last", .dial: "Its doors",
    ]

    /// What the foot says before the room has a word of its own (on the phone; the board shows the next sentence).
    static let sayObject = "what to build"

    let nodes: [Place: [PartNode]]
    /// The places a pending patch fills: drawn at 38% until it sets.
    var ghost: Set<Place> = []
    var accent: Color = Theme.Colors.Accent.chart
    /// The small line the Say word carries (it names the place he pointed at).
    var sayObject = DocumentRoom.sayObject
    /// While the history is open the foot reads Close (and Go back while a version is previewed).
    var footSteps: [ShellStep]?
    /// The empty Chart room's dial: everything he has made, last opened first (sheet 400).
    var made: [MadeRooms.Room] = []
    /// The doors of a room he made, and the open one's page.
    var pages: MadeRoomPages?
    /// Where back goes from the landing: Bridge, or the Chart room he opened it from.
    var back = "Bridge"
    /// How the room looks beyond its color (`RoomKit.looks`): spacing, number size, movement, its small drawing.
    var look: [String: String] = [:]

    func screen(for route: ShellRoute, state: RoomState) -> Screen {
        func slot(_ place: Place, _ kind: SlotKind, _ payload: SlotPayload?, id: String? = nil) -> SlotContent? {
            guard let payload else { return nil }
            let ids = (nodes[place] ?? []).map(\.id).joined(separator: ",")
            return SlotContent(id: ContentID(id ?? "chart.\(place.rawValue).\(ids)"), kind: kind, payload: payload,
                               ghost: ghost.contains(place))
        }
        let words = switcherWords
        let windows = needsWindows
        let window = windows.isEmpty ? 0 : ((state.switcherIndex % windows.count) + windows.count) % windows.count
        let needs = windows.isEmpty ? needsLines : windows[window]
        let cards = widgetCards
        let card = cards.isEmpty ? nil : cards[((state.widgetIndex % cards.count) + cards.count) % cards.count]
        let focus = doors.isEmpty ? nil : doors[((state.dialFocus % doors.count) + doors.count) % doors.count]
        func tree(_ place: Place) -> SlotPayload? {
            guard let list = nodes[place], !list.isEmpty else { return nil }
            let fitted = PartLook(look).fitted(list, height: ShellLayout.ownFrame(place).height)
            let shown: [PartNode] = fitted.look == .designed ? fitted.nodes
                : fitted.nodes.map { .looked($0, fitted.look) }
            // The Line runs the whole 354 pt unless the Needs beside it has words.
            let width: CGFloat? = place == .switcher && needs.isEmpty ? 354 : nil
            return .parts(PartTree(nodes: shown, accent: accent, width: width))
        }
        let title = nodes[.title]?.compactMap { node -> String? in
            if case let .title(_, text) = node {
                text
            } else {
                nil
            }
        }.first
        let caption = captionLines
        let keystone = slot(.keystone, .parts, tree(.keystone))
        let captionSlot = caption.isEmpty ? nil : slot(.caption, .text, .lines(caption))
        if route.level > 0, let page = level(route, title: title, keystone: keystone, caption: captionSlot) {
            return page
        }
        return Screen(layout: .landing, slots: [
            .title: title.flatMap { text in
                slot(.title, .text, .title(text, accent: accent))
            },
            .navWord: SlotContent(id: ContentID("chart.nav.\(back)"), kind: .text, payload: .navWord(back)),
            .switcher: words.isEmpty ? slot(.switcher, .parts, tree(.switcher))
                : slot(.switcher, .switcher, .switcher(across: words, vertical: []), id: "chart.switcher.words"),
            .needs: needs.isEmpty ? nil : slot(.needs, .text, .lines(needs), id: "chart.needs.\(window)"),
            .keystone: keystone,
            .caption: captionSlot,
            .widget: cards.isEmpty ? slot(.widget, .parts, tree(.widget))
                : slot(.widget, .widget, .widget(cards), id: "chart.widget.cards"),
            .glyph: glyph(card: card, own: slot(.glyph, .parts, tree(.glyph))),
            .dial: doors.isEmpty ? nil : slot(.dial, .dial, .dial(doors), id: "chart.dial"),
            .doorSummary: focus.flatMap { door in
                door.label == nil && door.lines.isEmpty ? nil
                    : slot(.doorSummary, .summary, .summary(door), id: "chart.summary.\(door.id)")
            },
            .actionWord: foot,
            .tess: nil,
        ])
    }

    /// The small drawing beside the widget: the one he put there, else the one he named for the room, else the one that
    /// follows the card's words.
    private func glyph(card: WidgetItem?, own: SlotContent?) -> SlotContent? {
        guard look["glyph"] != "off" else { return nil }
        if let own {
            return own
        }
        if let named = look["glyph"], let payload = LookGlyph.payload(named, accent: accent) {
            let kind: SlotKind = if case .parts = payload { .parts } else { .glyph }
            return SlotContent(id: ContentID("chart.glyph.look.\(named)"), kind: kind, payload: payload,
                               ghost: ghost.contains(.glyph))
        }
        return card.map {
            SlotContent(id: ContentID("chart.glyph.\($0.id)"), kind: .glyph, payload: .glyph($0, color: accent),
                        ghost: ghost.contains(.glyph))
        }
    }

    // MARK: Words

    private var captionLines: [String] {
        (nodes[.caption] ?? []).flatMap { node -> [String] in
            switch node {
            case let .line(_, text): [text]
            case let .lines(_, texts): texts
            default: []
            }
        }
    }

    private var needsLines: [String] {
        (nodes[.needs] ?? []).flatMap { node -> [String] in
            if case let .lines(_, texts) = node {
                texts
            } else {
                []
            }
        }
    }

    /// Whether a place turns under his finger: the Switcher with its words, the widget with its cards. The shell draws
    /// those and takes their touches, so nothing may lie over them.
    static func turns(_ place: Place, in nodes: [Place: [PartNode]]) -> Bool {
        (nodes[place] ?? []).contains { node in
            switch (place, node) {
            case let (.switcher, .line(_, text)): text.contains("|")
            case let (.widget, .lines(_, texts)): texts.contains { $0.contains("|") }
            default: false
            }
        }
    }

    /// The Switcher's across words (a `line` part with `words`), pipe-joined in its node.
    private var switcherWords: [String] {
        (nodes[.switcher] ?? []).flatMap { node -> [String] in
            guard case let .line(_, text) = node, text.contains("|") else { return [] }
            return text.split(separator: "|").map(String.init)
        }
    }

    /// The Needs for each Switcher word (a `lines` part with `windows`): each window two pipe-joined lines.
    private var needsWindows: [[String]] {
        (nodes[.needs] ?? []).flatMap { node -> [[String]] in
            guard case let .lines(_, texts) = node, texts.contains(where: { $0.contains("|") }) else { return [] }
            return texts.map { text in
                var lines = text.split(separator: "|").map(String.init)
                _ = RecordColor.take(from: &lines)
                return lines
            }
        }
    }

    /// The widget's items (a `list` part with `cards`), pipe-joined: why it is here, its name, a line about it, a
    /// smaller line and a color role. A room made while the widget had one line has the role earlier.
    private var widgetCards: [WidgetItem] {
        (nodes[.widget] ?? []).flatMap { node -> [WidgetItem] in
            guard case let .lines(id, texts) = node, texts.contains(where: { $0.contains("|") }) else { return [] }
            return texts.enumerated().map { index, text in
                var f = text.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
                let color = RecordColor.take(from: &f)
                func at(_ i: Int) -> String {
                    f.indices.contains(i) ? f[i] : ""
                }
                return WidgetItem(id: "\(id).\(index)", header: at(0), big: at(1), middle: at(2), small: at(3),
                                  bigColor: color, strikeable: false)
            }
        }
    }

    /// The doors (a `doors` part): name, then the summary's label and lines, pipe-joined. A door named `wine`-last
    /// carries the wine.
    private var doors: [DialDoor] {
        if nodes[.dial] != nil {
            return pages?.dial(accent: accent) ?? ownDoors
        }
        return made.map { room in
            DialDoor(id: room.route, name: room.title, color: room.accent, lines: room.fact.isEmpty ? [] : [room.fact])
        }
    }

    private var ownDoors: [DialDoor] {
        (nodes[.dial] ?? []).flatMap { node -> [DialDoor] in
            guard case let .doors(_, names) = node else { return [] }
            return names.enumerated().map { index, record in
                var f = record.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
                let color = RecordColor.take(from: &f)
                if f.last == "" {
                    f.removeLast()
                }
                return DialDoor(id: "chart.door.\(index)", name: f.first ?? "",
                                color: color ?? accent,
                                label: f.count > 1 && !f[1].isEmpty ? f[1] : nil, lines: Array(f.dropFirst(2)))
            }
        }
    }

    /// The foot: the room's own action word when it has one (and the grant for what it does), then Say. A
    /// swipe across the word turns to the next.
    private var foot: SlotContent {
        if let footSteps, let first = footSteps.first {
            return SlotContent(id: ContentID("chart.action.history.\(first.id)"), kind: .action,
                               payload: .action(footSteps, accent: accent))
        }
        var steps: [ShellStep] = []
        for node in nodes[.actionWord] ?? [] {
            if case let .actionWord(id, verb, object, _) = node {
                steps.append(ShellStep(id: "does:\(id)", verb: verb, object: object, hold: false))
            }
        }
        steps.append(ShellStep(id: "say", verb: "Say", object: sayObject))
        let first = steps.first?.id ?? "say"
        return SlotContent(id: ContentID("chart.action.\(first)"), kind: .action,
                           payload: .action(steps, accent: accent), ghost: ghost.contains(.actionWord))
    }
}
