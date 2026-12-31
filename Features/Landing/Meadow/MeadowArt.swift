import SwiftUI

extension Meadow {
    func draw(_ context: inout GraphicsContext, look: KeystoneLook) {
        MeadowArt(meadow: self, look: look).draw(&context)
    }
}

/// The meadow's one pass: back grass in two fills, the flowers, front grass in two fills, the ground melting into
/// the page, the names and the moth.
@MainActor
struct MeadowArt {
    let meadow: Meadow
    let look: KeystoneLook

    private var greens: [Color] {
        let values: [UInt32] = look.dark ? [0x2C5A3C, 0x3F7A50, 0x5C9A66, 0x8DBE80]
            : [0x2F5B3A, 0x43754A, 0x5F8F58, 0x86A968]
        return values.map { Color(hex: $0) }
    }

    func draw(_ context: inout GraphicsContext) {
        let grass = blades()
        context.fill(grass[0], with: .color(greens[0]))
        context.fill(grass[1], with: .color(greens[1]))
        for (index, flower) in meadow.facts.flowers.enumerated() {
            stem(flower, at: index, in: context)
        }
        context.fill(grass[2], with: .color(greens[2]))
        context.fill(grass[3], with: .color(greens[3]))
        rain(in: context)
        ground(in: context)
        names(in: context)
        moth(in: context)
    }

    private func wind(_ x: Double, _ time: Double) -> Double {
        meadow
            .still ? 0.05 : 0.13 * sin(time * 0.8 + (x + 24) * 0.016) + 0.07 * sin(time * 1.9 + (x + 24) * 0.041) + 0.05
    }

    /// Overshoots a little on the way up, as it grows in.
    private func spring(_ value: Double) -> Double {
        let held = min(max(value, 0), 1) - 1
        return 1 + 2.2 * held * held * held + 1.2 * held * held
    }

    private func blades() -> [Path] {
        var paths = [Path(), Path(), Path(), Path()]
        for blade in meadow.blades {
            let grow = spring((meadow.age - 0.05 - blade.x / 402 * 0.35 - blade.phase * 0.03) / 0.8)
            let height = blade.height * grow
            guard height >= 1 else { continue }
            let angle = blade.bend + wind(blade.x, meadow.time + blade.phase * 0.12)
            let tip = CGPoint(x: blade.x + sin(angle) * height, y: blade.root - cos(angle) * height)
            let middle = CGPoint(x: blade.x + sin(angle * 0.35) * height * 0.55, y: blade.root - height * 0.55)
            paths[blade.green].move(to: CGPoint(x: blade.x - blade.half, y: blade.root))
            paths[blade.green].addQuadCurve(to: tip, control: CGPoint(x: middle.x - blade.half * 0.7, y: middle.y))
            paths[blade.green].addQuadCurve(to: CGPoint(x: blade.x + blade.half, y: blade.root),
                                            control: CGPoint(x: middle.x + blade.half * 0.7, y: middle.y))
            paths[blade.green].closeSubpath()
        }
        return paths
    }

    private func stem(_ flower: MeadowFlower, at index: Int, in context: GraphicsContext) {
        guard let plant = meadow.plants[flower.id] else { return }
        let x = Meadow.x(index, of: meadow.facts.flowers.count)
        let height = flower.height * spring((meadow.age - 0.35 - Double(index) * 0.09) / 0.8)
        guard height >= 2 else { return }
        let droop = plant.droop.value
        let base = Meadow.ground
        let angle = plant.sway.value + wind(x, meadow.time) * 0.8 + droop * 0.35
        let head = CGPoint(x: x + sin(angle) * height, y: base - cos(angle) * height + droop * 9)
        let bend = CGPoint(x: x + sin(angle * 0.3) * height * 0.5, y: base - height * (0.62 + droop * 0.2))
        var path = Path()
        path.move(to: CGPoint(x: x, y: base))
        path.addQuadCurve(to: head, control: bend)
        let green = droop > 0.4 ? greens[2].mix(with: look.inkSecondary, by: 0.6) : greens[1]
        context.stroke(path, with: .color(green), style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
        var leaf = context
        leaf.translateBy(x: (x + bend.x) / 2 + 6, y: base - height * 0.36)
        leaf.rotate(by: .radians(-0.6 + angle))
        leaf.fill(Path(ellipseIn: CGRect(x: -8, y: -2.6, width: 16, height: 5.2)), with: .color(green))
        var bloom = context
        bloom.translateBy(x: head.x, y: head.y)
        bloom.rotate(by: .radians(angle * 1.1 + droop * 1.5))
        MeadowBloom(kind: flower.kind, open: plant.open.value, pale: droop, dark: look.dark,
                    picture: look.room?.picture,
                    faded: look.inkSecondary, leaf: greens[1]).draw(in: &bloom)
    }

    private func rain(in context: GraphicsContext) {
        var drops = Path()
        for drop in meadow.drops where drop.y > -30 {
            drops.addEllipse(in: CGRect(x: drop.x - 1.2, y: drop.y - 4.2, width: 2.4, height: 8.4))
        }
        context.fill(drops, with: .color(Color(hex: look.dark ? 0xA9CCF2 : 0x5B8FC0)))
    }

    private func ground(in context: GraphicsContext) {
        // The grass is let through at its foot, so it melts into whatever page it stands on.
        var context = context
        context.blendMode = .destinationOut
        let fade = Gradient(colors: [.black.opacity(0), .black])
        context.fill(Path(CGRect(x: -24, y: 144, width: 402, height: 24)),
                     with: .linearGradient(fade, startPoint: CGPoint(x: 0, y: 144), endPoint: CGPoint(x: 0, y: 167)))
        context.fill(Path(CGRect(x: -24, y: 166, width: 402, height: 24)), with: .color(.black))
    }

    private func names(in context: GraphicsContext) {
        let count = meadow.facts.flowers.count
        let room = 362 / Double(max(count, 1)) - 4
        for (index, flower) in meadow.facts.flowers.enumerated() {
            let touched = flower.id == meadow.selected
            let color = flower.bloom == .thirsty ? look.second(else: WatchRoomContent.wine) : touched ? look
                .accent : look.inkSecondary
            var page = context
            page.opacity = min(max((meadow.age - 0.3 - Double(index) * 0.06) / 0.4, 0), 1)
            let resolved = fitted(flower.name, room: room, weight: touched ? .bold : .medium, color: color, in: page)
            page.draw(resolved, at: CGPoint(x: Meadow.x(index, of: count), y: 172), anchor: .center)
        }
    }

    /// Whole at 14 points, else smaller, else its first word, so five names never run into each other.
    private func fitted(_ name: String, room: Double, weight: Font.Weight, color: Color,
                        in context: GraphicsContext) -> GraphicsContext.ResolvedText
    {
        let first = name.split(separator: " ").first.map(String.init) ?? name
        var last: GraphicsContext.ResolvedText?
        for (words, size) in [(name, 14.0), (name, 12.0), (first, 14.0), (first, 11.0)] {
            let text = context.resolve(Text(words).font(.custom("Figtree", fixedSize: size * look.words))
                .fontWeight(weight).foregroundStyle(color))
            if text.measure(in: CGSize(width: 1000, height: 40)).width <= room {
                return text
            }
            last = text
        }
        return last ?? context.resolve(Text(first))
    }

    private func moth(in context: GraphicsContext) {
        guard !meadow.facts.flowers.isEmpty else { return }
        let flying = abs(meadow.mothX.speed) + abs(meadow.mothY.speed) > 5
        let flap = flying ? abs(sin(meadow.time * 22)) : meadow.still ? 0.8 : 0.62 + 0.3 * sin(meadow.time * 1.6)
        var page = context
        page.opacity = min(max((meadow.age - 0.5) / 0.4, 0), 1)
        page.translateBy(x: meadow.mothX.value,
                         y: meadow.mothY.value + (meadow.still ? 0 : sin(meadow.time * 3) * (flap > 0.9 ? 2 : 0.6)))
        page.rotate(by: .radians(-0.25))
        page.scaleBy(x: 1.35, y: 1.35)
        for side in [-1.0, 1.0] {
            var wing = page
            wing.scaleBy(x: side * (0.25 + 0.75 * flap), y: 1)
            var upper = Path()
            upper.move(to: .zero)
            upper.addCurve(to: CGPoint(x: 11, y: -3), control1: CGPoint(x: 3, y: -10), control2: CGPoint(x: 13, y: -11))
            upper.addCurve(to: .zero, control1: CGPoint(x: 10, y: 1), control2: CGPoint(x: 4, y: 2))
            wing.fill(upper, with: .color(look.accent))
            var lower = Path()
            lower.move(to: .zero)
            lower.addCurve(to: CGPoint(x: 7, y: 7), control1: CGPoint(x: 4, y: 1), control2: CGPoint(x: 9, y: 3))
            lower.addCurve(to: .zero, control1: CGPoint(x: 4, y: 8), control2: CGPoint(x: 1, y: 5))
            wing.fill(lower, with: .color(look.accent.mix(with: .white, by: 0.35)))
        }
        page.fill(Path(CGRect(x: -0.8, y: -4, width: 1.6, height: 8)), with: .color(look.ink))
    }
}
