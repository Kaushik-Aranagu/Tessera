import SwiftUI

/// The Watch's centerpiece in the keystone slot (sheet 407), with one element per flower for VoiceOver.
struct MeadowKeystone: View {
    let meadow: Meadow
    let facts: MeadowFacts
    /// The routine whose page is open, if one is.
    var focus: UUID?

    var body: some View {
        KeystoneStage(piece: meadow, feature: LiveFeatures.watchMeadow, accent: WatchRoomContent.accent,
                      bleed: EdgeInsets(top: 0, leading: 24, bottom: 6, trailing: 24))
            .overlay { spoken }
            .onChange(of: Shown(facts: facts, focus: focus), initial: true) { _, now in
                meadow.show(now.facts)
                meadow.point(now.focus?.uuidString)
            }
    }

    private struct Shown: Equatable {
        var facts: MeadowFacts
        var focus: UUID?
    }

    /// The flowers side by side. They never take a touch.
    @ViewBuilder
    private var spoken: some View {
        if facts.flowers.isEmpty {
            Color.clear
                .accessibilityElement()
                .accessibilityLabel(MeadowFacts.empty)
                .allowsHitTesting(false)
        } else {
            HStack(spacing: 0) {
                ForEach(facts.flowers) { flower in
                    Color.clear
                        .accessibilityElement()
                        .accessibilityLabel(flower.name)
                        .accessibilityValue(flower.caption)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { meadow.open?(flower) }
                        .accessibilityAction(named: "Done") {
                            if flower.bloom != .open {
                                meadow.done?(flower)
                            }
                        }
                }
            }
            .allowsHitTesting(false)
        }
    }
}
