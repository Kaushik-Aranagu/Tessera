import SwiftUI

/// The Purse's line in the keystone slot (sheet 407), one VoiceOver element that reads the days up and down.
struct PurseStringKeystone: View {
    let string: PurseString
    let facts: PurseLineFacts

    var body: some View {
        KeystoneStage(piece: string, feature: LiveFeatures.purseLine, accent: LandingAccent.money)
            .overlay { spoken }
            .onChange(of: facts, initial: true) { _, now in string.show(now) }
    }

    private var spoken: some View {
        Color.clear
            .accessibilityElement()
            .accessibilityLabel(facts.hasLine ? "Money this month" : PurseLineFacts.none)
            .accessibilityValue(value)
            .accessibilityAdjustableAction { direction in
                let now = string.reading ?? facts.today
                let step = direction == .increment ? 1 : -1
                string.read(now + step)
            }
            .allowsHitTesting(false)
    }

    private var value: String {
        guard facts.hasLine else { return "" }
        let said = string.said
        let short = said.value.rounded() < 0 ? "short by about" : "about"
        return "\(short) \(PurseString.figure(said.value)) \(said.words)"
    }
}
