import SwiftUI
import TesseraCore

/// Tess in a room's colour on its landing (sheet 283: bottom right, 306,776 96x96, the room's colour, Ember only
/// while she cues). Her body is the room's own color, not a brighter one made from it.
enum SoulRoomTint {
    /// Each room's landing accent, light and dark (landing contract §9).
    static func hex(_ room: AppID, dark: Bool) -> UInt32 {
        RoomLight.of(room).half(dark: dark).first
    }

    /// Her three paints in a room: the room's color itself, and two close neighbors (a little lighter and a little
    /// darker, 10 degrees of hue either way) so she still looks like wet paint. Core's palette lifts every accent to
    /// one lightness and at least 0.15 chroma, which turned plum and green neon.
    static func paints(_ room: AppID, dark: Bool) -> [UInt32] {
        let base = hex(room, dark: dark)
        let own = SoulPaints.lch(base)
        let turn = 10 * Double.pi / 180
        return [base,
                SoulPaints.hex(lightness: own.lightness + 0.04, chroma: own.chroma, hue: own.hue - turn),
                SoulPaints.hex(lightness: own.lightness - 0.04, chroma: own.chroma, hue: own.hue + turn)]
    }
}

/// Paints her in one room's color; her bursts keep the seeded schedule.
struct SoulRoomDirector: SoulDirecting {
    let room: AppID

    func burst(at time: Double, quiet: Bool) -> SoulCloud.ActiveBurst? {
        SoulCloud.burst(at: time, quiet: quiet)
    }

    func paints(dark: Bool, pageAccents _: Set<AppID>) -> [UInt32] {
        SoulRoomTint.paints(room, dark: dark)
    }
}
