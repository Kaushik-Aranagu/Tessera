import SwiftUI

extension EnvironmentValues {
    /// How far under the clock a word of the app's own stands over the page ("Settings", 44 pt); 0 where there is none.
    @Entry var topWordHeight: CGFloat = 0
}

/// Words that scroll up fade out before they reach the clock and "Settings", so nothing ever runs through them and
/// nothing has to lie behind them. At the top of the page all of it is there, the back word too: the fade comes with
/// the first points of scrolling. Goes on the page's scroll view, never on its background.
private struct FadesAtTop: ViewModifier {
    /// How far the words fade, and how far he scrolls until the fade is whole.
    static let fade: CGFloat = 24
    static let comesOver: CGFloat = 24

    @Environment(\.topWordHeight) private var word
    /// 0 at the top of the page, 1 once it has scrolled.
    @State private var gone = 0.0

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Double.self) { scroll in
                let scrolled = scroll.contentOffset.y + scroll.contentInsets.top
                // In steps of a tenth, so a long scroll draws nothing again.
                let part: CGFloat = min(max(scrolled / Self.comesOver, 0), 1)
                return Double((part * 10).rounded() / 10)
            } action: { _, now in
                gone = now
            }
            .mask {
                GeometryReader { proxy in
                    VStack(spacing: 0) {
                        Color.black.opacity(1 - gone)
                            .frame(height: proxy.safeAreaInsets.top + word)
                        LinearGradient(colors: [.black.opacity(1 - gone), .black], startPoint: .top, endPoint: .bottom)
                            .frame(height: Self.fade)
                        Color.black
                    }
                    .ignoresSafeArea()
                }
            }
    }
}

extension View {
    func fadesAtTop() -> some View {
        modifier(FadesAtTop())
    }
}
