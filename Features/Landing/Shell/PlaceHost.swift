import OSLog
import SwiftUI
import TesseraCore

/// One persistent place of the shell. It is created once and never torn down; it renders whatever content it is
/// handed with `.id(content.id)` and its own transition, so SwiftUI's insertion and removal drive the swap. Nil
/// content keeps the place, empty and touch-free.
struct PlaceHost: View {
    let place: Place
    let content: SlotContent?
    let style: PlaceStyle
    let size: CGSize
    let reduceMotion: Bool
    let navigator: ShellNavigator
    let act: (ShellIntent) -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let content {
                PlaceRenderer(place: place, content: content, style: style, size: size, reduceMotion: reduceMotion,
                              navigator: navigator, act: act)
                    .opacity(content.ghost ? PartGhost.opacity : 1)
                    .animation(reduceMotion ? nil : PartGhost.sets, value: content.ghost)
                    .id(content.id)
                    .transition(PlaceTransition.make(place, style, reduceMotion: reduceMotion))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

/// Draws one piece of content in its place, reusing the landing kit's views (sheet 283).
private struct PlaceRenderer: View {
    let place: Place
    let content: SlotContent
    let style: PlaceStyle
    let size: CGSize
    let reduceMotion: Bool
    let navigator: ShellNavigator
    let act: (ShellIntent) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.shellGlyphRoom) private var glyphRoom
    @Environment(\.roomLight) private var pageRoom
    @Environment(\.roomColorsWords) private var colorsWords
    @Environment(\.colorScheme) private var scheme

    private var light: AppID? {
        colorsWords ? pageRoom : nil
    }

    var body: some View {
        switch content.payload {
        case let .title(text, accent):
            SpokenRoomTitle(text: text, accent: accent)
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                .frame(width: size.width, height: size.height, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
        case let .navWord(word):
            Button { act(.back) } label: {
                Text(word)
                    .font(.custom("Figtree", size: 15, relativeTo: .callout).weight(.medium))
                    // It stands in the strongest part of a room's light, where the second ink is too faint.
                    .foregroundStyle(pageRoom == nil ? Theme.Colors.inkSecondary : Theme.Colors.ink)
                    .lineLimit(1)
                    .fixedSize()
                    // The word's right edge lines up with the page's 24 pt margin (x 378), never flush on the edge.
                    .frame(width: size.width - 16, height: size.height, alignment: .trailing)
                    .frame(width: size.width, height: size.height, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityLabel("Back to \(word)")
        case let .lines(lines):
            linesView(lines)
        case let .hint(hint):
            KeystoneCaption { spoken in
                HintLine(hint: hint, spoken: spoken) { captionView($0) }
            }
        case let .switcher(across, vertical):
            LandingSwitcher(across: across, vertical: vertical,
                            acrossIndex: navigator.binding(\.switcherIndex),
                            verticalIndex: navigator.binding(\.switcherVerticalIndex))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityIdentifier("shell.switcher")
        case let .wall(words, label):
            ShellKeystone(words: words, label: label, act: act)
        case let .scene(key, label):
            if place == .keystone {
                ShellSceneKeystone(key: key, label: label)
            } else {
                // Any other place drawn by the room itself (Bridge's board, one-thing box, apps dial, undo line).
                ShellScenePlace(key: key)
                    .frame(width: size.width, height: size.height, alignment: .topLeading)
            }
        case let .parts(tree):
            // A document room's parts. The Line sits in the Switcher's place but runs the whole 354 pt (the Needs
            // beside it is empty in a room built by talking).
            PartsView(tree: tree)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: tree.width ?? size.width, height: size.height,
                       alignment: .topLeading)
        case let .widget(items):
            LandingWidget(items: items, index: widgetIndex(of: items.count),
                          open: { act(.openItem($0.id)) }, strike: { act(.done($0.id)) }, glyph: { _ in Color.clear })
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                // A new set of items (the switcher turned) keeps the one he was on when it is still there, else starts
                // at the first.
                .onChange(of: items.map(\.id)) { old, new in
                    let index = navigator.state.widgetIndex
                    let shown = old.indices.contains(index) ? new.firstIndex(of: old[index]) : nil
                    navigator.state.widgetIndex = shown ?? 0
                }
        case let .glyph(item, color):
            LandingGlyph(item: item, color: half.map { Color(hex: $0.first) } ?? color,
                         formDelay: style.context == .merge ? 0.05 : 0.33, room: glyphRoom)
        case let .dial(doors):
            ShellDial(doors: doors, navigator: navigator, act: act)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        case let .summary(door):
            DoorSummary(door: door, ownMove: false)
                .padding(.top, 12)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        case let .doorTitle(name, line, color):
            doorTitle(name: name, line: line, color: color)
        case let .list(rows):
            ShellPage(rows: rows, settle: style.context != .state, reduceMotion: reduceMotion,
                      start: style.context == .route ? 0.2 : 0, act: act)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        case let .pageTitle(title):
            PageTitleView(title: title, size: size, navigator: navigator)
        case let .ranked(data):
            RankedPage(data: data, chosen: navigator.binding(\.openRow), settle: style.context != .state,
                       reduceMotion: reduceMotion, start: style.context == .route ? 0.2 : 0,
                       merging: style.context == .merge, open: { act(.openItem($0)) }, notNow: { act(.notNow($0)) })
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        case let .item(data):
            ItemPage(data: data, settle: style.context != .state, reduceMotion: reduceMotion,
                     start: style.context == .route ? 0.2 : 0, merging: style.context == .merge)
            {
                act(.openItem($0))
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        case let .action(steps, accent):
            // The action word is as big as the room's name, so it wears the room's other color.
            LandingActionWord(action: footAction(steps), accent: half.map { Color(hex: $0.second) } ?? accent,
                              arrival: ShellTiming.footArrival(style))
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .background {
                    // On Home the mosaic keeps clear of it ("Go on").
                    if navigator.route.room == BridgeRoomContent.room {
                        Color.clear.mosaicShield()
                    }
                }
        }
    }

    /// The room's light for the scheme on screen; nil on Home and wherever the look keeps its own colors.
    private var half: RoomLight.Half? {
        Theme.Colors.half(of: light, isDark: scheme == .dark)
    }

    /// The widget's place in its list, never past the end: a list can get shorter under it.
    private func widgetIndex(of count: Int) -> Binding<Int> {
        let stored = navigator.binding(\.widgetIndex)
        return Binding(get: { min(max(stored.wrappedValue, 0), max(count - 1, 0)) },
                       set: { stored.wrappedValue = $0 })
    }

    /// Needs: two 15/24 lines, the first 600 ink (hidden at accessibility sizes, as on the scaffold). The caption: one
    /// 15 pt ink 2 line on how to touch the keystone.
    @ViewBuilder
    private func linesView(_ lines: [String]) -> some View {
        if place == .needs {
            if !typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(lines.prefix(2).enumerated()), id: \.offset) { index, line in
                        let color = index == 0 ? Theme.Colors.ink : Theme.Colors.inkSecondary
                        let weight = index == 0 ? Font.Weight.semibold : .regular
                        let word = content.lead(at: index).map {
                            LeadWord(lead: $0, text: line, frame: .zero, weight: weight, color: color)
                        }
                        LeadLine(word: word, above: index == 0 ? 20 : 0, below: index == 0 ? 0 : 20) {
                            act(.openItem($0))
                        } label: {
                            FitLine(forms: FitLine.cuts(line), size: 15, color: color, weight: weight)
                                .frame(width: size.width, height: 24, alignment: .leading)
                        }
                    }
                }
                .padding(.top, 6)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
        } else if place == .caption {
            // The room's centerpiece may say its own line here while he touches it.
            KeystoneCaption { spoken in captionView(spoken ?? lines.first ?? "") }
        } else {
            lineView(lines.first ?? "")
        }
    }

    @ViewBuilder
    private func captionView(_ line: String) -> some View {
        if typeSize >= ShellLayout.captionWrapsFrom {
            // Large sizes: the line wraps to two; the slot reserves the second line (`ShellLayout.captionExtra`).
            Text(line)
                .font(.custom("Figtree", size: 15, relativeTo: .body))
                .foregroundStyle(Theme.Colors.inkSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
        } else {
            lineView(line)
        }
    }

    private func lineView(_ line: String) -> some View {
        FitLine(forms: FitLine.cuts(line), size: 15, color: Theme.Colors.inkSecondary)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .frame(width: size.width, height: size.height, alignment: .leading)
    }

    /// The Door title, made from the Switcher and Needs: the door's name in the switcher's own type (Figtree 300 38)
    /// with one 15 pt line under it.
    private func doorTitle(name: String, line: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            FitLine(forms: FitLine.cuts(name), size: 38, color: color, weight: .light)
                .frame(height: 46, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("shell.doorTitle")
            FitLine(forms: FitLine.cuts(line), size: 15, color: Theme.Colors.inkSecondary, weight: .medium)
                .frame(height: 24, alignment: .leading)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    private func footAction(_ steps: [ShellStep]) -> LandingFootAction {
        let first = steps.first ?? ShellStep(id: "", verb: "")
        let alternates = steps.dropFirst().map { step in
            LandingFootAction.Step(verb: step.verb, object: step.object, hold: step.hold) { act(.action(step.id)) }
        }
        return LandingFootAction(word: first.verb, object: first.object, hold: first.hold, hint: first.object,
                                 alternates: Array(alternates)) { act(.action(first.id)) }
    }
}

/// The room's name. While the room listens or speaks its letters are its voice (sheet 407), in the same place and at
/// the size the name is drawn at rest, which its place holds back at large text sizes.
private struct SpokenRoomTitle: View {
    let text: String
    let accent: Color

    @Environment(\.roomTalk) private var talk
    @State private var width: CGFloat?

    var body: some View {
        let speaking = talk.flatMap { $0.shows(in: text) ? $0 : nil }
        FitLine(forms: FitLine.cuts(text), size: 40, color: accent, weight: .bold)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .opacity(speaking == nil ? 1 : 0)
            // One word is there at a time: they never fade through each other.
            .animation(nil, value: speaking == nil)
            .accessibilityHidden(speaking != nil)
            .overlay(alignment: .leading) {
                if let speaking {
                    RoomVoice(word: text, phase: speaking.phase, talk: speaking, size: 40, color: accent, fits: width)
                        .fixedSize()
                        .transition(.identity)
                }
            }
    }
}

/// The keystone place holding the word wall. Under the simulator's `-shellProbe` it also shows a token made once per
/// view identity, so a UI test can tell the keystone was kept (same token) from recreated (a new one).
private struct ShellKeystone: View {
    let words: [WallWord]
    let label: String
    let act: (ShellIntent) -> Void

    @State private var token = String(UUID().uuidString.prefix(8))
    @Environment(\.leaningWall) private var leaning

    var body: some View {
        LandingKeystone(label: label) {
            if let leaning {
                LeaningWallKeystone(wall: leaning, words: words) { act(.openItem($0)) }
            } else {
                WordWallView(words: words) { act(.openItem($0)) }
            }
        }
        .overlay(alignment: .topLeading) {
            if ShellProbe.enabled {
                Text(token)
                    .font(.system(size: 1))
                    .opacity(0.02)
                    .frame(width: 2, height: 2)
                    .accessibilityIdentifier("shell.keystone.token")
                    .accessibilityLabel(token)
            }
        }
    }
}

/// The keystone place holding a room's own drawing: the room's host renders `key` through `shellScene`. The same
/// key on both sides keeps the view (and its state), as the word wall does. A probe token, as on `ShellKeystone`.
private struct ShellSceneKeystone: View {
    let key: String
    let label: String

    @Environment(\.shellScene) private var scene
    @State private var token = String(UUID().uuidString.prefix(8))

    var body: some View {
        LandingKeystone(label: label) {
            scene(key)
        }
        .recordsModeKeystoneFrame()
        .overlay(alignment: .topLeading) {
            if ShellProbe.enabled {
                Text(token)
                    .font(.system(size: 1))
                    .opacity(0.02)
                    .frame(width: 2, height: 2)
                    .accessibilityIdentifier("shell.keystone.token")
                    .accessibilityLabel(token)
            }
        }
    }
}

/// The dial place: the landing dial bound to the navigator's focus.
private struct ShellDial: View {
    let doors: [DialDoor]
    let navigator: ShellNavigator
    let act: (ShellIntent) -> Void

    var body: some View {
        DoorsDial(doors: doors, focus: navigator.binding(\.dialFocus), open: { act(.openDoor($0.id)) }, style: .landing)
            .frame(width: 160)
    }
}

/// The Page, made from the Widget, Glyph, Dial and Door summary: a door's own list, newest first. Rows settle in
/// from the top down (30 ms apart); a private row never shows its note's words.
private struct ShellPage: View {
    let rows: [ShellRow]
    let settle: Bool
    let reduceMotion: Bool
    let start: Double
    let act: (ShellIntent) -> Void

    @State private var settled = false
    /// The rows are taller than the viewport. Only then does a row cross an edge; a page that fits shows every row
    /// whole (a row near the foot of a short page is never left half faded).
    @State private var scrolls = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    ShellPageRow(row: row, act: act) { rowView(row) }
                        .offset(y: settled || !settle ? 0 : -10)
                        .opacity(settled || !settle ? 1 : 0)
                        .animation(rowAnimation(index), value: settled)
                        .accessibilityLabel(row.detail.isEmpty ? row.title : "\(row.title), \(row.detail)")
                        // Sheets 294, 295: a row crossing the top or bottom edge rolls over it.
                        .modifier(PageRowRoll(active: scrolls))
                        .endsAboveTess()
                }
            }
        }
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: Bool.self) { $0.contentSize.height > $0.containerSize.height + 0.5 } action: {
            scrolls = $1
        }
        .onAppear { settled = true }
    }

    private func rowAnimation(_ index: Int) -> Animation? {
        guard settle else { return nil }
        let delay = start + Double(min(index, ShellTiming.rowsShown)) * ShellTiming.rowStagger
        return MotionPolicy.resolve(.timingCurve(0.2, 0.8, 0.2, 1, duration: ShellTiming.rowSeconds).delay(delay),
                                    reduceMotion: reduceMotion)
    }

    private func rowView(_ row: ShellRow) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            FitLine(forms: FitLine.cuts(row.title), size: 20,
                    color: row.isPrivate ? Theme.Colors.inkSecondary : Theme.Colors.ink, weight: .medium)
            if !row.detail.isEmpty {
                FitLine(forms: FitLine.cuts(row.detail), size: 13, color: Theme.Colors.inkSecondary)
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// A page row's roll over the viewport's edge, only on a page that scrolls.
private struct PageRowRoll: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.edgeRoll(axis: .vertical, preset: .row)
        } else {
            content
        }
    }
}

/// The simulator's test probes (`-shellProbe`): never on the phone (LaunchFlags is simulator-only).
enum ShellProbe {
    static let enabled = LaunchFlags.has("-shellProbe")
    private static let log = Logger(subsystem: "com.kaushikaranagu.tessera", category: "shell")

    /// One line for the console, with no words of his in it.
    static func say(_ line: @autoclosure () -> String) {
        guard enabled else { return }
        let line = line()
        log.notice("\(line, privacy: .public)")
    }

    /// `-shellReduceMotion` plays the shell's Reduce Motion path without changing the simulator's settings.
    static let reduceMotion = LaunchFlags.has("-shellReduceMotion")
}

/// A place drawn by its room through `shellScene`, at the place's origin (not clipped: Bridge's board rides above its
/// place, as on the page).
private struct ShellScenePlace: View {
    let key: String

    @Environment(\.shellScene) private var scene

    var body: some View {
        scene(key)
    }
}

/// One row of a door page. A tap opens it; a row that can be swiped follows the finger and, through GestureKit's one
/// policy, a swipe right is Done (or starts it) and a swipe left is Not now.
private struct ShellPageRow<Label: View>: View {
    let row: ShellRow
    let act: (ShellIntent) -> Void
    @ViewBuilder let label: () -> Label

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pull: CGFloat = 0
    @State private var swiped = false
    @State private var cue = HapticCue()

    var body: some View {
        let button = Button {
            guard !swiped else { return }
            act(.openItem(row.id))
        } label: { label() }
            .buttonStyle(.plain)
        if row.swipe {
            button
                .offset(x: pull)
                .rowSwipe(.both, limit: 150) { event in swipe(event) }
                .tesseraFeedback(cue)
                .accessibilityAction(named: "Done") { act(.done(row.id)) }
                .accessibilityAction(named: "Not now") { act(.notNow(row.id)) }
                .accessibilityIdentifier("shell.row.\(row.id)")
        } else {
            button
        }
    }

    private func swipe(_ event: RowSwipeEvent) {
        switch event {
        case let .pulled(value):
            swiped = true
            pull = value
        case let .committed(side):
            cue.play(side == .leading ? .done : .selection)
            act(side == .leading ? .done(row.id) : .notNow(row.id))
            withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) { pull = 0 }
        case .cancelled:
            withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) { pull = 0 }
        case .ended:
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                swiped = false
            }
        case .armed, .disarmed:
            break
        }
    }
}

/// The Door title (level 1) and Item title (level 2) of sheet 284: the name in 34 pt bold ink over one 15 pt line.
/// Across (a horizontal swipe, or the adjustable action for VoiceOver) goes to the next door or item: only the words
/// change, so the route is replaced and the stack does not grow.
struct PageTitleView: View {
    let title: PageTitle
    let size: CGSize
    let navigator: ShellNavigator

    @Environment(\.wordFlight) private var flight

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FitLine(forms: FitLine.cuts(title.name), size: PageTitleView.nameSize, color: Theme.Colors.ink,
                    weight: .bold)
                // The line he tapped is on its way here to become this name (sheet 427).
                .opacity(flight?.isFlying == true ? 0 : 1)
                .frame(height: 46, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            FitLine(forms: FitLine.cuts(title.line), size: 15, color: Theme.Colors.inkSecondary, weight: .regular)
                .frame(height: 22, alignment: .leading)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            let across = value.translation.width
            guard abs(across) > 40, abs(across) > 2 * abs(value.translation.height) else { return }
            go(across < 0 ? title.next : title.previous, focus: across < 0 ? title.nextFocus : title.previousFocus)
        })
        .accessibilityElement(children: .combine)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: go(title.next, focus: title.nextFocus)
            case .decrement: go(title.previous, focus: title.previousFocus)
            @unknown default: break
            }
        }
        .accessibilityIdentifier(title.isItem ? "shell.itemTitle" : "shell.doorTitle")
    }

    static let nameSize: CGFloat = 34

    private func go(_ route: ShellRoute?, focus: Int?) {
        guard let route else { return }
        if let focus {
            let landing = ShellRoute.landing(route.room)
            var state = navigator.state(for: landing)
            state.dialFocus = focus
            navigator.setState(state, for: landing)
        }
        navigator.replace(route)
    }
}
