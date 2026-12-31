import SwiftUI

/// The foot's action (sheet 283 v3): a verb (Figtree 600 24/32, room color) over its object (500 13/18 ink 2) at
/// x 24, bottom 22, 220 x 64. Never "Start Push A": the verb is "Start", the object is "Push A". Tap does it.
/// Swiping across past 56 pt moves to the room's next action (`alternates`): the old verb and its object leave
/// together, then the new pair comes in together from the swipe side. A start (`hold`) needs a 500 ms hold: under his
/// finger the verb pales and fills with color again from left to right; a tap shows "Hold to start." Reduce Motion: a
/// plain swap.
struct LandingFootAction {
    /// One of the room's actions: Log has Write, Speak, List; Deck has Start, Log, Rest; and so on.
    struct Step {
        let verb: String
        var object = ""
        /// A start: needs a 500 ms hold that fills the verb with color.
        var hold = false
        let run: () -> Void
    }

    /// The old drag option (a name and what it does), kept so a drag can still reach a side action.
    struct Option {
        let name: String
        let run: () -> Void
    }

    let word: String
    var object = ""
    var hold = false
    var hint = ""
    var alternates: [Step] = []
    var left: Option?
    var right: Option?
    let run: () -> Void

    /// The room's actions in swipe order: the primary first.
    var steps: [Step] {
        [Step(verb: word, object: object, hold: hold, run: run)] + alternates
    }
}

struct LandingActionWord: View {
    let action: LandingFootAction
    let accent: Color
    /// The shell's move: when set, the verb and its object come in together after this many seconds, once the old
    /// pair has left. Nil (the scaffold) shows them at once.
    var arrival: Double?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The verb's and the object's line heights grow with Dynamic Type, so the two never overlap (AX5 had "Start"
    /// printed over its object).
    @ScaledMetric(relativeTo: .title2) private var verbHeight: CGFloat = 32
    @ScaledMetric(relativeTo: .caption) private var objectHeight: CGFloat = 18
    @State private var arrived = false
    @State private var current = 0
    @State private var direction = 1
    @State private var pull: CGFloat = 0
    @State private var fill: CGFloat = 0
    @State private var holdHint = false
    @State private var isPressed = false
    @State private var cue = HapticCue()
    @State private var objectFrame = CGRect.zero
    @State private var verbFrame: CGRect?
    @State private var owner = UUID()
    private let foot = TessVoice.shared.foot
    @Environment(\.askMove) private var askMove

    private var objectGivesWay: Bool {
        Self.givesWay(objectFrame, to: foot.line)
    }

    /// Within 12 pt of Tess's one line, the small line under the verb leaves.
    static func givesWay(_ object: CGRect, to line: CGRect?) -> Bool {
        guard let line, !object.isEmpty else { return false }
        return object.insetBy(dx: -FootWordsSpot.clear, dy: 0).intersects(line)
    }

    private var step: LandingFootAction.Step {
        let steps = action.steps
        return steps[min(current, steps.count - 1)]
    }

    var body: some View {
        let alignment = Self.alignment(verb: verbHeight, object: objectHeight)
        // The old and the new pair share the slot for a moment, so they stand in one place, never one under the other.
        ZStack(alignment: alignment) {
            pair
                .id("\(current).\(step.verb)")
                .transition(reduceMotion ? .asymmetric(
                    insertion: .opacity.animation(MotionPolicy.reducedMotionFade.delay(ShellTiming.reducedFade)),
                    removal: .opacity.animation(MotionPolicy.reducedMotionFade)
                ) : .asymmetric(
                    insertion: .offset(x: 24 * CGFloat(direction), y: 0).combined(with: .opacity)
                        .animation(.easeOut(duration: Self.arrives).delay(Self.leaves)),
                    removal: .offset(x: -16 * CGFloat(direction), y: 0).combined(with: .opacity)
                        .animation(.easeIn(duration: Self.leaves))
                ))
        }
        .offset(x: arrived || arrival == nil || reduceMotion ? 0 : -16)
        .opacity(arrived || arrival == nil ? 1 : 0)
        .animation(arrival.map {
            // Reduce Motion fades too, but still one after the other.
            reduceMotion ? MotionPolicy.reducedMotionFade.delay(ShellTiming.reducedFade)
                : .easeOut(duration: Self.arrives).delay($0)
        }, value: arrived)
        .frame(width: 220, height: Self.slot, alignment: alignment)
        .offset(x: max(-18, min(18, pull / 3)))
        .contentShape(Rectangle())
        .onTapGesture { tapped() }
        .onLongPressGesture(minimumDuration: 0.5, pressing: { pressing in
            guard step.hold else { return }
            withAnimation(.easeOut(duration: 0.12)) { isPressed = pressing }
            withAnimation(pressing ? .linear(duration: 0.5) : .easeOut(duration: 0.2)) { fill = pressing ? 1 : 0 }
        }, perform: {
            guard step.hold else { return }
            cue.play(.done)
            step.run()
            withAnimation(.easeOut(duration: 0.2)) { fill = 0 }
        })
        .simultaneousGesture(swipe)
        .tesseraFeedback(cue)
        .onAppear {
            arrived = true
            // Back after it was covered: it stands where it stood, so nothing measures it again, and a line of hers
            // would think the foot is empty.
            if let verbFrame {
                foot.act(verbFrame, color: accent, by: owner)
            }
        }
        .onDisappear { foot.act(nil, color: accent, by: owner) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(step.object.isEmpty ? step.verb : "\(step.verb), \(step.object)")
        .accessibilityHint(action.hint)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { step.run() }
        .accessibilityActions {
            if let left = action.left {
                Button(left.name, action: left.run)
            }
            if let right = action.right {
                Button(right.name, action: right.run)
            }
            ForEach(Array(action.alternates.enumerated()), id: \.offset) { _, alternate in
                Button(alternate.verb, action: alternate.run)
            }
        }
    }

    /// The foot's slot height (220 x 64 on the 402 x 874 frame).
    static let slot: CGFloat = 64
    /// What the gap above the slot can take.
    static let spare: CGFloat = 40

    /// Verb over object fits the slot from its top at regular sizes; at large sizes the two stack upward from the
    /// slot's bottom instead, so they keep their own lines and never run off the screen's foot.
    static func alignment(verb: CGFloat, object: CGFloat) -> Alignment {
        verb * 1.3 + object > slot ? .bottomLeading : .topLeading
    }

    /// How long the old pair takes to leave on a swipe, and the new one to arrive after it.
    static let leaves = 0.16
    static let arrives = 0.3

    /// The verb over its object: one thing, so they come and go together.
    private var pair: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .leading) {
                verb(holdHint ? "Hold to \(step.verb.lowercased())" : step.verb,
                     color: accent.opacity(step.hold && isPressed ? 0.35 : 1))
                if step.hold {
                    verb(step.verb, color: accent)
                        .mask(alignment: .leading) {
                            Rectangle().frame(width: 220 * fill)
                        }
                }
            }
            .frame(height: verbHeight, alignment: .leading)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                verbFrame = $0
                foot.act($0, color: accent, by: owner)
                foot.smallLine = hasSmallLine
                    ? CGRect(x: $0.minX, y: $0.maxY, width: Self.smallLineWidth, height: objectHeight) : nil
            }
            .onChange(of: accent) { _, now in foot.act(verbFrame, color: now, by: owner) }
            // The object stays through the first large sizes (the pair stacks up from the slot's foot). Past those the
            // verb stands alone (VoiceOver still reads both), so the foot never rises into the doors above it.
            if !step.object.isEmpty, hasSmallLine {
                object
                    .frame(minHeight: objectHeight, alignment: .leading)
                    // Only this small line leaves for a one-line Undo, and only when the two would come close. It keeps
                    // its place, so the verb never moves.
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { objectFrame = $0 }
                    .opacity(objectGivesWay ? 0 : 1)
                    .tesseraAnimation(.easeOut(duration: 0.18), value: objectGivesWay)
                    // His own words are on their way here: they are drawn once, by the move, until they land.
                    .opacity(askMove?.hidesSmallLine == true ? 0 : 1)
            }
        }
    }

    /// One line; a longer one takes a second before any of it is cut.
    private var object: some View {
        let words = Text(step.object)
            .font(.custom("Figtree", size: 13, relativeTo: .caption).weight(.medium))
            .foregroundStyle(Theme.Colors.inkSecondary)
        return ViewThatFits(in: .horizontal) {
            words.lineLimit(1).fixedSize()
            words.lineLimit(2).minimumScaleFactor(0.85).fixedSize(horizontal: false, vertical: true)
        }
        .contentTransition(.identity)
    }

    private var hasSmallLine: Bool {
        verbHeight * 1.3 + objectHeight <= Self.slot + Self.spare
    }

    /// Clear of Tess and of what stands beside her.
    private static let smallLineWidth: CGFloat = 220

    private func verb(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.custom("Figtree", size: 24, relativeTo: .title2).weight(.semibold))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
    }

    private func tapped() {
        if step.hold {
            holdHint = true
            Task {
                try? await Task.sleep(for: .seconds(1.6))
                holdHint = false
            }
            return
        }
        step.run()
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                pull = value.translation.width
            }
            .onEnded { value in
                withTesseraAnimation(Theme.Motion.snappy, reduceMotion: reduceMotion) { pull = 0 }
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                if abs(value.translation.width) > 56, action.steps.count > 1 {
                    direction = value.translation.width < 0 ? 1 : -1
                    let count = action.steps.count
                    withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) {
                        current = (current + direction + count) % count
                    }
                    cue.play(.selection)
                } else if abs(value.translation.width) > 56 {
                    // No other action: the old drag options still answer.
                    if value.translation.width > 0 {
                        action.right?.run()
                    } else {
                        action.left?.run()
                    }
                }
            }
    }
}
