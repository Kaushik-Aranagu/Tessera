import SwiftUI

/// The words under a centerpiece at rest (sheet 415). When the hint has done its work the fact rises 8 pt into its
/// place; with Reduce Motion it is simply there. A room without a fact leaves the line empty.
struct HintLine<Line: View>: View {
    let hint: RoomHint
    /// What the centerpiece says while he touches it; nil at rest.
    var spoken: String?
    @ViewBuilder let line: (String) -> Line

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let words = hint.line(learned: HintStore.shared.learned)
        let isFact = words != hint.text
        ZStack(alignment: .leading) {
            if let shown = spoken ?? words {
                line(shown)
                    .id(isFact)
                    .transition(.asymmetric(
                        insertion: reduceMotion ? .identity : .offset(y: 8).combined(with: .opacity),
                        removal: .identity
                    ))
            }
        }
        // Never while the centerpiece is speaking: then the fact is simply there when it stops.
        .animation(spoken == nil ? MotionPolicy.resolve(Theme.Motion.firm, reduceMotion: reduceMotion) : nil,
                   value: isFact)
        .onAppear { HintStore.shared.refresh() }
    }
}
