import SwiftUI

/// What the shell does under Tess's words (a line, an answer, an Undo): they stand at the foot, on the page itself with
/// nothing behind them, so whatever they reach makes way and comes back when they go. This holds for a line of any
/// length and at any text size, because it follows the words' own frame.
struct TessLineRoom: ViewModifier {
    enum Way: Equatable {
        case stay
        /// The place steps out whole (the action word, the dial, the door's facts).
        case aside
        /// A list ends above her words, at this height on the screen, with a short fade.
        case cut(CGFloat)
    }

    /// Clear of her words, and how much of a list fades out above that.
    static let gap: CGFloat = 8
    static let fade: CGFloat = 20

    static func way(_ place: Place, rect: CGRect, line: CGRect?) -> Way {
        guard let line, place != .tess, !rect.isEmpty,
              rect.intersects(line.insetBy(dx: 0, dy: -gap)) else { return .stay }
        // Rows run the whole width, so a short line at the right still ends the list above it.
        return place == .page ? .cut(line.minY - gap) : .aside
    }

    let place: Place
    /// The place on the screen.
    let rect: CGRect
    let screen: CGSize

    func body(content: Content) -> some View {
        let way = Self.way(place, rect: rect, line: TessVoice.shared.lineFrame)
        if place == .page {
            let end: CGFloat = if case let .cut(top) = way { top } else { screen.height + Self.fade }
            content
                .mask(alignment: .topLeading) {
                    VStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: Self.fade)
                    }
                    .frame(width: screen.width, height: max(end, Self.fade))
                }
                .tesseraAnimation(.easeOut(duration: 0.18), value: way)
        } else {
            content
                .opacity(way == .aside ? 0 : 1)
                .allowsHitTesting(way != .aside)
                .accessibilityHidden(way == .aside)
                .tesseraAnimation(.easeOut(duration: 0.18), value: way)
        }
    }
}
