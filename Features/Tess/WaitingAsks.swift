import SwiftUI
import TesseraTess

/// What he said while an earlier ask is still being done, in his own words under it, and what a stop, a closed app or a
/// lost connection left undone (Design's ruling "a second ask waits its turn"). Ink 2, never a room's color: nobody has
/// answered it yet.
struct WaitingAsks: View {
    let line: AskLine?
    /// He lets what was held go on.
    let goOn: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Those on screen. One whose turn has come goes at once, because the same words stand among the lines above in the
    /// same moment; one he took out leaves in 180 ms.
    @State private var shown: [AskLine.Place] = []

    var body: some View {
        if let line {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(shown, id: \.id) { place in
                    words(place.id == shown.first?.id ? "Next, \(place.text)" : place.text)
                        .modifier(AskLanding(from: start(of: place), size: 17))
                        .transition(.opacity)
                }
                if let offer = line.offer {
                    Button(action: goOn) {
                        words(Self.offered(offer))
                            .frame(minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Does it now")
                    .accessibilityIdentifier("tess.goOn")
                    .transition(.opacity)
                }
            }
            .tesseraAnimation(.easeOut(duration: 0.18), value: line.offer)
            .onChange(of: line.waiting.map(\.id), initial: true) { show(line.waiting) }
        }
    }

    private func start(of place: AskLine.Place) -> AskMove.Start? {
        model.askMove.landing.flatMap { $0.id == place.id ? $0.from : nil }
    }

    private func show(_ waiting: [AskLine.Place]) {
        let left = shown.filter { old in !waiting.contains { $0 === old } }
        if left.contains(where: \.isOut) {
            withTesseraAnimation(.easeOut(duration: 0.18), reduceMotion: reduceMotion) { shown = waiting }
        } else {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { shown = waiting }
        }
    }

    private func words(_ text: String) -> some View {
        Text(text)
            .font(Theme.voice(size: 17))
            .foregroundStyle(Theme.Colors.inkSecondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The layer has room for his words in full.
    static func offered(_ offer: AskLine.Offer) -> String {
        guard offer.why == .unreachable else {
            return "Not done yet, " + AskWords.small(offer.asks.map(\.text), limit: 400)
        }
        return "Again, \(all(offer)) with the same words"
    }

    static func all(_ offer: AskLine.Offer) -> String {
        offer.asks.count == 2 ? "both" : "all \(offer.asks.count)"
    }
}
