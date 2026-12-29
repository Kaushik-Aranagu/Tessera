import SwiftUI

/// What the shell does under Tess's words: they stand at the foot on the page itself, with nothing behind them, so
/// whatever they reach makes way and comes back when they go. It follows the words' own frame, so it holds for a line
/// of any length and at any text size.
struct TessLineRoom: ViewModifier {
    /// Clear of her words.
    static let gap: CGFloat = 8

    /// A place steps out whole when her words reach it. The action word leaves only for a longer answer, and a page
    /// stays: its rows end above the words one by one (`endsAboveTess`).
    static func stepsAside(_ place: Place, rect: CGRect, line: CGRect?, movesActionWord: Bool) -> Bool {
        guard let line, place != .tess, place != .page, !rect.isEmpty else { return false }
        if place == .actionWord {
            return movesActionWord
        }
        return rect.intersects(line.insetBy(dx: 0, dy: -gap))
    }

    let place: Place
    /// The place on the screen.
    let rect: CGRect

    func body(content: Content) -> some View {
        let foot = TessVoice.shared.foot
        let aside = Self.stepsAside(place, rect: rect, line: foot.line, movesActionWord: foot.movesActionWord)
        content
            .opacity(aside ? 0 : 1)
            .allowsHitTesting(!aside)
            .accessibilityHidden(aside)
            .tesseraAnimation(.easeOut(duration: 0.18), value: aside)
    }
}

/// One row of a page: it is there whole or not at all, so a list always ends on a whole row above Tess's words.
private struct EndsAboveTess: ViewModifier {
    @State private var isUnder = false

    func body(content: Content) -> some View {
        let limit = TessVoice.shared.foot.line.map { $0.minY - TessLineRoom.gap }
        content
            .opacity(isUnder ? 0 : 1)
            .allowsHitTesting(!isUnder)
            .accessibilityHidden(isUnder)
            .onGeometryChange(for: Bool.self) { proxy in
                limit.map { proxy.frame(in: .global).maxY > $0 + 0.5 } ?? false
            } action: { isUnder = $0 }
            .tesseraAnimation(.easeOut(duration: 0.18), value: isUnder)
    }
}

/// A note's words end on a whole line above Tess's.
private struct LinesEndAboveTess: ViewModifier {
    @State private var top: CGFloat = 0

    func body(content: Content) -> some View {
        let limit = TessVoice.shared.foot.line.map { $0.minY - TessLineRoom.gap }
        content
            .textRenderer(WholeLines(limit: limit.map { $0 - top } ?? .infinity))
            .onGeometryChange(for: CGFloat.self) { proxy in
                limit == nil ? 0 : proxy.frame(in: .global).minY
            } action: { top = $0 }
    }
}

/// Draws only the lines that are whole between the two marks.
struct WholeLines: TextRenderer {
    var from: CGFloat = -.infinity
    let limit: CGFloat
    /// The letters' own height, so the space under a line never counts as part of it.
    var letters: CGFloat = .infinity

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            let rect = line.typographicBounds.rect
            // Half a point is rounding, not a cut line.
            if rect.minY >= from - 0.5, rect.minY + min(rect.height, letters) <= limit + 0.5 {
                context.draw(line)
            }
        }
    }
}

extension View {
    /// For each row of a page in the shell.
    func endsAboveTess() -> some View {
        modifier(EndsAboveTess())
    }

    /// For running text on a page in the shell.
    func linesEndAboveTess() -> some View {
        modifier(LinesEndAboveTess())
    }
}
