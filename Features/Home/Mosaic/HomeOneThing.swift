import SwiftUI
import TesseraCore

/// One thing on Home (sheet 213): a name or number in three tiers, no card and no frame. Core ranks them
/// (`OneThings.ranked`, on the phone, at most seven); this is the host's copy of one, with its accent as a colour.
struct HomeThing: Identifiable, Equatable {
    enum Accent: Equatable {
        /// Ink: a task.
        case ink
        case app(HomeApp)
        /// The rose family, never cobalt.
        case birthday
        /// The sky: the weather.
        case sky
        /// The color of the room of a kind he made.
        case made(String)

        init(_ accent: OneThing.Accent) {
            self = switch accent {
            case .ink: .ink
            case let .app(app): HomeApp(appID: app).map(Accent.app) ?? .ink
            case .birthday: .birthday
            case .sky: .sky
            case let .made(role): .made(role)
            }
        }

        var color: Color {
            switch self {
            case .ink: Theme.Colors.ink
            case let .app(app): app.accent
            case .birthday: Color(light: 0xB0466A, dark: 0xE07A9A)
            case .sky: Theme.Colors.Accent.skyTo
            case let .made(role): ChartRoomSummary.color(role)
            }
        }
    }

    let id: String
    /// What kind of thing this is: the sign the mosaic builds for it (sheet 213).
    var kind: OneThing.Kind
    var big: String
    /// Outfit 200 at 60 pt for a short value (a time, a count, degrees), at 44 pt for words.
    var bigIsNumber: Bool
    var accent: Accent
    var mid: String
    /// The thing's own word in the mid line, highlighted; nil for a plain or private one.
    var keyword: String?
    var small: String
    /// The task a hold on the big line finishes (only a task can be struck through).
    var taskID: UUID?
    var target: OneThing.Target
    /// "Pack the charger, done." or "Private, done.": the one Undo line.
    var undoLine: String?
    /// When it starts, for a thing with a time.
    var startsAt: Date?
    /// Kept from last time while the fresh pick is read: shown, never tapped or struck.
    var stale = false
    /// The line above the big one, when it isn't the thing's room ("In 30 min").
    var header: String?
    /// The big number's own unit ("min"), about half its size.
    var unit: String?
    /// The time he is choosing with his finger down (sheet 429): it changes in small quick steps, not in a roll.
    var slide: Slide?

    enum Slide: Equatable {
        case more, less
    }

    /// What he reads. The copy kept from last time and the fresh pick of the same words are one card: no roll.
    var look: String {
        "\(kind.rawValue)|\(header ?? "")|\(big)|\(mid)"
    }

    var accentColor: Color {
        accent.color
    }

    init(last: HomeLastThing, kind: OneThing.Kind, accent: Accent) {
        id = last.id
        self.kind = kind
        big = last.big
        bigIsNumber = last.bigIsNumber
        self.accent = accent
        mid = last.mid
        keyword = last.keyword
        small = last.small
        taskID = nil
        target = .today
        undoLine = nil
        stale = true
    }

    var spoken: String {
        [header, [big, unit].compactMap(\.self).joined(separator: " "), mid, small].compactMap(\.self)
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// An hour with nothing after it. The last thing is said by its time alone, so a private one gives nothing away.
    init(_ free: EveningFacts.Free) {
        id = "free-hour"
        kind = .tomorrow
        accent = .ink
        target = .today
        big = "Free"
        bigIsNumber = false
        mid = "Last thing is \(free.day) at \(HouseTime.clock(free.last))"
        small = ""
        header = free.part
    }

    /// What fits the time he has (sheet 429). With his finger down the time is the big word; once it has lifted, the
    /// thing is.
    init(_ free: FreeTime, sliding: Slide?) {
        let first = free.first.map(HomeThing.init)
        id = first?.id ?? "rest"
        kind = first?.kind ?? .tomorrow
        accent = first?.accent ?? .ink
        target = first?.target ?? .today
        big = sliding == nil ? free.big : "\(free.minutes)"
        bigIsNumber = sliding != nil
        mid = sliding == nil ? free.mid : free.names
        small = free.small
        header = sliding == nil ? free.header : "If you have"
        unit = sliding == nil ? nil : "min"
        slide = sliding
        taskID = sliding == nil ? first?.taskID : nil
        undoLine = first?.undoLine
    }

    init(_ thing: OneThing) {
        id = thing.id
        kind = thing.kind
        big = thing.big
        bigIsNumber = thing.big.count <= 8 && thing.big.contains(where: \.isNumber)
        accent = Accent(thing.accent)
        mid = thing.mid
        keyword = thing.midKeyword
        small = thing.small
        taskID = if case let .task(id)? = thing.done {
            id
        } else {
            nil
        }
        target = thing.target
        undoLine = thing.undoLine
        startsAt = thing.startsAt
    }
}

@MainActor
enum HomeThings {
    /// Core's ranked things for the space. The weather stays out until it is real (Apple weather is not entitled yet,
    /// and
    /// a sample would read as a fact); birthdays have no source on the phone yet.
    /// `ahead` is every thing with a time from now to the next morning (sheet 407); `lead` is the first as Core made
    /// it,
    /// so the board above doesn't say it again.
    static func make(model: AppModel, facts: MosaicFacts, routines: HomeSentence.RoutinesPart, daysAway: Int = 0)
        -> (ranked: [HomeThing], ahead: [HomeThing], lead: OneThing?)
    {
        let unit = MassUnit(rawValue: model.displayUnits.unit(for: .weight) ?? "") ?? .kilograms
        let ranked = OneThings.ranked(engine: model.engine, facts: facts, plan: model.plan, routines: routines,
                                      unit: unit, daysAway: daysAway)
        let ahead = OneThings.ahead(engine: model.engine, ranked: ranked, now: facts.now,
                                    until: LookoutNight.end(after: facts.now))
        return (ranked.map(HomeThing.init), ahead.map(HomeThing.init), ranked.first)
    }
}

/// The one-thing swipe as a pure step: which card leaves and which comes in. Sheet 294 section 4: the widget must
/// never be left empty, so the card that leaves is read BEFORE the index changes.
enum OneThingSwipe {
    /// A swipe by `dx` (negative is next; the travel must pass 50 pt): the index of the card that leaves and the one
    /// that comes in, wrapping; nil when nothing turns.
    static func step(index: Int, count: Int, dx: CGFloat) -> (leaving: Int, entering: Int)? {
        guard count > 1, abs(dx) > 50 else { return nil }
        return (index, ((index + (dx < 0 ? 1 : -1)) % count + count) % count)
    }
}

/// The time slide as a pure step: up is more time, 26 pt for each of `FreeTime.steps` (sheet 429).
enum TimeSlide {
    static let points: CGFloat = 26
    /// Where the first slide starts from: ten minutes.
    static let start = 1

    static func index(from start: Int, travel: CGFloat) -> Int {
        min(max(start + Int((-travel / points).rounded()), 0), FreeTime.steps.count - 1)
    }
}

/// The 196 pt space under the mosaic. A sideways swipe past 50 pt (here or on the mosaic) only triggers the change:
/// nothing
/// follows the finger. The old tiers fold away in place with a top-down clip over 0.26 s and the new ones reveal in the
/// same spot, clipped in and staggered 200, 280 and 360 ms (Kaushik, Oct 23, 12:14 PM); one light haptic. Press and
/// hold
/// the big line of a task 180 ms and an ink strike draws through over 0.6 s; letting go once it is full finishes the
/// task (one rigid haptic and the one Undo line), letting go early retracts it. Reduce Motion: a plain swap, and the
/// strike shows once the hold completes.
struct HomeOneThing: View {
    let things: [HomeThing]
    @Binding var index: Int
    /// A page swipe of this much sideways travel (left is next): whether the page turned.
    let turn: (CGFloat) -> Bool
    /// The hold finished this task: whether it was marked done.
    let done: (HomeThing) -> Bool
    let open: (HomeThing) -> Void
    /// Up and down says how long he has (sheet 429): the travel so far, and that the finger lifted. Nil turns the
    /// things, as sideways does.
    var slide: ((CGFloat) -> Void)?
    var slideEnded: () -> Void = {}
    /// One step more (1) or less (-1) without a finger, for VoiceOver.
    var slideStep: (Int) -> Void = { _ in }
    /// The sign slot's global frame, for the mosaic to build the sign in (sheet 213).
    var onSlot: (CGRect) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var strike: Double = 0
    /// Sheet 290: the pen lifts at the end of the strike (a 4 pt flick, there and gone).
    @State private var lift: Double = 0
    /// Sheet 294: how far into the roll his finger has taken the card (0 at rest).
    @State private var follow: CGFloat = 0
    @State private var holdTask: Task<Void, Never>?
    @State private var full = false
    /// The finger moved too far during this hold: it can no longer finish anything.
    @State private var moved = false
    @State private var turns = 0
    @State private var finishes = 0
    /// The way this drag went, decided once and kept until the finger lifts.
    @State private var axis: GestureTuning.Axis?
    /// Falls back by itself when the system takes the touch away, which `onEnded` never hears.
    @GestureState private var isDragging = false

    /// Sheet 283 v4: the widget place is 200 tall (412 to 612).
    static let height: CGFloat = 200
    static let swipeDistance: CGFloat = 50
    /// Home 236: the 80 pt sign is centred on the big and mid tiers (4 to 150 pt), so its top sits at 37.
    static let signTop: CGFloat = 32
    /// The sign's width plus the 12 pt that every tier's text stops short of it.
    static let signRoom: CGFloat = 80 + 12

    var body: some View {
        ZStack(alignment: .topLeading) {
            if things.indices.contains(index) {
                let thing = things[index]
                // The widget is the clipped place: the tiers roll over its top and bottom edges (sheets 294, 295).
                page(thing)
                    // Sheet 294: the card leans over the top edge as the finger drags it (no travel: the tiers carry
                    // that on commit); nothing at rest.
                    .modifier(EdgeRollPass(overflow: follow, axis: .vertical, side: .leading, preset: .card,
                                           reduceMotion: reduceMotion))
                // A's 80 pt pixel sign sits at the top right; its slot is left clear here.
                Color.clear.frame(width: 80, height: 80)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { onSlot($0) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    // Home 236: the sign is centred on the big and mid tiers and never moves with the pages.
                    .padding(.top, Self.signTop)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .topLeading)
        .contentShape(Rectangle())
        .allowsHitTesting(!(things.indices.contains(index) && things[index].stale))
        // High priority: a swipe that starts on the space turns the page, and the page scrolls from anywhere else.
        .highPriorityGesture(swipe)
        .onChange(of: isDragging) { _, dragging in
            guard !dragging else { return }
            (axis, moved) = (nil, false)
            slideEnded()
        }
        .tesseraFeedback(.pageTurn, trigger: turns)
        .tesseraFeedback(.setLogged, trigger: finishes)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("One thing at a time")
        .accessibilityAdjustableAction { direction in
            if turn(direction == .increment ? -(Self.swipeDistance + 1) : Self.swipeDistance + 1) {
                turns += 1
            }
        }
    }

    // MARK: Page

    private func page(_ thing: HomeThing) -> some View {
        // Sheet 283 section 5, Bridge's one-thing box: header (13 pt 600 caps, tracked .12 em) at 429, the Big line in
        // a
        // 64 pt slot at 444, the Middle line (20 pt) at 522, the Small line (15 pt 500 ink 2) at 554. Fixed slots: text
        // cuts on whole words and never wraps; the type stops growing at AX1 so nothing overlaps.
        ZStack(alignment: .topLeading) {
            tier(thing, delay: 0.12, height: 20, inset: 17, isHeader: true) {
                Text((thing.header ?? Self.header(thing.kind)).uppercased())
                    .font(.custom("Figtree", size: 13, relativeTo: .caption).weight(.semibold))
                    .tracking(13 * 0.12)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .lineLimit(1)
                    // The header ends where the Big line starts (429 + 15 = 444): fixed size, never over it.
                    .dynamicTypeSize(...DynamicTypeSize.large)
                    .frame(height: 15, alignment: .top)
            }
            // 428: its 15.7 pt line ends before the Big line at 444 (no overlap, bounds check).
            .offset(y: 16)
            tier(thing, delay: 0.2, height: Self.bigSlot, inset: 32) { big(thing) }
                .frame(height: Self.bigSlot, alignment: .leading)
                .offset(y: 32)
            tier(thing, delay: 0.28, height: 28, inset: 110) { mid(thing) }
                .offset(y: 110)
            tier(thing, delay: 0.36, height: 22, inset: 142) {
                FitLine(forms: FitLine.cuts(thing.small), size: 15, color: Theme.Colors.inkSecondary, weight: .medium)
            }
            .offset(y: 142)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .frame(height: Self.height, alignment: .topLeading)
        .padding(.trailing, Self.signRoom)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(thing.spoken)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Open") {
            if !thing.stale {
                open(thing)
            }
        }
        .accessibilityActions {
            if thing.taskID != nil {
                Button("Mark done") { _ = done(thing) }
            }
            // On the words themselves: the box around them is never what VoiceOver stands on.
            if slide != nil {
                Button("I have more time") { slideStep(1) }
                Button("I have less time") { slideStep(-1) }
            }
        }
    }

    /// One tier in its own fixed cell, so the old and the new overlap without moving anything. Sheet 294: the old tier
    /// rolls out over the top edge and the new one comes in over the bottom edge, the same roll in reverse, each after
    /// its stagger. Under Reduce Motion the roll is off and each is the short crossfade.
    private func tier(_ thing: HomeThing, delay: Double, height: CGFloat, inset: CGFloat, isHeader: Bool = false,
                      @ViewBuilder content: () -> some View) -> some View
    {
        ZStack(alignment: .topLeading) {
            content()
                // The header stays put while the time under it changes.
                .id(isHeader && thing.slide != nil ? "slide" : thing.look)
                // Through the motion policy: under Reduce Motion each becomes the short crossfade.
                .transition(thing.slide.map { step($0, delay: delay) } ?? .asymmetric(
                    insertion: AnyTransition.modifier(
                        active: roll(1, side: .trailing, inset: inset, arriving: true),
                        identity: roll(0, side: .trailing, inset: inset, arriving: true)
                    )
                    .animation(MotionPolicy.resolve(.easeOut(duration: 0.3).delay(delay),
                                                    reduceMotion: reduceMotion)),
                    removal: AnyTransition.modifier(
                        active: roll(1, side: .leading, inset: inset),
                        identity: roll(0, side: .leading, inset: inset)
                    )
                    .animation(MotionPolicy.resolve(.easeIn(duration: 0.26), reduceMotion: reduceMotion))
                ))
        }
        // The tier sizes to its content (a two-line big line, large Dynamic Type); `height` is only its least.
        .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
    }

    /// One step of the time under his finger: the new words come 18 pt from where he is pushing, in 0.22 s, and the old
    /// are gone at once, so fast steps never pile up.
    private func step(_ slide: HomeThing.Slide, delay: Double) -> AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(y: slide == .more ? 18 : -18))
                .animation(MotionPolicy.resolve(.easeOut(duration: 0.22).delay((delay - 0.12) * 0.2),
                                                reduceMotion: reduceMotion)),
            removal: .opacity.animation(MotionPolicy.resolve(.linear(duration: 0.06), reduceMotion: reduceMotion))
        )
    }

    private func roll(_ overflow: CGFloat, side: EdgeRoll.Side, inset: CGFloat,
                      arriving: Bool = false) -> EdgeRollPass
    {
        EdgeRollPass(overflow: overflow, axis: .vertical, side: side, travel: Self.height, inset: inset,
                     placeLength: Self.height, preset: .card, reduceMotion: reduceMotion, arriving: arriving)
    }

    @ViewBuilder
    private func big(_ thing: HomeThing) -> some View {
        let colour = thing.accentColor
        // Sheet 283: a word at Figtree 38 700 on one line (cut on whole words), or an Outfit 56 number.
        let text = Text(thing.bigIsNumber ? thing.big : Self.cut(thing.big, width: 262, typeSize: typeSize))
            .font(thing.bigIsNumber ? .custom("Outfit", fixedSize: 56).weight(.light)
                : .custom("Figtree", fixedSize: Self.bigSize(typeSize)).weight(.bold))
            .foregroundStyle(colour)
            .lineLimit(1)
            .textRenderer(StrikeRenderer(progress: strike, color: Theme.Colors.ink, lift: lift))
        let unit = thing.unit.map {
            Text($0).font(.custom("Outfit", fixedSize: 26).weight(.light)).foregroundStyle(colour)
        }
        // One view for both kinds: a branch here replaced the title when last time's copy (no task id) became the
        // fresh pick, so it blinked out and back after launch.
        Button {
            if thing.taskID == nil {
                open(thing)
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                text
                unit
            }
        }
        .buttonStyle(.plain)
        .simultaneousGesture(hold(thing), isEnabled: thing.taskID != nil)
    }

    private func mid(_ thing: HomeThing) -> some View {
        Button { open(thing) } label: {
            Text(Self.midText(Self.midLine(thing.mid, width: 262, typeSize: typeSize), keyword: thing.keyword,
                              accent: thing.accentColor, size: Self.midSize(typeSize)))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
    }

    /// Figtree 20 in ink with exactly one keyword, the thing's own word: 600 at 1.1x in its accent, no underline
    /// (Kaushik, Oct 23)
    /// (ink
    /// for tasks).
    static func midText(_ mid: String, keyword: String?, accent: Color, size: CGFloat = 20) -> AttributedString {
        let font = Font.custom("Figtree", fixedSize: size)
        var text = AttributedString(mid)
        text.font = font
        text.foregroundColor = Theme.Colors.ink
        if let keyword, let range = text.range(of: keyword, options: .caseInsensitive) {
            // Sheet 283: no decorative underline; the key word is 600 in its accent at the line's own size.
            text[range].font = font.weight(.semibold)
            text[range].foregroundColor = accent
        }
        return text
    }

    /// The widget header (283): the room the thing belongs to, by its ship name.
    static func header(_ kind: OneThing.Kind) -> String {
        switch kind {
        case .training: "Deck"
        case .groceries: "Galley"
        case .birthday: "Birthday"
        case .task: "To do"
        case .list: "Log"
        case .weather: "Lookout"
        case .routine: "Watch"
        case .made: "Yours"
        case .meal: "Galley"
        case .tomorrow: "Tonight"
        }
    }

    /// The Big word's size: Figtree 38 scaled with the reader's text size, clamped to AX1 like the page, and stepped
    /// down so its line fits the 64 pt slot (sheet 288: size first), so it never reaches the line below.
    static let bigSlot: CGFloat = 64

    static func bigSize(_ typeSize: DynamicTypeSize) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: category(min(typeSize, .accessibility1)))
        let scaled = UIFontMetrics(forTextStyle: .largeTitle).scaledValue(for: 38, compatibleWith: traits)
        // Never under the sheet's 38 pt, at the small text sizes too.
        var size = max(scaled, 38)
        while size > 38, bigFont(size).lineHeight > bigSlot {
            size -= 1
        }
        return size
    }

    /// The Middle line runs from its own top to the Small line's.
    static let midSlot: CGFloat = 32

    /// The Middle line's size: Figtree 20 scaled the same way, and stepped down so it ends before the Small line.
    static func midSize(_ typeSize: DynamicTypeSize) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: category(min(typeSize, .accessibility1)))
        var size = UIFontMetrics(forTextStyle: .body).scaledValue(for: 20, compatibleWith: traits)
        while size > 20, midFont(size).lineHeight > midSlot {
            size -= 1
        }
        return size
    }

    static func midFont(_ size: CGFloat) -> UIFont {
        let descriptor = UIFontDescriptor(fontAttributes: [
            .family: "Figtree", .traits: [UIFontDescriptor.TraitKey.weight: UIFont.Weight.semibold],
        ])
        return UIFont(descriptor: descriptor, size: size)
    }

    /// The longest form of the Middle line that fits, never cut inside a word. VoiceOver says the whole line.
    static func midLine(_ mid: String, width: CGFloat, typeSize: DynamicTypeSize = .large) -> String {
        let font = midFont(midSize(typeSize)), forms = midForms(mid)
        return forms.first { ($0 as NSString).size(withAttributes: [.font: font]).width <= width } ?? forms.last ?? mid
    }

    /// A list of things keeps what it is a list of and how many it leaves out ("To get: banana, lime and 2 more", or
    /// at the shortest "To get: 4 things"); any other line is cut on whole words.
    static func midForms(_ mid: String) -> [String] {
        // What fits his time (sheet 429): "Push A, then Stretch" is "Push A and one more", never "Push A, then".
        let turns = mid.components(separatedBy: ", then ")
        if turns.count > 1 {
            let more = turns.count == 2 ? "one more" : "two more"
            return [mid, turns[0].hasPrefix("Then ") ? "Then two more" : "\(turns[0]) and \(more)"]
        }
        let parts = mid.components(separatedBy: ": ")
        guard parts.count == 2 else { return FitLine.cuts(mid) }
        let names = parts[1].components(separatedBy: ", ")
        guard names.count > 1 else { return FitLine.cuts(mid) }
        func opened(_ text: String) -> String {
            text.prefix(1).uppercased() + text.dropFirst()
        }
        let shorter = (1 ..< names.count).reversed().map { count in
            "\(names.prefix(count).joined(separator: ", ")) and \(names.count - count) more"
        }
        return [opened(mid)] + (shorter + ["\(names.count) things"]).map { "\(opened(parts[0])): \($0)" }
    }

    /// The height of the Big line at `size`, for the no-overlap check.
    static func bigLineHeight(_ size: CGFloat) -> CGFloat {
        bigFont(size).lineHeight
    }

    private static func bigFont(_ size: CGFloat) -> UIFont {
        let descriptor = UIFontDescriptor(fontAttributes: [
            .family: "Figtree", .traits: [UIFontDescriptor.TraitKey.weight: UIFont.Weight.bold],
        ])
        return UIFont(descriptor: descriptor, size: size)
    }

    /// The longest whole-word cut of `text` that fits `width` at the Big size; never an ellipsis.
    static func cut(_ text: String, width: CGFloat, typeSize: DynamicTypeSize = .large) -> String {
        let font = bigFont(bigSize(typeSize))
        for form in FitLine.cuts(text) where (form as NSString).size(withAttributes: [.font: font]).width <= width {
            return form
        }
        return FitLine.cuts(text).last ?? text
    }

    private static func category(_ size: DynamicTypeSize) -> UIContentSizeCategory {
        switch size {
        case .xSmall: .extraSmall
        case .small: .small
        case .medium: .medium
        case .large: .large
        case .xLarge: .extraLarge
        case .xxLarge: .extraExtraLarge
        case .xxxLarge: .extraExtraExtraLarge
        case .accessibility1: .accessibilityMedium
        case .accessibility2: .accessibilityLarge
        case .accessibility3: .accessibilityExtraLarge
        case .accessibility4: .accessibilityExtraExtraLarge
        case .accessibility5: .accessibilityExtraExtraExtraLarge
        @unknown default: .large
        }
    }

    // MARK: Gestures

    /// Left goes to the next thing and right to the previous, past 50 pt or on a flick. Up and down says how long he
    /// has (sheet 429); where there is no time to say, they turn the things too (sheet 220).
    private var swipe: some Gesture {
        DragGesture(minimumDistance: CGFloat(GestureTuning.dragStart))
            .updating($isDragging) { _, dragging, _ in dragging = true }
            .onChanged { value in
                // A drag in any direction is a swipe, not a hold: the strike retracts.
                cancelHold()
                if axis == nil {
                    axis = Self.axis(of: value.translation)
                }
                if let slide {
                    if axis == .vertical {
                        slide(value.translation.height)
                    }
                    guard axis == .horizontal else { return }
                }
                // Sheet 294: the roll follows the finger, from the first point of travel, up to a third of the roll
                // before it commits (the commit's own roll then carries it the rest of the way).
                let travel = max(abs(value.translation.width), abs(value.translation.height))
                follow = reduceMotion ? 0 : min(travel / (Self.swipeDistance * 3), 0.3)
            }
            .onEnded { value in
                withTesseraAnimation(.easeOut(duration: 0.28), reduceMotion: reduceMotion) { follow = 0 }
                let way = axis ?? Self.axis(of: value.translation)
                axis = nil
                if slide != nil, way != .horizontal {
                    if way == .vertical {
                        slideEnded()
                    }
                    return
                }
                let sideways = abs(value.translation.width) >= abs(value.translation.height)
                // A diagonal has no clear direction: the dominant axis must lead by 1.3x or the swipe is ignored.
                let lead = sideways
                    ? abs(value.translation.width) / max(abs(value.translation.height), 1)
                    : abs(value.translation.height) / max(abs(value.translation.width), 1)
                guard lead >= 1.3 else { return }
                // `turn` reads a negative value as next: left (negative) and up (negative) are both next.
                let across = sideways ? value.translation.width : value.translation.height
                let speed = (sideways ? value.velocity.width : value.velocity.height) * (across < 0 ? -1 : 1)
                // Past the distance, or a real flick (fast and past the flick travel); a twitch or a swipe taken back
                // at lift turns nothing.
                guard GestureTuning.commits(distance: Double(abs(across)), velocity: Double(speed),
                                            arm: Double(Self.swipeDistance)) else { return }
                // The tiers' own transitions carry the animation; this only lets them run.
                withTesseraAnimation(.linear(duration: 0.01), reduceMotion: reduceMotion) {
                    if turn(across < 0 ? -(Self.swipeDistance + 1) : Self.swipeDistance + 1) {
                        turns += 1
                    }
                }
            }
    }

    private static func axis(of travel: CGSize) -> GestureTuning.Axis? {
        GestureTuning.axis(dx: Double(travel.width), dy: Double(travel.height), bias: 1)
    }

    /// 180 ms of holding, then the strike draws in 0.6 s; letting go once it is full finishes the task. Any movement
    /// past about 10 pt cancels it, so a scroll or a swipe never finishes anything.
    private func hold(_ thing: HomeThing) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if hypot(value.translation.width, value.translation.height) > 10 {
                    cancelHold()
                    return
                }
                guard holdTask == nil, !full, !moved else { return }
                holdTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(180))
                    guard !Task.isCancelled else { return }
                    if reduceMotion {
                        // Reduce Motion: the strike shows once, when the hold completes.
                        try? await Task.sleep(for: .milliseconds(600))
                        guard !Task.isCancelled else { return }
                        strike = 1
                    } else {
                        withTesseraAnimation(.linear(duration: 0.6), reduceMotion: false) { strike = 1 }
                        try? await Task.sleep(for: .milliseconds(600))
                        guard !Task.isCancelled else { return }
                        penLift()
                    }
                    full = true
                }
            }
            .onEnded { _ in
                let wasFull = full && !moved
                moved = false
                if wasFull {
                    if done(thing) {
                        finishes += 1
                    }
                    reset()
                } else {
                    cancelHold()
                }
            }
    }

    /// The pen leaves the paper: the flick runs out and back inside 240 ms; it has no haptic of its own (the Done
    /// pattern is this move's one). Reduce Motion drops it.
    private func penLift() {
        withTesseraAnimation(.easeOut(duration: 0.08), reduceMotion: false) { lift = 1 }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            withTesseraAnimation(.easeIn(duration: 0.16), reduceMotion: false) { lift = 0 }
        }
    }

    private func cancelHold() {
        moved = true
        holdTask?.cancel()
        reset(retract: true)
    }

    private func reset(retract: Bool = false) {
        holdTask = nil
        full = false
        withTesseraAnimation(.easeOut(duration: 0.22), reduceMotion: reduceMotion || !retract) { strike = 0 }
    }
}
