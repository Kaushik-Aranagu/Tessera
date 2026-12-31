import SwiftUI

extension DeckBar {
    func draw(_ context: inout GraphicsContext, look: KeystoneLook) {
        DeckBarArt(bar: self, look: look).draw(&context)
    }
}

/// The Deck's centerpiece in the keystone slot (sheet 407): tonight's bar, with one element per lift for VoiceOver.
struct DeckBarKeystone: View {
    let bar: DeckBar
    let facts: DeckBarFacts
    /// The lift whose page is open, if one is.
    var focus: UUID?

    var body: some View {
        KeystoneStage(piece: bar, feature: LiveFeatures.deckBar, accent: Theme.Colors.Accent.training,
                      bleed: EdgeInsets(top: 0, leading: DeckBarArt.reach, bottom: 4, trailing: DeckBarArt.reach))
            .mask { edges }
            .overlay { spoken }
            .onChange(of: Shown(facts: facts, focus: focus), initial: true) { _, now in
                bar.show(now.facts, focus: now.focus)
            }
    }

    private struct Shown: Equatable {
        var facts: DeckBarFacts
        var focus: UUID?
    }

    /// The bar runs off both edges of the slot and melts into the page.
    private var edges: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: DeckBarArt.reach)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: DeckBarArt.reach)
        }
        .padding(.horizontal, -DeckBarArt.reach)
        .padding(.bottom, -4)
    }

    /// The lifts side by side, each with its weight to turn up and down. They never take a touch.
    @ViewBuilder
    private var spoken: some View {
        if facts.lifts.isEmpty {
            Color.clear
                .accessibilityElement()
                .accessibilityLabel([facts.title, facts.detail].filter { !$0.isEmpty }.joined(separator: ", "))
                .allowsHitTesting(false)
        } else {
            HStack(spacing: 0) {
                ForEach(facts.lifts) { lift in
                    DeckBarSpoken(bar: bar, lift: lift)
                }
            }
            .allowsHitTesting(false)
        }
    }
}

private struct DeckBarSpoken: View {
    let bar: DeckBar
    let lift: DeckBarLift

    var body: some View {
        let element = Color.clear
            .accessibilityElement()
            .accessibilityLabel(lift.name)
            .accessibilityValue(DeckBarWords.spoken(lift, weight: bar.weight(of: lift), load: bar.load(of: lift),
                                                    shown: bar.shown))
            .accessibilityHint("Opens the lift")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { bar.open?(lift) }
        if lift.canChange, !lift.loads.isEmpty {
            turning(element).accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: bar.change(lift.id, by: 1)
                case .decrement: bar.change(lift.id, by: -1)
                @unknown default: break
                }
            }
        } else {
            turning(element)
        }
    }

    /// The swipe on the unit, as an action.
    @ViewBuilder
    private func turning(_ element: some View) -> some View {
        if lift.canTurn {
            element.accessibilityAction(named: bar.shown == .kilograms ? "Show pounds" : "Show kilograms") {
                bar.point(TrainingWallTarget.exercise(lift.exercise).id)
                bar.turnUnit()
            }
        } else {
            element
        }
    }
}
