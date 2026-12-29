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

    /// The most a long answer takes, in whole lines: from her foot up to the room's picture, which stays in sight.
    static func tallest(line: CGFloat, undo: Bool) -> CGFloat {
        let room = 430 - (undo ? undoHeight - tuck : 0)
        return max(1, (room / max(line, 1)).rounded(.down)) * line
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

    /// The line, then the same line with a shorter name: "Protein bar and oat milk, done" gives "Protein bar, done".
    /// What happened is never cut, and only a receipt (a thing, then a few words) has a name to shorten.
    static func forms(_ line: String) -> [String] {
        let parts = line.components(separatedBy: ", ")
        guard parts.count == 2, parts[1].split(separator: " ").count <= 4 else { return [line] }
        var forms = [line]
        for name in FitLine.cuts(parts[0]).dropFirst() where !forms.contains("\(name), \(parts[1])") {
            forms.append("\(name), \(parts[1])")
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

    /// The room's color, as its action word wears it: "Undo" wears it too.
    var color: Color? {
        verbs.last?.color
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

/// Tess's line at the foot with its Undo. It measures itself, so it holds at any text size.
struct FootWords: View {
    let text: String
    /// Her touch box on the screen: the words stand from it.
    let soul: CGRect
    /// Takes back what the line says; nil when there is nothing to take back.
    let undo: (() -> Void)?
    /// He touched a longer answer with nothing to take back: it goes, and the action word is back.
    let dismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sizes: [String: CGSize] = [:]
    /// The long answer he touched away: only its Undo stays, for the rest of its time.
    @State private var folded: String?
    @State private var frame: CGRect?
    @State private var owner = UUID()
    private let foot = TessVoice.shared.foot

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
        let isMeasured = measured.count == forms.count && !soul.isEmpty
        let spot = isMeasured
            ? FootWordsSpot.choose(
                widths: isFolded ? [FootWordsSpot.undoWidth] : measured.map(\.width),
                undo: undo != nil,
                beside: beside,
                row: row,
                height: height
            )
            : .beside(form: 0)
        VStack(alignment: .trailing, spacing: 0) {
            if isFolded {
                // Undo keeps its place under the line that was there.
                Color.clear.frame(width: 1, height: height)
            } else {
                words(forms, spot: spot, height: height, line: line)
            }
            if let undo {
                Button("Undo", action: undo)
                    .buttonStyle(InkLabelWordStyle(color: foot.color ?? Theme.Colors.liveInk, keepsColor: true,
                                                   silent: true))
                    .accessibilityHint(isFolded ? text : "")
                    .undoDries(id: text)
                    .padding(.top, -FootWordsSpot.tuck)
                    // Gone at once, so "taken back" is never drawn over a fading Undo.
                    .transition(.identity)
            }
        }
        // Reads only once it is measured, so it never shows in a place it then leaves.
        .opacity(isMeasured ? 1 : 0)
        .contentShape(Rectangle())
        .gesture(TapGesture().onEnded { touched() }, isEnabled: spot == .long)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
            frame = $0
            foot.say($0, movesActionWord: spot == .long, by: owner)
        }
        .onChange(of: spot) { _, now in foot.say(frame, movesActionWord: now == .long, by: owner) }
        .onDisappear { foot.say(nil, movesActionWord: false, by: owner) }
        .background { measure(forms) }
        // A line with nothing to take back is centered on her; the rest stands on her foot.
        .frame(minHeight: undo == nil ? BottomChrome.soulHeight : nil)
        .padding(.bottom, -spot.drop(verb: foot.verb, foot: soul.maxY, height: height, undo: undo != nil))
        .padding(.trailing, FootWordsSpot.edge - 13 - BottomChrome.soulHeight - Theme.Spacing.m)
        .shadow(color: Theme.Colors.paper.opacity(0.9), radius: 6)
    }

    /// A stray touch never loses the way back: with an Undo, only the words go.
    private func touched() {
        guard undo != nil else {
            dismiss()
            return
        }
        withTesseraAnimation(reduceMotion: reduceMotion) { folded = text }
    }

    private func words(_ forms: [String], spot: FootWordsSpot, height: CGFloat,
                       line: CGFloat) -> some View
    {
        Group {
            switch spot {
            case let .beside(form):
                Text(forms[form]).lineLimit(1).fixedSize()
                    .frame(height: undo == nil ? nil : height)
            case let .above(form):
                Text(forms[form]).lineLimit(1).fixedSize()
            case .long:
                // Whole at every size: as many lines as it needs, and past the room under the picture it scrolls.
                AsTallAs(most: FootWordsSpot.tallest(line: line, undo: undo != nil)) {
                    ViewThatFits(in: .vertical) {
                        long
                        ScrollView { long }
                            .scrollIndicatorsFlash(onAppear: true)
                            .scrollBounceBehavior(.basedOnSize)
                    }
                }
            }
        }
        .font(Theme.voice)
        // An Undo line is a receipt, so it is quiet and only "Undo" has color. An answer is in Tess's own.
        .foregroundStyle(undo != nil && spot != .long ? Theme.Colors.inkSecondary : Theme.Colors.tess)
        // One sentence at a time: a cross-fade printed two over each other.
        .contentTransition(.identity)
        .transition(.identity)
        .accessibilityLabel(text)
    }

    private var long: some View {
        Text(text)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Every form on one line, unseen, for its width at this text size.
    private func measure(_ forms: [String]) -> some View {
        ForEach(forms, id: \.self) { form in
            Text(form)
                .font(Theme.voice)
                .lineLimit(1)
                .fixedSize()
                .onGeometryChange(for: CGSize.self) { $0.size } action: { sizes[form] = $0 }
        }
        .hidden()
        .accessibilityHidden(true)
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
