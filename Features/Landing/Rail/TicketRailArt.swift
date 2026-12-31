import SwiftUI

extension TicketRail {
    func draw(_ context: inout GraphicsContext, look: KeystoneLook) {
        TicketRailArt(rail: self, look: look).draw(&context)
    }
}

/// The rail's one pass: the steel rail, each ticket hanging from its clip, and the torn ones falling.
@MainActor
struct TicketRailArt {
    let rail: TicketRail
    let look: KeystoneLook

    private static let hang = 6.0
    private static let height = 172.0

    private var paper: Color {
        Color(hex: look.room == nil ? (look.dark ? 0xE6DECD : 0xFFFDF6) : (look.dark ? 0xF1EEE4 : 0xFFFFFF))
    }

    private var edge: Color {
        Color(hex: look.room == nil ? (look.dark ? 0xCFC5B0 : 0xE9E2D2) : (look.dark ? 0xD8D3C4 : 0xFFE891))
    }

    private var graphite: Color {
        Color(hex: 0x26221C)
    }

    private func ink(_ ticket: RailFacts.Ticket) -> Color {
        // Printed on white paper in both looks, so in the room's light they are its two colors by day.
        let light = look.room == nil ? nil : RoomLight.kitchen.paper
        return switch ticket.kind {
        case .meal: Color(hex: light?.first ?? 0xB5452B)
        case .toGet: Color(hex: light?.second ?? 0x4F6A1C)
        case .leftover: Color(hex: light?.second ?? 0x9A2541)
        case .dishes: Color(hex: light?.first ?? 0x1E6E77)
        }
    }

    func draw(_ context: inout GraphicsContext) {
        let bar = Path(roundedRect: CGRect(x: 0, y: 0, width: TicketRail.width, height: 8), cornerRadius: 4)
        context.fill(bar, with: .color(Color(hex: look.dark ? 0x5B5F65 : 0x8B8F95)))
        context.fill(Path(CGRect(x: 3, y: 1.6, width: TicketRail.width - 6, height: 1.8)),
                     with: .color(Color(hex: look.dark ? 0xA6ABB2 : 0xD5D8DB)))
        for (ticket, place) in zip(rail.hung, rail.places()) {
            let shown = min(max(ticket.born, 0), 1)
            guard shown > 0 else { continue }
            var page = context
            page.translateBy(x: place.middle, y: Self.hang)
            page.opacity = min(shown * 3, 1)
            page.rotate(by: .radians(ticket.swing.value * 0.16))
            if shown < 1 {
                let eased = 1 - pow(1 - shown, 3)
                page.clip(to: Path(CGRect(x: -place.width, y: -10, width: place.width * 2, height: 10 + 190 * eased)))
            }
            let pulled = ticket.pull.value
            page.scaleBy(x: 1 - pulled * 0.0012, y: 1 + pulled * 0.0028)
            sheet(ticket.ticket, width: place.width, in: page)
        }
        for drop in rail.fallen {
            var page = context
            page.translateBy(x: drop.x, y: Self.hang + drop.y)
            page.rotate(by: .radians(drop.turn))
            page.opacity = min(max(1 - drop.y / 250, 0), 1)
            sheet(drop.ticket, width: drop.width, in: page)
        }
    }

    private func shape(_ width: Double) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: -width / 2, y: 5))
        path.addLine(to: CGPoint(x: width / 2, y: 5))
        path.addLine(to: CGPoint(x: width / 2, y: Self.height))
        let teeth = max(Int((width / 6).rounded()), 1)
        for index in 0 ... teeth {
            path.addLine(to: CGPoint(x: width / 2 - width * Double(index) / Double(teeth),
                                     y: Self.height - (index % 2 == 1 ? 3.4 : 0)))
        }
        path.closeSubpath()
        return path
    }

    private func words(_ text: String, font: Font, color: Color,
                       in context: GraphicsContext) -> GraphicsContext.ResolvedText
    {
        context.resolve(Text(text).font(font).foregroundStyle(color))
    }

    private func condensed(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "IBMPlexSansCond-Bold" : "IBMPlexSansCond-Regular", fixedSize: size * look.words)
    }

    /// Scaled down to fit the paper, never cut off.
    private func draw(_ text: GraphicsContext.ResolvedText, at point: CGPoint, room: Double,
                      in context: GraphicsContext)
    {
        let size = text.measure(in: CGSize(width: 1000, height: 100))
        var page = context
        page.translateBy(x: point.x, y: point.y)
        let scale = min(1, room / max(size.width, 1))
        page.scaleBy(x: scale, y: scale)
        page.draw(text, at: .zero, anchor: .leading)
    }

    /// How much shows of the unit under the number, and of the unit beside it with the list below. The list takes the
    /// unit's place, so one is gone before the other comes.
    static func words(_ wide: Double) -> (under: Double, beside: Double) {
        (under: min(max((0.5 - wide) / 0.3, 0), 1), beside: min(max((wide - 0.5) / 0.4, 0), 1))
    }

    /// How far a ticket has opened, from 0 (narrow) to 1.
    static func opened(_ width: Double) -> Double {
        let along = min(max((width - 92) / 46, 0), 1)
        return along * along * (3 - 2 * along)
    }

    private func sheet(_ ticket: RailFacts.Ticket, width: Double, in context: GraphicsContext) {
        let cut = shape(width)
        context.fill(Path(roundedRect: CGRect(x: -width / 2 + 3, y: 8, width: width, height: Self.height - 2),
                          cornerRadius: 2),
                     with: .color(look.dark ? Color.white.opacity(0.07) : Color(hex: 0x3C2C14).opacity(0.10)))
        context.fill(cut, with: .color(paper))
        var page = context
        page.clip(to: cut)
        page.fill(Path(CGRect(x: -width / 2, y: 5, width: width, height: 5)), with: .color(edge))
        page.fill(Path(CGRect(x: width / 2 - 2, y: 5, width: 2, height: Self.height - 5)), with: .color(edge))
        let wide = Self.opened(width)
        let left = -width / 2 + 8 + 4 * wide
        let room = width - 14 - 4 * wide
        draw(words(ticket.name.uppercased(), font: condensed(14, bold: true), color: ink(ticket), in: page),
             at: CGPoint(x: left, y: 25), room: room, in: page)
        let big = words(ticket.big, font: .custom("Outfit", fixedSize: 32 + 12 * wide).weight(.light),
                        color: graphite, in: page)
        draw(big, at: CGPoint(x: left - 1, y: 56 + 3 * wide), room: room, in: page)
        let bigWidth = big.measure(in: CGSize(width: 400, height: 90)).width
        let soft = Color(hex: 0x625B50)
        let shown = Self.words(wide)
        if shown.beside > 0 {
            var fading = page
            fading.opacity *= shown.beside
            draw(words(ticket.unit, font: condensed(15), color: soft, in: fading),
                 at: CGPoint(x: left + bigWidth + 5, y: 68), room: max(room - bigWidth - 5, 20), in: fading)
        }
        if shown.under > 0 {
            var fading = page
            fading.opacity *= shown.under
            for (index, part) in ticket.unit.split(separator: " ").enumerated() {
                draw(words(String(part), font: condensed(15), color: soft, in: fading),
                     at: CGPoint(x: left, y: 82 + Double(index) * 17), room: room, in: fading)
            }
        }
        if shown.beside > 0 {
            var fading = page
            fading.opacity *= shown.beside
            for (index, line) in ticket.lines.enumerated() {
                draw(words(line, font: condensed(14), color: Color(hex: 0x38332B), in: fading),
                     at: CGPoint(x: left, y: 90 + Double(index) * 16), room: room, in: fading)
            }
        }
        // The clip.
        context.fill(Path(CGRect(x: -8, y: -11, width: 16, height: 14)),
                     with: .color(Color(hex: look.dark ? 0x8E9298 : 0x6F7379)))
        context.fill(Path(CGRect(x: -8, y: -11, width: 16, height: 3)),
                     with: .color(Color(hex: look.dark ? 0xC6C9CE : 0xB4B7BC)))
    }
}
