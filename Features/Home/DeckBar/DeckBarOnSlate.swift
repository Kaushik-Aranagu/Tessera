import SwiftUI

/// The Deck's bar on the workout's slate (sheet 413): the bar and its plates only, as wide as the screen. The workout
/// screen owns the `DeckBar` (`DeckBar(rollsIn: false)`), says what is on it with `show` and `put`, bends it with
/// `lean`, and keeps the number, the words, the touches and VoiceOver.
///
/// It takes 402 x 220 pt with the bar's line 108 pt down. `size` grows it about that line and can be animated without
/// drawing it again: at 1, with the line at y 288 on the screen, it lies exactly on the Deck's own bar.
struct DeckBarOnSlate: View {
    let bar: DeckBar
    var size: CGFloat = 0.7

    static let frame = CGSize(width: 402, height: 220)
    /// The bar's line, from the top of the view.
    static let line: CGFloat = 108
    /// Where the Deck's own bar lies on the screen: the slot's top at 196, and 92 down in it.
    static let deckLine: CGFloat = 288

    var body: some View {
        let slot = LandingKeystone<EmptyView>.size
        KeystoneStage(piece: bar, feature: LiveFeatures.workoutBar, accent: Theme.Colors.Accent.training,
                      bleed: EdgeInsets(top: 0, leading: Self.reach, bottom: 20, trailing: Self.reach),
                      standsAlone: false)
            .scaleEffect(size, anchor: UnitPoint(x: 0.5, y: DeckBarArt.line / slot.height))
            .offset(y: Self.line - DeckBarArt.line)
            .frame(width: Self.frame.width, height: Self.frame.height, alignment: .top)
            // The slate is dark in every look, so the plates are too.
            .environment(\.colorScheme, .dark)
            .accessibilityHidden(true)
    }

    /// Far enough past the slot that the bar still runs off both edges of the screen at 0.7.
    private static let reach: CGFloat = 112
}
