import SwiftUI

// Every line leads somewhere (sheet 427). A small line opens the page of what it came from, and its own words cross
// the screen and become that page's name. Going back sends the same words home. A line says where it leads through
// `SlotContent.leads`; one that leads nowhere has no entry and takes no touch.

/// A small line as it stands on the landing: what it says, what it opens and how it is written.
struct LeadWord: Equatable {
    let lead: String
    let text: String
    /// In the shell's own space.
    var frame: CGRect
    var size: CGFloat = 15
    var weight: Font.Weight = .regular
    var color: Color = Theme.Colors.inkSecondary
}

/// The words in the air between a line and the name of the page it opened. One at a time: a new tap takes its place,
/// and turning back halfway sends them home from where they are.
@MainActor
@Observable
final class WordFlight {
    struct Trip: Equatable {
        let word: LeadWord
        let name: String
        let home: ShellRoute
        let page: ShellRoute
    }

    /// From the tap until the words stand still.
    static let seconds = 0.62
    /// The page's own words take over once they have finished arriving themselves.
    static let hold = 0.86
    /// A tap that opens no page in the shell (a full page, a mode) is forgotten.
    static let patience = 0.5
    static let curve = Animation.timingCurve(0.3, 0.75, 0.2, 1, duration: seconds)

    /// Kept while its page is open, for the way home.
    private(set) var trip: Trip?
    /// The words are in the air: the line and the page's name wait, unseen.
    private(set) var isFlying = false
    /// 0 at the line, 1 at the page's name.
    private(set) var progress: CGFloat = 0
    @ObservationIgnored private var tapped: (word: LeadWord, at: ContinuousClock.Instant)?
    @ObservationIgnored private var landing: Task<Void, Never>?

    func tap(_ word: LeadWord, at now: ContinuousClock.Instant = .now) {
        tapped = (word, now)
    }

    /// The shell is going from one page to another. True when the words fly with it.
    @discardableResult
    func follow(from: ShellRoute, to next: ShellRoute, screen: Screen, reduceMotion: Bool,
                at now: ContinuousClock.Instant = .now) -> Bool
    {
        let word = tapped.flatMap { $0.at.duration(to: now) < .seconds(Self.patience) ? $0.word : nil }
        tapped = nil
        if let word, from.level == 0, next.level > 0, from.room == next.room, let name = Self.name(on: screen) {
            trip = Trip(word: word, name: name, home: from, page: next)
            fly(to: 1, reduceMotion: reduceMotion)
            return !reduceMotion
        }
        guard let trip, from == trip.page, next == trip.home else {
            if let trip, next == trip.home || next.room != trip.home.room {
                self.trip = nil
            }
            stop()
            return false
        }
        guard Self.stands(trip.word, on: screen) else {
            // The line has changed since (the thing is done): there is no home to go to.
            self.trip = nil
            stop()
            return false
        }
        fly(to: 0, reduceMotion: reduceMotion)
        return !reduceMotion
    }

    func hides(_ lead: String, text: String) -> Bool {
        isFlying && trip?.word.lead == lead && trip?.word.text == text
    }

    /// The page's name as the shell shows it.
    static func name(on screen: Screen) -> String? {
        guard case let .pageTitle(title)? = screen[.doorTitle]?.payload, !title.name.isEmpty else { return nil }
        return title.name
    }

    static func stands(_ word: LeadWord, on screen: Screen) -> Bool {
        guard let needs = screen[.needs], case let .lines(lines) = needs.payload else { return false }
        return lines.indices.contains(where: { lines[$0] == word.text && needs.lead(at: $0) == word.lead })
    }

    private func fly(to end: CGFloat, reduceMotion: Bool) {
        landing?.cancel()
        guard !reduceMotion else {
            stop()
            return
        }
        if !isFlying {
            // At its start with nothing to see, and only then on its way.
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                progress = 1 - end
                isFlying = true
            }
        }
        landing = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled else { return }
            withTesseraAnimation(Self.curve, reduceMotion: false) { progress = end }
            try? await Task.sleep(for: .seconds(Self.hold))
            guard !Task.isCancelled else { return }
            stop()
        }
    }

    /// The real words are exactly where these stand, so they change places in one frame.
    private func stop() {
        landing?.cancel()
        guard isFlying else { return }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { isFlying = false }
    }
}

/// Where the words are and how they look on the way.
struct WordFlightPath: Equatable {
    /// The left end of the line and of the page's name, at half their height.
    let line: CGPoint
    let name: CGPoint
    let lineSize: CGFloat
    let nameSize: CGFloat

    func point(at progress: CGFloat) -> CGPoint {
        CGPoint(x: line.x + (name.x - line.x) * progress, y: line.y + (name.y - line.y) * progress)
    }

    func size(at progress: CGFloat) -> CGFloat {
        lineSize + (nameSize - lineSize) * progress
    }

    /// The line's words turn into the page's name between 30% and 70% of the way.
    static func turned(at progress: CGFloat) -> CGFloat {
        min(max((progress - 0.3) / 0.4, 0), 1)
    }
}

/// The words in the air, over everything else and out of the way of touches and VoiceOver.
struct WordFlightView: View {
    let flight: WordFlight
    /// The page's title place, in the shell's own space.
    let title: CGRect

    var body: some View {
        if flight.isFlying, let trip = flight.trip {
            let word = trip.word
            WordFlightCopies(progress: flight.progress,
                             path: WordFlightPath(line: CGPoint(x: word.frame.minX, y: word.frame.midY),
                                                  name: CGPoint(x: title.minX, y: title.minY + Self.nameHeight / 2),
                                                  lineSize: word.size, nameSize: PageTitleView.nameSize),
                             word: word, name: trip.name, width: title.width)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .transition(.identity)
        }
    }

    /// The name's own line at the top of the title place.
    static let nameHeight: CGFloat = 46
}

private struct WordFlightCopies: View, Animatable {
    var progress: CGFloat
    let path: WordFlightPath
    let word: LeadWord
    let name: String
    let width: CGFloat

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let point = path.point(at: progress)
        let size = path.size(at: progress)
        let turned = WordFlightPath.turned(at: progress)
        ZStack(alignment: .topLeading) {
            FitLine(forms: FitLine.cuts(word.text), size: word.size, color: word.color, weight: word.weight)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .frame(width: word.frame.width, height: word.frame.height, alignment: .leading)
                .scaleEffect(size / path.lineSize, anchor: .leading)
                .offset(x: point.x, y: point.y - word.frame.height / 2)
                .opacity(1 - turned)
            FitLine(forms: FitLine.cuts(name), size: path.nameSize, color: Theme.Colors.ink, weight: .bold)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .frame(width: width, height: WordFlightView.nameHeight, alignment: .leading)
                .scaleEffect(size / path.nameSize, anchor: .leading)
                .offset(x: point.x, y: point.y - WordFlightView.nameHeight / 2)
                .opacity(turned)
        }
    }
}

extension EnvironmentValues {
    /// The shell's words in flight; nil outside the shell, where a line only opens its page.
    @Entry var wordFlight: WordFlight?
}

/// A small line that opens what it came from. The words stay as they are drawn; only the touch is larger, `above` and
/// `below` the line, so that it is 44 pt high. Without a lead it is the plain line.
struct LeadLine<Label: View>: View {
    let word: LeadWord?
    var above: CGFloat = 0
    var below: CGFloat = 0
    let open: (String) -> Void
    @ViewBuilder let label: () -> Label

    @Environment(\.wordFlight) private var flight
    @Environment(\.wordCarry) private var carry
    @State private var frame = CGRect.zero

    var body: some View {
        if let word {
            Button {
                // He held it: letting go is not a tap.
                guard carry?.ownsTouch != true else { return }
                var word = word
                word.frame = frame
                flight?.tap(word)
                open(word.lead)
            } label: {
                label().contentShape(LeadTouch(above: above, below: below))
            }
            .buttonStyle(.plain)
            .opacity(flight?.hides(word.lead, text: word.text) == true ? 0
                : carry?.isAway(word.lead) == true ? WordCarry.ghost : 1)
            .carried(WordCarry.Word(id: word.lead, text: word.text, color: Theme.Colors.ink))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(BridgePlace.space)) } action: { frame = $0 }
            .accessibilityHint("Opens its page")
            .accessibilityIdentifier("shell.lead.\(word.lead)")
        } else {
            label()
        }
    }
}

private struct LeadTouch: Shape {
    let above: CGFloat
    let below: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY - above, width: rect.width, height: rect.height + above + below))
    }
}
