import SwiftUI

/// One drawing of the Lookout's glass: the rain behind it, the beads on it, then the words and the night's line.
@MainActor
struct LookoutGlassArt {
    let glass: LookoutGlass
    let look: KeystoneLook

    static let width = 354.0
    /// How far the rain and the beads run past the slot.
    static let reach = 24.0
    /// The coldest hour's place, and how far above it the warmest may stand.
    static let coldest = 126.0
    static let rise = 32.0
    static let hanging = 26.0
    static let labels = 164.0

    private var night: LookoutNight {
        glass.night
    }

    func draw(_ context: inout GraphicsContext) {
        guard !night.points.isEmpty else { return }
        let shown = LookoutNight.smooth(glass.arrival / 0.7)
        context.opacity = shown
        drawRain(context)
        drawBeads(&context, shown: shown)
        drawLine(context)
        drawWords(&context)
    }

    // MARK: Weather

    /// Falling rain, all of it one path.
    private func drawRain(_ context: GraphicsContext) {
        guard let seconds = glass.falling else { return }
        let rain = night.rain(at: glass.hour.value)
        guard rain > 0.02 else { return }
        var streaks = Path()
        for drop in 0 ..< Int(90 * rain) {
            let speed = LookoutBead.noise(drop * 3 + 9)
            let x = LookoutBead.noise(drop * 5 + 2) * (Self.width + 2 * Self.reach) - Self.reach
            let y = (seconds * (300 + speed * 160) + speed * 900 + Double(drop) * 37)
                .truncatingRemainder(dividingBy: 196) - 12
            streaks.move(to: CGPoint(x: x, y: y))
            streaks.addLine(to: CGPoint(x: x - 2, y: y + 11))
        }
        context.stroke(streaks, with: .color(.white.opacity(0.2)), lineWidth: 1)
    }

    private func drawBeads(_ context: inout GraphicsContext, shown: Double) {
        guard glass.beads.contains(where: { $0.size > 0.03 }) else { return }
        let images = LookoutBeadImages.all.map { context.resolve($0) }
        for bead in glass.beads where bead.size > 0.03 {
            let side = 2 * (LookoutBead.radii[bead.image] + LookoutBeadImages.margin) * bead.size
            context.draw(images[bead.image],
                         in: CGRect(x: bead.x - side / 2, y: bead.y - side / 2, width: side, height: side))
        }
        context.opacity = shown
    }

    // MARK: The line

    func x(_ offset: Double) -> Double {
        offset / max(night.span, 1) * Self.width
    }

    func y(_ offset: Double) -> Double {
        let range = night.range
        let height = min(Double(range.upperBound - range.lowerBound) * 2.4, Self.rise)
        let part = (night.temperature(at: offset) - Double(range.lowerBound))
            / Double(max(range.upperBound - range.lowerBound, 1))
        return Self.coldest - part * height
    }

    private func drawLine(_ context: GraphicsContext) {
        guard night.span > 0 else { return }
        let drawn = night.span * LookoutNight.smooth((glass.arrival - 0.15) / 0.85)
        var line = Path()
        line.move(to: CGPoint(x: 0, y: y(0)))
        for at in stride(from: 0.2, to: drawn, by: 0.2) {
            line.addLine(to: CGPoint(x: x(at), y: y(at)))
        }
        line.addLine(to: CGPoint(x: x(drawn), y: y(drawn)))
        if night.hasFall {
            var hanging = Path()
            for (place, left) in stride(from: 2.0, to: x(drawn), by: 3).enumerated() {
                let at = left / Self.width * night.span
                let amount = night.fall(at: at)
                guard amount > 0.04 else { continue }
                let length = amount * Self.hanging * (0.72 + 0.28 * LookoutBead.noise(place + 40))
                hanging.move(to: CGPoint(x: left, y: y(at) + 5))
                hanging.addLine(to: CGPoint(x: left, y: y(at) + 5 + length))
            }
            context.stroke(hanging, with: .color(look.ink.opacity(0.45)), lineWidth: 1)
        }
        context.stroke(line, with: .color(look.ink), lineWidth: 2)
        let here = glass.hour.value
        guard here <= drawn else { return }
        var mark = Path()
        mark.move(to: CGPoint(x: x(here), y: y(here) - 13))
        mark.addLine(to: CGPoint(x: x(here), y: y(here) + 13))
        context.stroke(mark, with: .color(look.accent), lineWidth: 3)
    }

    // MARK: Words

    private func drawWords(_ context: inout GraphicsContext) {
        guard look.hasWords else { return }
        let here = glass.hour.value
        let index = night.nearest(to: here)
        let degrees = context.resolve(Text("\(Int(night.temperature(at: here).rounded()))")
            .font(Theme.numeral(96)).foregroundStyle(look.ink))
        let size = degrees.measure(in: Self.open)
        let base = 80 - degrees.firstBaseline(in: Self.open)
        context.draw(degrees, at: CGPoint(x: -4, y: base), anchor: .topLeading)
        let sign = context.resolve(Text("°").font(Theme.numeral(50)).foregroundStyle(look.ink))
        context.draw(sign, at: CGPoint(x: size.width - 2, y: 52 - sign.firstBaseline(in: Self.open)),
                     anchor: .topLeading)
        let room = Self.width - size.width - 40
        let forms = night.words(index).map {
            context.resolve(Text($0).font(Self.face(26).weight(.bold)).foregroundStyle(look.ink))
        }
        if let word = forms.first(where: { $0.measure(in: Self.open).width <= room }) ?? forms.last {
            draw(word, in: context, right: Self.width, base: 42)
        }
        draw(context.resolve(Text(night.when(index, calendar: glass.calendar)).font(Self.face(15 * look.words))
                .foregroundStyle(look.ink.opacity(0.88))), in: context, right: Self.width, base: 66)
        drawMarks(context)
    }

    private func drawMarks(_ context: GraphicsContext) {
        func label(_ word: String) -> GraphicsContext.ResolvedText {
            context.resolve(Text(word).font(Self.face(13 * look.words)).foregroundStyle(look.ink.opacity(0.88)))
        }
        let now = label("now")
        context.draw(now, at: CGPoint(x: 0, y: Self.labels), anchor: .topLeading)
        var end = now.measure(in: Self.open).width + 14
        for mark in night.marks(calendar: glass.calendar) {
            let word = label(mark.word)
            let width = word.measure(in: Self.open).width
            let left = min(x(mark.offset) - width / 2, Self.width - width)
            guard left >= end else { continue }
            context.draw(word, at: CGPoint(x: left, y: Self.labels), anchor: .topLeading)
            end = left + width + 14
        }
    }

    private func draw(_ word: GraphicsContext.ResolvedText, in context: GraphicsContext, right: Double, base: Double) {
        context.draw(word, at: CGPoint(x: right - word.measure(in: Self.open).width,
                                       y: base - word.firstBaseline(in: Self.open)), anchor: .topLeading)
    }

    private static let open = CGSize(width: 400, height: 200)

    private static func face(_ size: CGFloat) -> Font {
        .custom("Figtree", fixedSize: size)
    }
}
