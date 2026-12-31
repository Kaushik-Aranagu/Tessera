import SwiftUI

/// One flower's head, around its own origin: daisy, marigold, lavender, star or poppy, closed or open.
struct MeadowBloom {
    let kind: Int
    let open: Double
    /// 0 fresh, 1 thirsty.
    let pale: Double
    let dark: Bool
    /// The room's four stronger colors (sheet 443); nil keeps the flowers' own.
    var picture: [UInt32]?
    let faded: Color
    let leaf: Color

    private var base: Color {
        if let picture {
            return Color(hex: picture[kind % 5 % picture.count])
        }
        let colors: [UInt32] = dark ? [0xEE9ABB, 0xEBC56E, 0xB9A7EE, 0x92BFEA, 0xF2A88C]
            : [0xC2577F, 0xC08A1E, 0x6E58B0, 0x2F6FA8, 0xC4583A]
        return Color(hex: colors[kind % 5])
    }

    func draw(in context: inout GraphicsContext) {
        let main = base.mix(with: faded, by: min(max(pale, 0), 1) * 0.75)
        let light = main.mix(with: .white, by: dark ? 0.22 : 0.32)
        let deep = main.mix(with: .black, by: 0.25)
        if open < 0.12 {
            bud(in: &context, main: main, light: light)
            return
        }
        let radius = 6 + ((kind == 2 ? 12 : 21) - 6) * min(max(open, 0), 1.2)
        switch kind {
        case 0:
            petals(context, 8, radius * 1.12, 4.6, deep, 0.39)
            petals(context, 8, radius * 1.12, 4.3, main, 0)
            dot(context, radius * 0.3, Color(hex: dark ? 0xF2D27A : 0xE2B23C))
        case 1:
            petals(context, 13, radius, 2.7, main, 0)
            petals(context, 13, radius * 0.72, 2.3, light, 0.24)
            dot(context, radius * 0.3, deep)
        case 2:
            spike(context, main: main, light: light)
        case 3:
            petals(context, 5, radius * 1.05, 7.2, main, 0)
            petals(context, 5, radius * 0.6, 3.6, light, 0.63)
            dot(context, radius * 0.18, Color(hex: 0xF4E3A8))
        default:
            context.scaleBy(x: 1, y: 0.9)
            petals(context, 4, radius * 1.15, 10.5, deep, 0.78)
            petals(context, 4, radius * 1.05, 9.6, main, 0)
            dot(context, radius * 0.24, Color(hex: 0x2B2226))
        }
    }

    private func bud(in context: inout GraphicsContext, main: Color, light: Color) {
        context.scaleBy(x: 1.55, y: 1.55)
        context.fill(Path(ellipseIn: CGRect(x: -3.6, y: -12, width: 7.2, height: 14)), with: .color(main))
        context.fill(Path(ellipseIn: CGRect(x: -2.3, y: -10.6, width: 2.4, height: 9.2)), with: .color(light))
        var cup = Path()
        cup.move(to: CGPoint(x: -3.6, y: -2))
        cup.addQuadCurve(to: CGPoint(x: 3.6, y: -2), control: CGPoint(x: 0, y: 4))
        cup.addQuadCurve(to: CGPoint(x: -3.6, y: -2), control: CGPoint(x: 0, y: -1))
        context.fill(cup, with: .color(leaf))
    }

    private func petals(_ context: GraphicsContext, _ count: Int, _ length: Double, _ width: Double,
                        _ color: Color, _ offset: Double)
    {
        var one = Path()
        one.move(to: .zero)
        one.addCurve(to: CGPoint(x: 0, y: -length), control1: CGPoint(x: -width, y: -length * 0.45),
                     control2: CGPoint(x: -width * 0.8, y: -length))
        one.addCurve(to: .zero, control1: CGPoint(x: width * 0.8, y: -length),
                     control2: CGPoint(x: width, y: -length * 0.45))
        var all = Path()
        for index in 0 ..< count {
            all.addPath(one, transform: .init(rotationAngle: Double(index) / Double(count) * 2 * .pi + offset))
        }
        context.fill(all, with: .color(color))
    }

    private func spike(_ context: GraphicsContext, main: Color, light: Color) {
        for row in 0 ..< 9 {
            let size = Double(9 - row) / 9
            for side in [-1.0, 1.0] {
                var floret = context
                floret.translateBy(x: side * 3.4 * size, y: 6 - Double(row) * 4.4 * open)
                floret.rotate(by: .radians(side * 0.5))
                let wide = 3.4 * size + 0.8
                floret.fill(Path(ellipseIn: CGRect(x: -wide, y: -2.5, width: wide * 2, height: 5)),
                            with: .color(row % 2 == 1 ? main : light))
            }
        }
    }

    private func dot(_ context: GraphicsContext, _ radius: Double, _ color: Color) {
        context.fill(Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)),
                     with: .color(color))
    }
}
