import SwiftUI

extension PurseString {
    func draw(_ context: inout GraphicsContext, look: KeystoneLook) {
        PurseStringArt(string: self, look: look).draw(&context)
    }
}

/// The line's one pass: the shape under it (lived strong, to come faint), the line, today's grip, the words and the
/// one large figure. No axes and no ticks. Slot points: 354 x 182, the ground at 138.
@MainActor
struct PurseStringArt {
    let string: PurseString
    let look: KeystoneLook

    private static let ground = 138.0
    private static let rise = 112.0
    /// The big figure and its words hold the top right corner: from this share of the width, down to this height.
    private static let figureStarts = 0.48
    private static let figureEnds = 82.0

    private var facts: PurseLineFacts {
        string.facts
    }

    /// The most and the least the scale holds, from the untouched line, so pulling never rescales it.
    private var range: (low: Double, high: Double) {
        facts.scale(rise: Self.rise, underFigure: Self.ground - Self.figureEnds, from: Self.figureStarts)
    }

    private func y(_ value: Double) -> Double {
        let (low, high) = range
        return Self.ground - (value - low) / (high - low) * Self.rise
    }

    private func x(_ day: Double) -> Double {
        PurseString.x(day, in: facts)
    }

    private func point(_ day: Double) -> CGPoint {
        let span = Double(max(facts.last - facts.first, 1))
        let along = min(max((day - Double(facts.first) - 2) / max(span - 2, 1), 0), 1)
        let shake = string.wobble.value * sin(.pi * along) * cos(day * 0.9) * 1.2
        return CGPoint(x: x(day), y: y(string.value(at: day)) + shake)
    }

    func draw(_ context: inout GraphicsContext) {
        guard facts.hasLine else { return }
        let eased = 1 - pow(1 - string.arrival, 3)
        let first = Double(facts.first), last = Double(facts.last), today = Double(facts.today)
        let limit = first + (last - first) * eased
        let points = (0 ... 120).map { first + (last - first) * Double($0) / 120 }.filter { $0 <= limit }
        guard points.count > 1 else { return }
        let lived = points.filter { $0 <= today } + (limit >= today ? [today] : [])
        let ahead = (limit >= today ? [today] : []) + points.filter { $0 > today }
        mass(lived, strength: look.dark ? 0.7 : 0.62, in: context)
        mass(ahead, strength: look.dark ? 0.26 : 0.22, in: context)
        stroke(lived, width: 2.6, color: color, in: context)
        stroke(ahead, width: 2, color: color.opacity(0.75), in: context)
        if abs(string.pull.value) > 12 {
            var old = Path()
            old
                .addLines(stride(from: today, through: last, by: 0.25)
                    .map { CGPoint(x: x($0), y: y(facts.value(at: $0))) })
            context.stroke(old, with: .color(look.inkSecondary.opacity(0.4)), lineWidth: 1.2)
        }
        var words = context
        words.opacity = min(max((string.arrival - 0.45) / 0.4, 0), 1)
        labels(in: words)
        grip(in: context)
        figure(in: words)
        if let reading = string.reading {
            let at = point(Double(reading))
            var rule = Path()
            rule.move(to: CGPoint(x: at.x, y: at.y - 4))
            rule.addLine(to: CGPoint(x: at.x, y: Self.ground + 2))
            context.stroke(rule, with: .color(look.ink), lineWidth: 1.4)
        }
    }

    private var color: Color {
        look.picture(0, else: look.accent)
    }

    private func mass(_ days: [Double], strength: Double, in context: GraphicsContext) {
        guard days.count > 1, let start = days.first, let end = days.last else { return }
        var shape = Path()
        shape.move(to: CGPoint(x: x(start), y: Self.ground))
        for day in days {
            shape.addLine(to: point(day))
        }
        shape.addLine(to: CGPoint(x: x(end), y: Self.ground))
        shape.closeSubpath()
        let fade = Gradient(colors: [color.opacity(strength), color.opacity(strength * 0.12)])
        context.fill(shape, with: .linearGradient(fade, startPoint: CGPoint(x: 0, y: 10),
                                                  endPoint: CGPoint(x: 0, y: Self.ground + 2)))
    }

    private func stroke(_ days: [Double], width: Double, color: Color, in context: GraphicsContext) {
        guard days.count > 1 else { return }
        var path = Path()
        path.addLines(days.map(point))
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round,
                                                                     lineJoin: .round))
    }

    private func text(_ words: String, _ size: CGFloat, _ weight: Font.Weight, _ color: Color,
                      in context: GraphicsContext) -> GraphicsContext.ResolvedText
    {
        context.resolve(Text(words).font(.custom("Figtree", fixedSize: size * look.words)).fontWeight(weight)
            .foregroundStyle(color))
    }

    private func labels(in context: GraphicsContext) {
        let baseline = 158.0
        let today = x(Double(facts.today))
        let now = text("today", 13, .semibold, look.ink, in: context)
        let half = now.measure(in: CGSize(width: 200, height: 40)).width / 2
        let middle = min(max(today, half), PurseString.width - half)
        context.draw(now, at: CGPoint(x: middle, y: baseline), anchor: .center)
        // A date that would run into "today" stays out.
        if middle - half > 48 {
            context.draw(text(facts.date(facts.first), 13, .medium, look.inkSecondary, in: context),
                         at: CGPoint(x: 0, y: baseline), anchor: .leading)
        }
        if middle + half < PurseString.width - 48, facts.last != facts.today {
            context.draw(text(facts.date(facts.last), 13, .medium, look.inkSecondary, in: context),
                         at: CGPoint(x: PurseString.width, y: baseline), anchor: .trailing)
        }
        if let bill = facts.next {
            let at = point(Double(bill.day))
            let word = text(bill.name, 13, .medium, look.inkSecondary, in: context)
            let wide = word.measure(in: CGSize(width: 140, height: 40)).width
            let left = PurseString.wordStart(at: at.x, wide: wide, today: today)
            // Under the big figure's corner the word goes below the line.
            let above = at.y - 12
            context.draw(word, at: CGPoint(x: left, y: left + wide > 210 && above < 86 ? at.y + 14 : above),
                         anchor: .leading)
        }
    }

    private func grip(in context: GraphicsContext) {
        let at = point(Double(facts.today))
        var tick = Path()
        tick.move(to: CGPoint(x: at.x, y: at.y - 11 - abs(string.pull.value) * 0.01))
        tick.addLine(to: CGPoint(x: at.x, y: at.y + 11))
        context.stroke(tick, with: .color(look.ink), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
    }

    private func figure(in context: GraphicsContext) {
        let said = string.said
        let short = said.value.rounded() < 0
        let color = short ? look.second(else: Color(hex: look.dark ? 0xA7BCD6 : 0x34506F)) : look.ink
        let big = context.resolve(Text(PurseString.figure(said.value))
            .font(.custom("Outfit", fixedSize: 58)).fontWeight(.thin).foregroundStyle(color))
        let wide = big.measure(in: CGSize(width: 400, height: 90)).width
        context.draw(big, at: CGPoint(x: PurseString.width, y: 28), anchor: .trailing)
        context.draw(text(short ? "short by about" : "about", 15, .regular, look.inkSecondary, in: context),
                     at: CGPoint(x: PurseString.width - wide - 6, y: 42), anchor: .trailing)
        context.draw(text(said.words, 15, .regular, look.inkSecondary, in: context),
                     at: CGPoint(x: PurseString.width, y: 68), anchor: .trailing)
    }
}
