import SwiftUI

/// Where Tess's words stand at the foot (Design, Dec 29, in place of sheet 382's rule). The room's action word stays
/// and works through a one-line Undo; only a longer answer moves it aside.
enum FootWordsSpot: Equatable {
    /// One line at her left, level with the action word, Undo under it. `form` is the cut that fits.
    case beside(form: Int)
    /// One line with its Undo above the action word, where it can't fit beside it (the largest text sizes).
    case above(form: Int)
    /// More than one line: the action word steps aside until the words go or he touches them.
    case long

    /// The words' right edge from the screen's right edge, and the least room between them and the foot's own.
    static let edge: CGFloat = 96
    static let clear: CGFloat = 12
    /// Nothing beside her rises above this far over the foot of her touch box (y 780 of 874).
    static let ceiling: CGFloat = 58
    /// How far the Undo's touch area may run under that foot, clear of the home indicator.
    static let floor: CGFloat = 26
    /// Undo's touch area, and how much of it tucks under the line above it.
    static let undoHeight: CGFloat = 44
    static let tuck: CGFloat = 6
    /// The room Undo needs when it stands alone, and the most its empty line above may take.
    static let undoWidth: CGFloat = 60
    static let foldedHeight: CGFloat = 40

    /// From her foot up to the picture's caption, which stays in sight with the picture: a long answer's room.
    static let room: CGFloat = 418

    /// The most a long answer takes, in whole lines, so the last one on show is never cut. `line` is one line's height
    /// and `step` what each line after it adds. At the largest text sizes (`above`) it ends over her touch box and Undo
    /// stands on her line; at the others Undo is under it.
    static func tallest(line: CGFloat, step: CGFloat, undo: Bool, above: Bool) -> CGFloat {
        let free = room - (above ? BottomChrome.soulHeight : undo ? undoHeight - tuck : 0)
        return line + max(0, ((free - line) / max(step, 1)).rounded(.down)) * step
    }

    /// A line that says what was done or taken back is a receipt: quiet, in the app's own type. Anything else at the
    /// foot is Tess talking, in her typeface and in ink, so he can tell her from a room.
    static func isReceipt(_ text: String, undo: Bool) -> Bool {
        undo || text.lowercased().hasSuffix("taken back") || text.lowercased().hasSuffix("not done")
    }

    /// The same over more than one line. A room that changed several things still leaves a receipt; what Tess answers
    /// him at length (`isHers`) is her talking, even when it can be taken back.
    static func isLongReceipt(_ text: String, undo: Bool, isHers: Bool) -> Bool {
        isReceipt(text, undo: undo && !isHers)
    }

    /// Tess's long words are 17 on 23, as in her layer, and stop at 28 on 34.
    static let longSize: CGFloat = TessFont.layerSize
    static let longStep: CGFloat = 23
    static let longestStep: CGFloat = 34

    /// What to add between the lines, whose own step is `natural`, for them to stand `wanted` apart.
    static func space(natural: CGFloat, wanted: CGFloat) -> CGFloat {
        max(0, min(wanted, longestStep) - natural)
    }

    /// `widths` are the forms' one-line widths, longest first; `beside` the room next to the action word; `row` the
    /// room across the whole foot; `height` one line's height.
    static func choose(widths: [CGFloat], undo: Bool, beside: CGFloat, row: CGFloat, height: CGFloat) -> Self {
        let fitsUp = !undo || height + undoHeight - tuck <= ceiling + floor
        if fitsUp {
            // Only a line with an Undo is ever shortened; an answer is always whole.
            if let form = widths.firstIndex(where: { $0 <= beside }), undo || form == 0 {
                return .beside(form: form)
            }
        }
        if undo, let form = widths.firstIndex(where: { $0 <= row }) {
            return .above(form: form)
        }
        return .long
    }

    private static let joins: Set<String> = ["and", "with", "for", "from"]

    /// The line, then the same line with a shorter name: "Protein bar and oat milk, done" gives "Protein bar, done".
    /// What happened is never cut, and only a receipt (a thing, then a few words) has a name to shorten.
    static func forms(_ line: String) -> [String] {
        let parts = line.components(separatedBy: ", ")
        guard parts.count == 2, parts[1].split(separator: " ").count <= 4 else { return [line] }
        var forms = [line]
        let words = parts[0].split(separator: " ")
        for name in FitLine.cuts(parts[0]).dropFirst() where !forms.contains("\(name), \(parts[1])") {
            // One of several things, or a thing without what comes with it, is still a name. "Apartment renters" of
            // "Apartment renters insurance" is not: that one stays whole and takes a second line.
            let next = name.split(separator: " ").count
            if words.indices.contains(next), joins.contains(words[next].lowercased()) {
                forms.append("\(name), \(parts[1])")
            }
        }
        return forms
    }

    /// How far the words' bottom sits under (positive) or over the foot of her touch box, for the action word `verb`.
    func drop(verb: CGRect?, foot: CGFloat, height: CGFloat, undo: Bool) -> CGFloat {
        switch self {
        case .beside where undo:
            let block = height + Self.undoHeight - Self.tuck
            let top = max(verb?.minY ?? foot - Self.ceiling, foot - Self.ceiling)
            return min(Self.floor, top + block - foot)
        case .above:
            guard let verb else { return 0 }
            return verb.minY - Self.clear / 2 - foot
        default:
            return 0
        }
    }
}

/// What stands at the foot now, in screen coordinates. Each view speaks for itself and takes only its own back, so an
/// old view leaving never clears what a new one said.
@MainActor @Observable
final class FootPlaces {
    private struct Words: Equatable {
        let owner: UUID
        var frame: CGRect
        var movesActionWord: Bool
    }

    private var words: [Words] = []
    /// The lines that stand, the newest last. One that leaves stands until it is gone, and stands on if it is
    /// called back while it still leaves.
    @ObservationIgnored private var standing: [(owner: UUID, text: String)] = []
    private var verbs: [(owner: UUID, frame: CGRect, color: Color)] = []

    /// Tess's words, nil when there are none: the room under them makes way (`TessLineRoom`).
    var line: CGRect? {
        words.last?.frame
    }

    /// Her words run over one line, so the action word steps aside for them.
    var movesActionWord: Bool {
        words.last?.movesActionWord ?? false
    }

    /// The action word's verb: a one-line Undo stands beside it.
    var verb: CGRect? {
        verbs.last?.frame
    }

    /// The small line under the action word (global), whether or not it has words now; nil at sizes with no room for
    /// one.
    @ObservationIgnored var smallLine: CGRect?

    /// The room's color, as its action word wears it: "Undo" wears it too.
    var color: Color? {
        verbs.last?.color
    }

    /// Her line that has come in whole; nil while it still waits for its place.
    var read: String? {
        standing.last?.text
    }

    func stands(_ text: String?, by owner: UUID) {
        standing.removeAll { $0.owner == owner }
        if let text {
            standing.append((owner, text))
        }
    }

    func say(_ frame: CGRect?, movesActionWord: Bool, by owner: UUID) {
        guard let frame else {
            words.removeAll { $0.owner == owner }
            return
        }
        let new = Words(owner: owner, frame: frame, movesActionWord: movesActionWord)
        if let index = words.firstIndex(where: { $0.owner == owner }) {
            words[index] = new
        } else {
            words.append(new)
        }
    }

    func act(_ frame: CGRect?, color: Color, by owner: UUID) {
        guard let frame else {
            verbs.removeAll { $0.owner == owner }
            return
        }
        if let index = verbs.firstIndex(where: { $0.owner == owner }) {
            verbs[index] = (owner, frame, color)
        } else {
            verbs.append((owner, frame, color))
        }
    }
}

/// How the words at the foot take turns: what stood there leaves first, then the next thing comes. She never moves.
enum FootTurn {
    /// How long anything at the foot takes to leave, and so how long the next thing waits.
    static let leaves = 0.18
    static let arrives = 0.16
    /// The same wait as a pause, with a frame or two for the leaving to begin.
    static let pause = Duration.seconds(leaves + 0.03)

    private static func gone(_ reduceMotion: Bool) -> AnyTransition {
        let fade = MotionPolicy.resolve(.easeOut(duration: leaves), reduceMotion: reduceMotion)
        let way = reduceMotion ? AnyTransition.opacity : AnyTransition.offset(x: 12).combined(with: .opacity)
        return way.animation(fade)
    }

    private static func comes(_ reduceMotion: Bool) -> AnyTransition {
        let fade = MotionPolicy.resolve(.easeOut(duration: arrives), reduceMotion: reduceMotion)
        return AnyTransition.opacity.animation(fade.delay(leaves))
    }

    /// Her words bring themselves in once the room has made way (`FootWords`).
    static func words(reduceMotion: Bool) -> AnyTransition {
        .asymmetric(insertion: .identity, removal: gone(reduceMotion))
    }

    static func ask(reduceMotion: Bool) -> AnyTransition {
        .asymmetric(insertion: comes(reduceMotion), removal: gone(reduceMotion))
    }

    static func status(waits: Bool, reduceMotion: Bool) -> AnyTransition {
        .asymmetric(insertion: waits ? comes(reduceMotion) : .opacity, removal: gone(reduceMotion))
    }
}

/// Tess's line at the foot with its Undo. Each line is a view of its own that measures itself from the start: one that
/// took another's place in the frame that brought it in was never measured, and stayed unseen until it went.
struct FootWords: View {
    let text: String
    /// Her touch box on the screen: the words stand from it.
    let soul: CGRect
    /// Takes back what the line says; nil when there is nothing to take back.
    let undo: (() -> Void)?
    /// Her answer to something he said to her, rather than a line about what was done.
    let isHers: Bool
    /// He touched a longer answer with nothing to take back: it goes, and the action word is back.
    let dismiss: () -> Void
    /// He is rolling a long answer under his finger, or has stopped.
    let rolls: (Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            FootLine(text: text, soul: soul, undo: undo, isHers: isHers, dismiss: dismiss, rolls: rolls)
                .id(text)
                .transition(FootTurn.words(reduceMotion: reduceMotion))
        }
    }
}

/// One line, from the moment it is said until it goes. It measures itself, so it holds at any text size.
private struct FootLine: View {
    let text: String
    /// Her touch box on the screen: the words stand from it.
    let soul: CGRect
    /// Takes back what the line says; nil when there is nothing to take back.
    let undo: (() -> Void)?
    /// Her answer to something he said to her, rather than a line about what was done.
    let isHers: Bool
    /// He touched a longer answer with nothing to take back: it goes, and the action word is back.
    let dismiss: () -> Void
    /// He is rolling a long answer under his finger, or has stopped.
    let rolls: (Bool) -> Void

    /// What has made way for the words so far. Nothing is written over what is still leaving.
    private enum Cleared: Int {
        /// Not even what stood beside her.
        case nothing
        /// What stood beside her: enough for one line.
        case foot
        /// The rows and the action word too: a longer answer needs them out.
        case room
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var sizes: [String: CGSize] = [:]
    /// One and two lines of a long answer, for its line's height and step.
    @ScaledMetric(relativeTo: .body) private var longStep = FootWordsSpot.longStep
    @State private var one: CGFloat = 0
    @State private var two: CGFloat = 0
    @State private var cleared = Cleared.nothing
    /// The long answer he touched away: its words leave first (`going`), then only its Undo stays (`folded`), for the
    /// rest of its time.
    @State private var going: String?
    @State private var folded: String?
    @State private var frame: CGRect?
    @State private var owner = UUID()
    /// How far a long answer is rolled, and whether his finger is on it.
    @State private var rolled: CGFloat = 0
    @State private var isRolling = false
    private let foot = TessVoice.shared.foot

    private var isReceipt: Bool {
        FootWordsSpot.isReceipt(text, undo: undo != nil)
    }

    /// One line: a receipt in the app's own type, or Tess in hers.
    private var lineFont: Font {
        isReceipt ? Theme.voice : TessFont.line(21)
    }

    private var isLongReceipt: Bool {
        FootWordsSpot.isLongReceipt(text, undo: undo != nil, isHers: isHers)
    }

    private var longFont: Font {
        isLongReceipt ? Theme.voice : TessFont.line(FootWordsSpot.longSize)
    }

    /// Everything here stops growing at 28 pt, and her 17 pt reaches it a step later than the 21 pt lines.
    private var longLimit: DynamicTypeSize {
        isLongReceipt ? .xxxLarge : .accessibility1
    }

    /// The space between a long answer's lines, and how far each line is from the one above it.
    private var space: CGFloat {
        isLongReceipt ? 0 : FootWordsSpot.space(natural: two - one, wanted: longStep)
    }

    private var step: CGFloat {
        two - one + space
    }

    var body: some View {
        let forms = FootWordsSpot.forms(text)
        let measured = forms.compactMap { sizes[$0] }
        let line = measured.first?.height ?? 26
        let isFolded = folded == text && undo != nil
        // Level with the action word: both stand in the taller one's height.
        let height = isFolded ? min(FootWordsSpot.foldedHeight, foot.verb?.height ?? line)
            : max(line, foot.verb?.height ?? 0)
        let right = soul.maxX + 13 - FootWordsSpot.edge
        let row = right - Theme.Spacing.gutter
        let beside = foot.verb.map { right - $0.maxX - FootWordsSpot.clear } ?? row
        let isMeasured = measured.count == forms.count && one > 0 && two > one && !soul.isEmpty
        let spot = isMeasured
            ? FootWordsSpot.choose(
                widths: isFolded ? [FootWordsSpot.undoWidth] : measured.map(\.width),
                undo: undo != nil,
                beside: beside,
                row: row,
                height: height
            )
            : .beside(form: 0)
        // At the largest text sizes a long answer has the page's whole width, above her, and Undo stands on her line.
        let isAbove = typeSize.isAccessibilitySize && (spot == .long || isFolded && spot == .beside(form: 0))
        let needs = !isMeasured ? Cleared.nothing : spot == .long ? .room : .foot
        let isShown = isMeasured && cleared.rawValue >= needs.rawValue
        Group {
            if isMeasured {
                standing(forms, spot: spot, height: height, isAbove: isAbove, isFolded: isFolded)
            } else {
                // Nothing is laid out before its place is known: a long answer on one line is wider than the screen.
                Color.clear.frame(width: 1, height: 1)
            }
        }
        // Read only in the place it keeps, and only once that place is empty. When a longer line needs more room
        // it goes from sight at once, so nothing is ever written over what is leaving.
        .offset(x: isShown || reduceMotion ? 0 : 12)
        .opacity(isShown ? 1 : 0)
        .animation(isShown ? MotionPolicy.resolve(.easeOut(duration: FootTurn.arrives), reduceMotion: reduceMotion)
            : nil, value: isShown)
        .contentShape(Rectangle())
        .gesture(TapGesture().onEnded { touched() }, isEnabled: spot == .long)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
            frame = $0
            foot.say($0, movesActionWord: spot == .long, by: owner)
        }
        .onChange(of: spot) { _, now in foot.say(frame, movesActionWord: now == .long, by: owner) }
        .onChange(of: isShown, initial: true) { _, now in
            foot.stands(now ? text : nil, by: owner)
            ShellProbe.say("her words \(now ? "stand" : "wait"): measured \(isMeasured), cleared \(cleared.rawValue) of "
                + "\(needs.rawValue), Undo \(undo != nil)")
        }
        .onDisappear {
            foot.say(nil, movesActionWord: false, by: owner)
            foot.stands(nil, by: owner)
            if isRolling {
                rolls(false)
            }
        }
        .task(id: needs) {
            if needs.rawValue > cleared.rawValue {
                try? await Task.sleep(for: FootTurn.pause)
                guard !Task.isCancelled else { return }
            }
            cleared = needs
        }
        .background { measure(forms) }
        // A line with nothing to take back is centered on her; the rest stands on her foot.
        .frame(minHeight: undo == nil ? BottomChrome.soulHeight : nil)
        .padding(.bottom, isAbove ? 0
            : -spot.drop(verb: foot.verb, foot: soul.maxY, height: height, undo: undo != nil))
        .padding(.leading, isAbove ? Self.margin - Theme.Spacing.gutter : 0)
        .padding(.trailing, (isAbove ? Self.margin : FootWordsSpot.edge) - 13)
        .shadow(color: Theme.Colors.paper.opacity(0.9), radius: 6)
        // Never wider than the foot, whatever it says, so it can't push her.
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
        // The receipt, a short answer and Undo stop growing at 28 pt; a long answer sets its own limit.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    /// The words and their Undo: over each other, or at the largest text sizes the words above her with Undo on her
    /// line.
    @ViewBuilder
    private func standing(_ forms: [String], spot: FootWordsSpot, height: CGFloat, isAbove: Bool,
                          isFolded: Bool) -> some View
    {
        if isAbove {
            ZStack(alignment: .bottomTrailing) {
                if !isFolded {
                    words(forms, spot: spot, height: height, isAbove: true)
                        .padding(.bottom, BottomChrome.soulHeight)
                }
                if let undo {
                    undoWord(undo, isFolded: isFolded)
                        .frame(height: BottomChrome.soulHeight)
                        .padding(.trailing, FootWordsSpot.edge - Self.margin)
                }
            }
        } else {
            VStack(alignment: .trailing, spacing: 0) {
                if isFolded {
                    // Undo keeps its place under the line that was there.
                    Color.clear.frame(width: 1, height: height)
                } else {
                    words(forms, spot: spot, height: height, isAbove: false)
                }
                if let undo {
                    undoWord(undo, isFolded: isFolded)
                        .padding(.top, -FootWordsSpot.tuck)
                }
            }
        }
    }

    /// The page's own margin, which a long answer keeps at the largest text sizes.
    private static let margin: CGFloat = 24

    /// A stray touch never loses the way back: with an Undo, only the words go. They are gone before the room is back.
    private func touched() {
        guard undo != nil else {
            dismiss()
            return
        }
        guard going != text else { return }
        let leaving = text
        withTesseraAnimation(.easeOut(duration: FootTurn.leaves), reduceMotion: reduceMotion) { going = leaving }
        Task { @MainActor in
            try? await Task.sleep(for: FootTurn.pause)
            withTesseraAnimation(reduceMotion: reduceMotion) { folded = leaving }
            going = nil
        }
    }

    private func undoWord(_ undo: @escaping () -> Void, isFolded: Bool) -> some View {
        Button("Undo", action: undo)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .buttonStyle(InkLabelWordStyle(color: foot.color ?? Theme.Colors.liveInk, keepsColor: true, silent: true))
            .accessibilityHint(isFolded ? text : "")
            .undoDries(id: text)
            // Gone at once, so "taken back" is never drawn over a fading Undo.
            .transition(.identity)
    }

    private func words(_ forms: [String], spot: FootWordsSpot, height: CGFloat, isAbove: Bool) -> some View {
        Group {
            switch spot {
            case let .beside(form):
                Text(forms[form]).lineLimit(1).fixedSize()
                    .frame(height: undo == nil ? nil : height)
            case let .above(form):
                Text(forms[form]).lineLimit(1).fixedSize()
            case .long:
                // Whole at every size: as many lines as it needs, and past its room it rolls a whole line at a time.
                let tall = FootWordsSpot.tallest(line: one, step: step, undo: undo != nil, above: isAbove)
                AsTallAs(most: tall) {
                    ViewThatFits(in: .vertical) {
                        long
                        rolling(tall: tall)
                    }
                }
            }
        }
        // A receipt is quiet and only its "Undo" has color. Tess's own words are in her typeface, in ink.
        .font(spot == .long ? longFont : lineFont)
        .foregroundStyle((spot == .long ? isLongReceipt : isReceipt) ? Theme.Colors.inkSecondary : Theme.Colors.ink)
        .dynamicTypeSize(...(spot == .long ? longLimit : .xxxLarge))
        .opacity(going == text ? 0 : 1)
        // One sentence at a time: a cross-fade printed two over each other.
        .contentTransition(.identity)
        .transition(.identity)
        .accessibilityLabel(text)
    }

    private var long: some View {
        Text(text)
            .lineSpacing(space)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Every line he sees is a whole one, under his finger too, and it comes to rest on one.
    private func rolling(tall: CGFloat) -> some View {
        ScrollView {
            long.textRenderer(WholeLines(from: rolled, limit: rolled + tall, letters: one))
        }
        .scrollTargetBehavior(LineByLine(step: step))
        .scrollIndicatorsFlash(onAppear: true)
        .scrollBounceBehavior(.basedOnSize)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, now in
            rolled = now
        }
        .onScrollPhaseChange { _, phase in
            let now = phase != .idle
            guard now != isRolling else { return }
            isRolling = now
            rolls(now)
        }
        .id(text)
    }

    /// Every form on one line, unseen, for its width at this text size, and the height of a long answer's lines.
    private func measure(_ forms: [String]) -> some View {
        ZStack {
            ForEach(forms, id: \.self) { form in
                Text(form)
                    .font(lineFont)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .lineLimit(1)
                    .fixedSize()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { sizes[form] = $0 }
            }
            Text(verbatim: "A").font(longFont).dynamicTypeSize(...longLimit).fixedSize()
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { one = $0 }
            Text(verbatim: "A\nA").font(longFont).dynamicTypeSize(...longLimit).fixedSize()
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { two = $0 }
        }
        .hidden()
        .accessibilityHidden(true)
    }
}

/// Comes to rest on a whole line.
private struct LineByLine: ScrollTargetBehavior {
    let step: CGFloat

    func updateTarget(_ target: inout ScrollTarget, context _: TargetContext) {
        target.rect.origin.y = (target.rect.origin.y / max(step, 1)).rounded() * step
    }
}

/// As tall as its content needs, up to `most`, whatever room it is offered.
private struct AsTallAs: Layout {
    let most: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: most)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: most))
    }
}
