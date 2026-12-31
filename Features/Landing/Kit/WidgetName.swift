import CoreGraphics

/// How the widget's name is set (sheet 414): whole, on one line or on two balanced ones, in the largest size that takes
/// it. A name is never cut. One that fits no size gives way to the shorter true name the room wrote ("Tacos").
struct WidgetName: Equatable {
    var lines: [String]
    var size: CGFloat

    static let sizes: [CGFloat] = [36, 34, 32, 30, 28]

    static func set(_ name: String, short: String? = nil, width: CGFloat,
                    measure: (String, CGFloat) -> CGFloat) -> WidgetName
    {
        for text in [name, short].compactMap(\.self) where !text.isEmpty {
            for size in sizes {
                if measure(text, size) <= width {
                    return WidgetName(lines: [text], size: size)
                }
                let two = balanced(text) { measure($0, size) }
                if two.count == 2, two.allSatisfy({ measure($0, size) <= width }) {
                    return WidgetName(lines: two, size: size)
                }
            }
        }
        // Nothing fits, one very long word say: the view draws it smaller, still whole.
        let least = sizes[sizes.count - 1]
        return WidgetName(lines: balanced(short ?? name) { measure($0, least) }, size: least)
    }

    /// Two lines as even as they can be. A number keeps the word after it ("7 pm").
    static func balanced(_ text: String, measure: (String) -> CGFloat) -> [String] {
        let words = FitLine.tokens(text)
        guard words.count > 1 else { return [text] }
        let pairs = (1 ..< words.count).map { cut in
            [words[..<cut].joined(separator: " "), words[cut...].joined(separator: " ")]
        }
        func widest(_ pair: [String]) -> CGFloat {
            pair.map(measure).max() ?? 0
        }
        return pairs.min { widest($0) < widest($1) } ?? [text]
    }
}
