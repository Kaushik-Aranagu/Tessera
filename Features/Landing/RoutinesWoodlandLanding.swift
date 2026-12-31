import SwiftUI
import TesseraCore

/// The Watch landing (Routines; sheet 283 on the shared scaffold): the woodland of 268 in the keystone, spanning the
/// phone's width; the switcher across Evening, Night, Morning with the needs beside it; the widget (news from his own
/// days) with a bird-and-flower glyph; the groves on the dial; what is next at the foot. Private routines read
/// "Private routine" here and never leave the phone: nothing on this page reaches Claude, a widget or a backup.
struct RoutinesWoodlandLandingPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var focus = 0
    @State private var selected: UUID?
    @State private var planting = false
    @State private var draft = ""
    @State private var switcherIndex = WatchTime.current(AppClock.now).rawValue
    @State private var switcherVerticalIndex = 0
    @State private var widgetIndex = 0
    @State private var waterRequest: WoodlandWaterRequest?
    /// The keystone hands the widget its item: the bird on arrival, petals when the item changes.
    @State private var handOver = WatchHandOver.Moment(kind: .bird, at: Date())

    static let accent = WatchRoomContent.accent
    static let wine = WatchRoomContent.wine

    var body: some View {
        let _ = model.revision
        let facts = WatchRoomContent.Facts.load(model: model, scheme: scheme, selected: selected)
        let time = WatchTime(rawValue: switcherIndex) ?? .evening
        LandingScaffold(title: "Watch", accent: Self.accent, navWord: "Bridge", onBack: { dismiss() },
                        onTitle: { model.open(.routinesBrowse) },
                        switcher: WatchTime.allCases.map(\.word),
                        switcherIndex: $switcherIndex, switcherVerticalIndex: $switcherVerticalIndex,
                        needs: facts.needs(time),
                        keystone: { keystone(facts) },
                        caption: facts.caption,
                        widget: facts.widget, widgetIndex: $widgetIndex,
                        openWidget: { item in
                            if let id = UUID(uuidString: item.id) {
                                model.open(.object(id))
                            } else {
                                model.open(.routinesBrowse)
                            }
                        },
                        glyph: { item in LandingGlyph(item: item, color: item.bigColor ?? Self.accent, room: .watch) },
                        doors: facts.doors, focus: $focus,
                        openDoor: { _ in model.open(.routinesBrowse) },
                        action: footAction(facts, time), summaryStyle: .grow)
            .overlay { WatchHandOver(moment: handOver) }
            .onAppear { handOver = .init(kind: .bird, at: Date()) }
            .onChange(of: widgetIndex) { _, index in
                handOver = .init(kind: index == 0 ? .bird : .petals, at: Date())
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationBarBackButtonHidden(true)
            .alert("Plant a routine", isPresented: $planting) {
                TextField("Read after Journal", text: $draft)
                Button("Plant") {
                    if let id = WatchActions.plant(draft, model: model) {
                        model.open(.object(id))
                    }
                    draft = ""
                }
                Button("Cancel", role: .cancel) {}
            }
    }

    // MARK: Keystone

    /// The woodland is wider than the slot: it spans the phone (402 pt) and dissolves into the page at both edges.
    private func keystone(_ facts: WatchRoomContent.Facts) -> some View {
        RoutinesWoodlandScene(trees: facts.trees, selected: selected, hour: WatchActions.hour(facts.now), tap: { id in
            if selected == id {
                model.open(.object(id))
            } else {
                withTesseraAnimation(Theme.Motion.snappy, reduceMotion: reduceMotion) { selected = id }
            }
        }, water: { id in
            WatchActions.water(id, name: facts.trees.first { $0.id == id }?.name ?? "It", model: model)
        }, waterRequest: waterRequest)
            .frame(width: LandingKeystone<EmptyView>.size.width, height: LandingKeystone<EmptyView>.size.height)
            .accessibilityLabel("Your woodland")
    }

    // MARK: Foot

    /// Verb over object (283 v3), from the shared steps, the first at the foot and the rest across. Begin opens a
    /// whole-screen mode only the shell has, so it is left out here.
    private func footAction(_ facts: WatchRoomContent.Facts, _ time: WatchTime) -> LandingFootAction {
        let steps = facts.steps(time).filter { $0.id != "begin" }
        let first = steps.first ?? ShellStep(id: "plant", verb: "Plant", object: "a routine")
        let alternates = steps.dropFirst().map { step in
            LandingFootAction.Step(verb: step.verb, object: step.object) { act(step.id, facts) }
        }
        return LandingFootAction(word: first.verb, object: first.object, hint: "\(first.verb) \(first.object)",
                                 alternates: Array(alternates)) { act(first.id, facts) }
    }

    private func act(_ step: String, _ facts: WatchRoomContent.Facts) {
        switch step {
        case "water":
            guard let target = facts.waterTarget else { return }
            waterRequest = WoodlandWaterRequest(id: target.id, at: Date())
            WatchActions.water(target.id, name: target.name, model: model)
        case "pause":
            WatchActions.togglePause(model: model)
        default:
            draft = ""
            planting = true
        }
    }
}

// MARK: - Words

/// The switcher's three parts of the day (283): Evening (noon to 9 pm), Night (9 pm to 4 am), Morning (4 am to noon).
enum WatchTime: Int, CaseIterable {
    case evening, night, morning

    var word: String {
        switch self {
        case .evening: "Evening"
        case .night: "Night"
        case .morning: "Morning"
        }
    }

    /// "this evening", "tonight", "this morning".
    var phrase: String {
        switch self {
        case .evening: "this evening"
        case .night: "tonight"
        case .morning: "this morning"
        }
    }

    static func of(minute: Int) -> WatchTime {
        switch minute {
        case 240 ..< 720: .morning
        case 720 ..< 1260: .evening
        default: .night
        }
    }

    static func current(_ now: Date, calendar: Calendar = .current) -> WatchTime {
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        return of(minute: (parts.hour ?? 12) * 60 + (parts.minute ?? 0))
    }
}

enum WatchWords {
    struct Entry: Equatable {
        let name: String
        /// Its usual start, minutes after midnight; nil when it has no usual time (it counts as evening).
        let minute: Int?
        let done: Bool
        /// Due today and not put off (only today's routines count in the needs).
        var due = true
        /// What it comes right after was just done, so it is next.
        var isCued = false
        var id: UUID?
        /// What it comes right after; nil when private.
        var after: String?
    }

    /// The most characters the needs' first line holds (150 pt of Figtree 600 15).
    static let needsMost = 21

    /// The routine the needs name for one part of the day: one whose cue was just done, else the first by time.
    static func next(_ time: WatchTime, _ entries: [Entry]) -> Entry? {
        open(time, entries).first
    }

    private static func open(_ time: WatchTime, _ entries: [Entry]) -> [Entry] {
        // One with a time comes first: that is what is next.
        entries.filter { $0.due && !$0.done && part($0) == time }.sorted {
            ($0.isCued ? 0 : 1, $0.minute ?? .max) < ($1.isCued ? 0 : 1, $1.minute ?? .max)
        }
    }

    private static func part(_ entry: Entry) -> WatchTime {
        WatchTime.of(minute: entry.minute ?? 1080)
    }

    /// The two needs lines beside the switcher (283): the next one in that part of the day and what brings it, then
    /// the one after it. No counts, and never "N of M".
    static func needs(_ time: WatchTime, _ entries: [Entry]) -> [String] {
        let open = open(time, entries)
        guard let next = open.first else {
            let isDone = entries.contains { $0.done && part($0) == time }
                && !entries.contains { !$0.due && !$0.done && part($0) == time }
            return [isDone ? "All done \(time.phrase)" : "Nothing \(time.phrase)", "A quiet \(time.word.lowercased())"]
        }
        let clock = next.minute.map(RoutinesLandingWords.clock)
        if let after = next.after {
            if next.isCued {
                return ["\(next.name) is next", "\(after) is done"]
            }
            let whole = "\(next.name), after \(after)"
            guard whole.count <= needsMost else { return [next.name, "After \(after)"] }
            return [whole, then(open) ?? clock.map { "Around \($0)" } ?? "Any time today"]
        }
        let first = clock.map { "\(next.name), \($0)" } ?? next.name
        guard first.count <= needsMost else { return [next.name, "Around \(clock ?? "")"] }
        return [first, then(open) ?? (clock == nil ? "Any time today" : "Then a quiet \(time.word.lowercased())")]
    }

    /// "Then Tidy, 10 pm"; the name alone when both are too long for the line.
    private static func then(_ open: [Entry]) -> String? {
        guard let second = open.dropFirst().first else { return nil }
        let whole = "Then \(second.name)" + (second.minute.map { ", \(RoutinesLandingWords.clock($0))" } ?? "")
        return whole.count <= needsMost ? whole : "Then \(second.name)"
    }

    /// What the foot's Water waters: the tree named in the caption, else the thirstiest, else the first due today.
    static func waterTarget(_ facts: RoutinesWoodlandFacts, selected: UUID?,
                            later: Set<UUID> = []) -> WoodlandTree?
    {
        if let selected, let tree = facts.trees.first(where: { $0.id == selected }) {
            return tree
        }
        // One he put off today is not offered while there is another.
        let trees = facts.trees.filter { !later.contains($0.id) }
        let thirsty = trees.filter { $0.health.isWithering || $0.health.isBare }
            .max { $0.health.consecutive < $1.health.consecutive }
        return thirsty ?? trees.first { $0.dueToday && !$0.doneToday } ?? trees.first ?? facts.trees.first
    }

    /// The caption at rest: how to touch the woodland, longest first.
    static func restCaption(hasTrees: Bool) -> [String] {
        hasTrees ? [MeadowFacts.hint, "Hold a flower when done"]
            : [MeadowFacts.empty, "Nothing planted yet"]
    }
}

/// One update row in the brief (contract §5, 64 pt slot, 17 pt light with the name in 600): tap opens, swipe right
/// starts it, swipe left is Not now. Both swipes go through the one gesture policy (`rowSwipe`).
struct RoutineUpdateRow: View {
    let update: RoutinesWoodlandFacts.Update
    let open: () -> Void
    let done: () -> Void
    let notNow: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pull: CGFloat = 0
    @State private var handled = false
    @State private var cue = HapticCue()

    var body: some View {
        Button {
            guard !handled else { return }
            open()
        } label: {
            line
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: pull)
        .rowSwipe(.both, limit: 150, onEvent: swiped)
        .tesseraFeedback(cue)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(update.text)
        .accessibilityHint("Opens it")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Start") { done() }
        .accessibilityAction(named: "Not now") { notNow() }
    }

    private var line: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Array(Self.forms(name: update.name, rest: update.rest).enumerated()), id: \.offset) { _, form in
                words(form.name, form.rest)
            }
        }
    }

    /// Longest first: the whole sentence, its short form, the name alone, then the name cut on whole words. Never
    /// wrapped, never "...".
    static func forms(name: String, rest: String) -> [(name: String, rest: String)] {
        var forms: [(name: String, rest: String)] = [(name, rest), (name, short(rest)), (name, "")]
        let parts = name.split(separator: " ")
        if parts.count > 1 {
            let small: Set = ["and", "the", "a", "an", "of", "to", "in", "on", "or", "for", "with", "at"]
            for count in stride(from: parts.count - 1, through: 1, by: -1)
                where !small.contains(parts[count - 1].lowercased())
            {
                forms.append((parts.prefix(count).joined(separator: " "), ""))
            }
        }
        return forms
    }

    private func words(_ name: String, _ rest: String) -> some View {
        (Text(name).fontWeight(.semibold).foregroundStyle(Theme.Colors.ink)
            + Text(rest).foregroundStyle(Theme.Colors.inkSecondary))
            .font(.custom("Figtree", size: 17, relativeTo: .body).weight(.light))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }

    /// " is next, around 5:30 pm" to " is next"; " needs a little care" to " needs care".
    static func short(_ rest: String) -> String {
        if let comma = rest.firstIndex(of: ",") {
            return String(rest[..<comma])
        }
        return rest.replacingOccurrences(of: " a little", with: "")
    }

    private func swiped(_ event: RowSwipeEvent) {
        switch event {
        case let .pulled(value):
            handled = true
            pull = value
        case let .committed(side):
            cue.play(side == .leading ? .done : .selection)
            if side == .leading {
                done()
            } else {
                notNow()
            }
            withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) { pull = 0 }
        case .cancelled:
            withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) { pull = 0 }
        case .ended:
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                handled = false
            }
        case .armed, .disarmed:
            break
        }
    }
}
