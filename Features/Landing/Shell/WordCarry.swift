import SwiftUI
import TesseraTess

// Hand it to Tess (sheet 428). Hold a word on a room's landing and it lifts, one touch in the hand; its place keeps a
// faint copy. Close to her she takes it, and the wheel holds what he can ask about that one thing (`HandedPage`).
// Anywhere else it goes home. Holding still finishes a thing as before: the difference is the movement.

/// The word in his hand and what she holds after it. One per shell.
@MainActor
@Observable
final class WordCarry {
    /// The word as it is drawn in its place.
    struct Word: Equatable {
        /// The line's lead or the widget item's id.
        let id: String
        let text: String
        var size: CGFloat = 26
        var color: Color = Theme.Colors.ink
        var family = "Figtree"
        /// The widget item it is; nil for a small line.
        var item: WidgetItem?
    }

    enum Stage: Equatable {
        case rest
        /// Held, not moved yet: staying still finishes it, where it can be finished.
        case held
        case carried
        /// On its way into her.
        case taken
        /// On its way back to its place.
        case home
    }

    static let hold = 0.26
    /// The finger may tremble this much before the hold, and travels this much after it before the word lifts.
    static let slop: CGFloat = 9
    /// She takes a word let go within this of her.
    static let reach: CGFloat = 96
    /// From the touch until a still hold finishes a thing, as the widget's own hold was.
    static let finishes = 0.78
    static let takes = 0.26
    static let returns = 0.35

    private(set) var word: Word?
    private(set) var stage = Stage.rest
    /// Where the word is drawn from (global): his finger, her, or the place it came from.
    private(set) var point = CGPoint.zero
    private(set) var isNear = false
    /// The thing she holds now; the landing shows it until he puts it away.
    private(set) var page: HandedPage?
    private(set) var cue = HapticCue()

    /// The shell's ways to the thing behind an id, to what can be said about it, and to where she stands.
    @ObservationIgnored var holds: (String) -> Bool = { _ in false }
    @ObservationIgnored var ask: (String) -> Handed? = { _ in nil }
    @ObservationIgnored var tess: () -> CGPoint? = { nil }
    /// She has it: the shell keeps how its landing stood.
    @ObservationIgnored var took: () -> Void = {}
    /// Her eyes follow it; nil when his hand is empty.
    @ObservationIgnored var looks: (CGPoint?) -> Void = { _ in }

    @ObservationIgnored private var handed: Handed?
    @ObservationIgnored private var start = CGPoint.zero
    @ObservationIgnored private var still: Task<Void, Never>?
    @ObservationIgnored private var ending: Task<Void, Never>?
    @ObservationIgnored private var quietUntil = ContinuousClock.now

    /// Whether this word can be lifted now. Nothing is lifted while she holds a thing.
    func canHold(_ id: String) -> Bool {
        page == nil && holds(id)
    }

    /// The touch is a hold, so the same touch neither opens nor turns anything.
    var ownsTouch: Bool {
        stage != .rest || ContinuousClock.now < quietUntil
    }

    /// The word is away from its place, which keeps a faint copy.
    func isAway(_ id: String) -> Bool {
        word?.id == id && (stage == .carried || stage == .taken || stage == .home)
    }

    static let ghost = 0.2

    // MARK: His hand

    func press(_ word: Word, at point: CGPoint, finish: (() -> Void)? = nil) {
        guard canHold(word.id) else { return }
        ending?.cancel()
        self.word = word
        handed = nil
        start = point
        self.point = point
        isNear = false
        stage = .held
        still?.cancel()
        guard let finish else { return }
        still = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.finishes - Self.hold))
            guard !Task.isCancelled, let self, stage == .held else { return }
            rest()
            finish()
        }
    }

    func move(to point: CGPoint) {
        switch stage {
        case .held:
            guard hypot(point.x - start.x, point.y - start.y) > Self.slop, let word else { return }
            still?.cancel()
            guard let handed = ask(word.id) else {
                // Nothing true to say about it, or it is private: it stays where it is.
                rest()
                return
            }
            self.handed = handed
            self.point = point
            stage = .carried
            cue.play(.pickedUp)
            looks(point)
        case .carried:
            self.point = point
            looks(point)
            let near = Self.takes(at: point, tess: tess())
            if near != isNear {
                isNear = near
                if near {
                    cue.play(.selection)
                }
            }
        case .rest, .taken, .home: break
        }
    }

    func letGo(reduceMotion: Bool) {
        still?.cancel()
        guard stage == .carried, let word, let handed else {
            rest()
            return
        }
        looks(nil)
        let isTaken = Self.takes(at: point, tess: tess())
        withTesseraAnimation(isTaken ? .timingCurve(0.5, 0, 0.8, 0.4, duration: Self.takes)
            : .timingCurve(0.2, 0.9, 0.2, 1, duration: Self.returns), reduceMotion: reduceMotion)
        {
            stage = isTaken ? .taken : .home
            point = isTaken ? tess() ?? point : start
        }
        ending = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(isTaken ? Self.takes : Self.returns))
            guard !Task.isCancelled, let self else { return }
            if isTaken {
                give(handed, word)
            }
            rest()
        }
    }

    /// The system took the touch.
    func cancel() {
        still?.cancel()
        looks(nil)
        rest()
    }

    /// The same without the hand, for VoiceOver.
    func hand(_ word: Word) {
        guard canHold(word.id), let handed = ask(word.id) else { return }
        give(handed, word)
    }

    func putAway() {
        page = nil
    }

    private func give(_ handed: Handed, _ word: Word) {
        page = HandedPage(handed: handed, word: word)
        took()
    }

    private func rest() {
        if stage != .rest {
            quietUntil = .now + .milliseconds(250)
        }
        stage = .rest
        word = nil
        handed = nil
        isNear = false
    }

    // MARK: Where and how large

    static func takes(at point: CGPoint, tess: CGPoint?) -> Bool {
        tess.map { hypot(point.x - $0.x, point.y - $0.y) < reach } ?? false
    }

    /// It grows small on its way to her.
    static func scale(at point: CGPoint, tess: CGPoint?) -> CGFloat {
        tess.map { min(max(hypot(point.x - $0.x, point.y - $0.y) / 190, 0.42), 1) } ?? 1
    }
}

/// The word in the air, over the whole shell and out of the way of touches and VoiceOver.
struct WordCarryView: View {
    let carry: WordCarry

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            if let word = carry.word, carry.stage == .carried || carry.stage == .taken || carry.stage == .home {
                let origin = proxy.frame(in: .global).origin
                let isHeld = carry.stage == .carried
                let scale = reduceMotion ? 1 : isHeld ? WordCarry.scale(at: carry.point, tess: carry.tess())
                    : carry.stage == .taken ? 0.1 : 0.8
                Text(word.text)
                    .font(.custom(word.family, size: word.size, relativeTo: .title2).weight(.bold))
                    .foregroundStyle(word.color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: proxy.size.width - 48)
                    .fixedSize(horizontal: false, vertical: true)
                    .scaleEffect(scale)
                    .opacity(isHeld ? 1 : 0)
                    // Above the finger, so he sees what he holds.
                    .position(x: carry.point.x - origin.x,
                              y: carry.point.y - origin.y - (isHeld ? 46 * scale + 10 : 0))
                    .transition(.identity)
            }
        }
        .ignoresSafeArea()
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .tesseraFeedback(carry.cue)
    }
}

/// Hold for 0.26 s without moving, then the finger is his hand. Built on `UILongPressGestureRecognizer`, which fails as
/// soon as the finger moves before the hold, so a swipe or a turn that starts on the word is still a swipe.
private struct CarryHold: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let began: (CGPoint) -> Void
    let moved: (CGPoint) -> Void
    let ended: () -> Void
    let cancelled: () -> Void

    /// It runs beside the button and the swipes under the same finger; they stand back while `ownsTouch`.
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool
        {
            true
        }
    }

    func makeCoordinator(converter _: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = WordCarry.hold
        recognizer.allowableMovement = WordCarry.slop
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context _: Context) {
        // Turning it off cancels a hold in progress, so a lift that changes the page never does.
        if recognizer.state == .possible || recognizer.state == .failed {
            recognizer.isEnabled = isEnabled
        }
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context _: Context) {
        let point = recognizer.location(in: nil)
        switch recognizer.state {
        case .began: began(point)
        case .changed: moved(point)
        case .ended: ended()
        case .cancelled, .failed: cancelled()
        default: break
        }
    }
}

private struct Carried: ViewModifier {
    let word: WordCarry.Word?
    let finish: (() -> Void)?

    @Environment(\.wordCarry) private var carry
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if let carry, let word {
            let can = carry.canHold(word.id)
            content
                .gesture(CarryHold(isEnabled: can) { carry.press(word, at: $0, finish: finish) } moved: {
                    carry.move(to: $0)
                } ended: {
                    carry.letGo(reduceMotion: reduceMotion)
                } cancelled: {
                    carry.cancel()
                })
                .accessibilityActions {
                    if can {
                        Button("Ask Tess about it") { carry.hand(word) }
                    }
                }
        } else {
            content
        }
    }
}

extension View {
    /// He can hold this word and carry it to Tess. `finish` is what holding it still does. Nil: the word stays put.
    func carried(_ word: WordCarry.Word?, finish: (() -> Void)? = nil) -> some View {
        modifier(Carried(word: word, finish: finish))
    }
}

extension EnvironmentValues {
    /// The shell's hand; nil outside the shell, where words don't lift.
    @Entry var wordCarry: WordCarry?
}
