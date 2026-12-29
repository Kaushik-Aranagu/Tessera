import SwiftUI
import TesseraTess

/// What he said while an earlier ask is still being done, in his own words under it, and what a stop, a closed app or a
/// lost connection left undone (Design's ruling "a second ask waits its turn"). Ink 2, never a room's color: nobody has
/// answered it yet.
struct WaitingAsks: View {
    let line: AskLine?
    /// He lets what was held go on.
    let goOn: () -> Void

    var body: some View {
        if let line {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(line.waiting, id: \.id) { place in
                    words(place.id == line.waiting.first?.id ? "Next, \(place.text)" : place.text)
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
            .tesseraAnimation(.easeOut(duration: 0.18), value: line.waiting.map(\.id))
            .tesseraAnimation(.easeOut(duration: 0.18), value: line.offer)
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
