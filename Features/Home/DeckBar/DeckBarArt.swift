import SwiftUI
import TesseraCore

/// How the Deck's centerpiece is drawn (sheet 407): steel, plates and words on the bare page, in one pass. No blur, no
/// shadow, no frame. Points are in the slot; the bar runs 24 pt past it on both sides, where the view fades it out.
@MainActor
struct DeckBarArt {
    let bar: DeckBar
    let look: KeystoneLook

    /// The middle of the slot, and the line the bar lies on.
    static let middle: CGFloat = 177
    static let line: CGFloat = 92
    /// How far the bar runs past the slot.
    static let reach: CGFloat = 24
    /// The collar, from the middle: the first plate sits against it.
    static let collar: CGFloat = 96

    // MARK: Colors

    private struct Steel {
        let body: Color, light: Color, dark: Color
    }

    private var steel: Steel {
        look.dark
            ? Steel(body: Color(hex: 0x6F7378), light: Color(hex: 0xC9CCD0), dark: Color(hex: 0x4A4D52))
            : Steel(body: Color(hex: 0x8F9297), light: Color(hex: 0xD9DBDD), dark: Color(hex: 0x6E7177))
    }

    private var gold: Color {
        look.picture(1, else: Color(hex: look.dark ? 0xD9C27A : 0x7E6A1E))
    }

    private var green: Color {
        look.picture(2, else: Color(hex: look.dark ? 0x8FC9A0 : 0x25803D))
    }

    struct Shape: Equatable {
        var height: CGFloat
        var width: CGFloat
    }

    /// Height by width, biggest plate first. The same seven steps serve pounds (six) and kilograms (seven).
    static func shape(_ size: Double, pounds: Bool) -> Shape {
        let table: [(Double, CGFloat, CGFloat)] = pounds
            ? [(45, 154, 20), (35, 136, 17), (25, 112, 14), (10, 82, 10), (5, 60, 8), (0, 46, 6)]
            : [(25, 154, 20), (20, 144, 18), (15, 128, 15), (10, 106, 12), (5, 78, 9), (2.5, 58, 7), (0, 46, 5)]
        let row = table.first { size >= $0.0 } ?? table[table.count - 1]
        return Shape(height: row.1, width: row.2)
    }

    private func color(_ size: Double, pounds: Bool) -> Color {
        let order = pounds ? [45.0, 35, 25, 10, 5] : [25.0, 20, 15, 10, 5]
        switch order.firstIndex(where: { size >= $0 }) {
        case 0: return look.picture(0, else: look.accent)
        case 1: return gold
        case 2: return green
        case 3: return Color(hex: look.dark ? 0xA8A297 : 0x6B6761)
        case 4: return Color(hex: look.dark ? 0xC9C2B5 : 0x8D8880)
        default: return Color(hex: look.dark ? 0xE0D9CC : 0xA9A39A)
        }
    }

    // MARK: Drawing

    func draw(_ context: inout GraphicsContext) {
        var page = context
        let left = 1 - Self.eased(bar.arrival)
        page.translateBy(x: bar.slide.value - left * 420, y: 0)
        page.opacity = min(bar.arrival * 3, 1)
        let ends = Self.middle + look.reach + 14
        guard let lift = bar.lift else {
            rod(in: page, sag: bar.bend.value, half: ends)
            guard look.hasWords else { return }
            words(in: page, name: bar.facts.title, under: bar.facts.detail, middle: Self.line)
            return
        }
        let sag = sag(lift.kind)
        switch lift.kind {
        case .bar:
            // Past the collar the sleeve takes over.
            rod(in: page, sag: sag, half: Self.collar + 6)
            for side in [-1.0, 1.0] {
                sleeve(in: page, side: side, sag: sag, pounds: lift.unit == .pounds)
            }
        case .dumbbell: dumbbell(in: page)
        case .stack: stacks(in: page)
        case .body: rod(in: page, sag: sag, half: ends)
        }
        guard look.hasWords else {
            bar.unit.spot = nil
            return
        }
        let middle = height(at: Self.middle, sag: sag)
        numeral(in: page, lift: lift, baseline: middle - 20)
        let under = DeckBarWords.under(lift, weight: bar.weight(of: lift), load: bar.load(of: lift),
                                       shown: lift.read(in: bar.shown))
        words(in: page, name: lift.name, under: under, middle: middle)
    }

    static func eased(_ part: Double) -> Double {
        1 - pow(1 - min(max(part, 0), 1), 3)
    }

    /// The bend under the load, and the wobble of the last change.
    private func sag(_ kind: DeckBarLift.Kind) -> CGFloat {
        guard kind == .bar else { return bar.bend.value }
        let heft = bar.heft
        return heft * heft * 16 + heft * 5 + bar.bend.value
    }

    private func height(at x: CGFloat, sag: CGFloat) -> CGFloat {
        Self.line + sag * pow(abs(x - Self.middle) / Self.middle, 2.1) - sag * 0.22
    }

    /// The bar itself, `half` its length each way from the middle.
    private func rod(in context: GraphicsContext, sag: CGFloat, half: CGFloat) {
        func path(_ down: CGFloat) -> Path {
            Path { path in
                let from = Self.middle - half
                path.move(to: CGPoint(x: from, y: height(at: from, sag: sag) + down))
                for x in stride(from: from + half / 28, through: Self.middle + half + 0.1, by: half / 28) {
                    path.addLine(to: CGPoint(x: x, y: height(at: x, sag: sag) + down))
                }
            }
        }
        context.stroke(path(0), with: .color(steel.body), lineWidth: 7)
        context.stroke(path(-1.6), with: .color(steel.light), lineWidth: 2)
        context.stroke(path(3), with: .color(steel.dark), lineWidth: 1.2)
        // The grip, two short bands.
        let grip = Path { path in
            for side in [-1.0, 1.0] {
                for notch in 0 ..< 13 {
                    let x = Self.middle + side * (34 + CGFloat(notch) * 3.4)
                    let y = height(at: x, sag: sag)
                    path.move(to: CGPoint(x: x - 1.4, y: y - 3))
                    path.addLine(to: CGPoint(x: x + 1.4, y: y + 3))
                }
            }
        }
        context.stroke(grip, with: .color(steel.dark), lineWidth: 0.7)
    }

    /// One end of the bar: the collar, the sleeve and its plates, tilted with the bend.
    private func sleeve(in page: GraphicsContext, side: CGFloat, sag: CGFloat, pounds: Bool) {
        let x = Self.middle + side * Self.collar
        var context = page
        context.translateBy(x: x, y: height(at: x, sag: sag))
        context.rotate(by: .radians(side * sag * 0.0052))
        // The sleeve always runs off the edge.
        let length = max(130, Self.middle + look.reach - Self.collar + 14)
        func fill(_ rect: CGRect, _ color: Color) {
            context.fill(Path(rect), with: .color(color))
        }
        fill(CGRect(x: side > 0 ? 0 : -length, y: -5.5, width: length, height: 11), steel.body)
        fill(CGRect(x: side > 0 ? 0 : -length, y: -3.6, width: length, height: 2), steel.light)
        fill(CGRect(x: side > 0 ? -5 : -3, y: -11, width: 8, height: 22), steel.body)
        fill(CGRect(x: side > 0 ? -5 : -3, y: -11, width: 2, height: 22), steel.light)
        var next: CGFloat = 4
        for plate in bar.plates {
            let shape = Self.shape(plate.size, pounds: pounds)
            let away = plate.slide.value
            let seen = plate.isGone ? 1 - away / 120 : 1.6 - away / 130
            let from = next + (plate.isGone ? away : max(away, -1.5))
            if !plate.isGone {
                next += shape.width + 1.6
            }
            guard seen > 0 else { continue }
            var one = context
            one.opacity = context.opacity * min(seen, 1)
            self.plate(in: one, shape: shape, x: side > 0 ? from : -from - shape.width,
                       color: color(plate.size, pounds: pounds))
        }
    }

    private func plate(in context: GraphicsContext, shape: Shape, x: CGFloat, color: Color) {
        let width = shape.width, height = shape.height
        context.fill(Path(roundedRect: CGRect(x: x, y: -height / 2, width: width, height: height),
                          cornerRadius: min(5, width * 0.32)), with: .color(color))
        let light = GraphicsContext.Shading.color(.white.opacity(0.3))
        let dark = GraphicsContext.Shading.color(.black.opacity(0.28))
        context.fill(Path(CGRect(x: x + width * 0.2, y: 4 - height / 2, width: max(1, width * 0.13),
                                 height: height - 8)), with: light)
        context.fill(Path(CGRect(x: x + width * 0.72, y: 4 - height / 2, width: width * 0.16, height: height - 8)),
                     with: dark)
        // The hub, where the sleeve goes through.
        context.fill(Path(CGRect(x: x + 1, y: -9, width: width - 2, height: 1.2)), with: dark)
        context.fill(Path(CGRect(x: x + 1, y: 8, width: width - 2, height: 1.2)), with: dark)
    }

    /// A dumbbell seen from the side: its two heads grow with the weight.
    private func dumbbell(in page: GraphicsContext) {
        let heft = bar.heft
        var context = page
        context.translateBy(x: Self.middle, y: Self.line + bar.bend.value)
        context.rotate(by: .radians(bar.bend.value * 0.004))
        context.fill(Path(CGRect(x: -106, y: -5, width: 212, height: 10)), with: .color(steel.body))
        context.fill(Path(CGRect(x: -106, y: -3.4, width: 212, height: 2)), with: .color(steel.light))
        let outer = Shape(height: 40 + 74 * heft, width: 14 + 14 * heft)
        let inner = Shape(height: 52 + 86 * heft, width: 16 + 18 * heft)
        for side in [-1.0, 1.0] {
            let near: CGFloat = 104, far = near + inner.width + 1.2
            plate(in: context, shape: inner, x: side > 0 ? near : -near - inner.width,
                  color: look.picture(0, else: look.accent))
            plate(in: context, shape: outer, x: side > 0 ? far : -far - outer.width,
                  color: look.picture(0, else: look.accent))
        }
    }

    private static let slabs = 13

    /// A machine's stack on each side: the weights the pin has taken hang clear of the rest.
    private func stacks(in page: GraphicsContext) {
        let taken = min(max(Int((bar.heft * Double(Self.slabs)).rounded(.up)), 1), Self.slabs)
        let pitch: CGFloat = 10.4, width: CGFloat = 62, top: CGFloat = 22
        let lifted = max(0, 9 + bar.bend.value)
        for side in [-1.0, 1.0] {
            let x = Self.middle + side * 138 - width / 2
            let middle = x + width / 2
            page.fill(Path(CGRect(x: middle - 1, y: 0, width: 2, height: top - lifted + 6)), with: .color(steel.body))
            for slab in 0 ..< Self.slabs {
                let hangs = slab < taken
                let y = top + CGFloat(slab) * pitch + (hangs ? -lifted + 9 : 9)
                let rect = CGRect(x: x, y: y, width: width, height: pitch - 2)
                page.fill(
                    Path(roundedRect: rect, cornerRadius: 1.6),
                    with: .color(hangs ? look.picture(0, else: look.accent) : steel.body)
                )
                page.fill(Path(CGRect(x: x + 2, y: y + 1.2, width: width - 4, height: 1.2)),
                          with: .color(.white.opacity(0.28)))
                if slab == taken - 1 {
                    let pin = CGRect(x: side > 0 ? x - 12 : x + width - 4, y: y + 2.6, width: 16, height: 3)
                    page.fill(Path(roundedRect: pin, cornerRadius: 1.5), with: .color(gold))
                }
            }
        }
    }

    // MARK: Words

    /// The weight, with its unit beside it. It counts through the weights on its way and never shows one that isn't
    /// there.
    private func numeral(in page: GraphicsContext, lift: DeckBarLift, baseline: CGFloat) {
        let target = bar.weight(of: lift)
        let weight = lift.kind == .body || lift.loads.isEmpty || abs(bar.number.value - target) < 1
            ? target : lift.loads[lift.index(nearest: bar.number.value)].weight
        let shown = lift.read(in: bar.shown)
        // Turning the unit, the number rolls through whole ones to the other unit's.
        let text = lift.canTurn && bar.unit.isRolling
            ? DeckBarWords.number((weight * (1 + (MassUnit.poundsPerKilogram - 1) * bar.unit.part.value)).rounded())
            : DeckBarWords.number(DeckBarWords.value(weight, unit: lift.unit, shown: shown))
        let unit = lift.kind == .body ? (lift.reps == 1 ? "rep" : "reps") : shown.symbol
        let small = page.resolve(Text(unit).font(.custom("Figtree", fixedSize: 22))
            .foregroundStyle(look.inkSecondary))
        let open = CGSize(width: 1000, height: 200)
        let unitWidth = small.measure(in: open).width
        func big(_ size: CGFloat) -> GraphicsContext.ResolvedText {
            page.resolve(Text(text).font(Theme.numeral(size)).foregroundStyle(look.ink))
        }
        var number = big(74)
        var width = number.measure(in: open).width
        // Wide ones ("182.5") draw smaller, so they never reach the plates.
        let room: CGFloat = 176 - unitWidth - 4
        if width > room {
            number = big((74 * room / width).rounded(.down))
            width = number.measure(in: open).width
        }
        let left = Self.middle - (width + 4 + unitWidth) / 2
        page.draw(number, at: CGPoint(x: left, y: baseline - number.firstBaseline(in: open)), anchor: .topLeading)
        guard lift.canTurn else {
            bar.unit.spot = nil
            page.draw(small, at: CGPoint(x: left + width + 4, y: baseline - small.firstBaseline(in: open)),
                      anchor: .topLeading)
            return
        }
        // The unit is his to swipe: it goes with the finger, fades on the way out and comes back as the other one.
        bar.unit.spot = CGPoint(x: left + width + 4, y: baseline)
        var turning = page
        turning.opacity = page.opacity * bar.unit.seen
        turning.draw(small, at: CGPoint(x: left + width + 4 + bar.unit.slide.value * 0.6,
                                        y: baseline - small.firstBaseline(in: open)), anchor: .topLeading)
    }

    private func words(in page: GraphicsContext, name: String, under: String, middle: CGFloat) {
        let open = CGSize(width: 1000, height: 200)
        // Between the plates; a long name draws smaller before it would touch them.
        let room: CGFloat = bar.lift == nil ? 320 : 178
        func line(_ text: String, size: CGFloat, weight: Font.Weight, color: Color, baseline: CGFloat) {
            guard !text.isEmpty else { return }
            func made(_ size: CGFloat) -> GraphicsContext.ResolvedText {
                page.resolve(Text(text).font(.custom("Figtree", fixedSize: size).weight(weight))
                    .foregroundStyle(color))
            }
            var resolved = made(size)
            var width = resolved.measure(in: open).width
            if width > room {
                resolved = made(max(size * room / width, 12))
                width = resolved.measure(in: open).width
            }
            page.draw(resolved, at: CGPoint(x: Self.middle - width / 2,
                                            y: baseline - resolved.firstBaseline(in: open)), anchor: .topLeading)
        }
        line(name, size: 21 * look.words, weight: .bold, color: look.accent, baseline: middle + 38)
        line(under, size: 14 * look.words, weight: .regular, color: look.inkSecondary,
             baseline: middle + 38 + 20 * look.words)
    }
}
