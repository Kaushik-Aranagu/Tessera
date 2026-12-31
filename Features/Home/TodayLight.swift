import SwiftUI

/// Today's light: the sky over Home's town at this hour, falling in from the top and fading to the page. Today is every
/// room's, so it wears none of theirs (sheet 443).
enum TodayLight: CaseIterable {
    case dawn, day, sunset, night

    static func at(_ now: Date, sunrise: Date, sunset: Date) -> TodayLight {
        let hour = 3600.0
        return switch now {
        case ..<sunrise.addingTimeInterval(-hour): .night
        case ..<sunrise.addingTimeInterval(1.5 * hour): .dawn
        case ..<sunset.addingTimeInterval(-1.5 * hour): .day
        case ..<sunset.addingTimeInterval(1.5 * hour): .sunset
        default: .night
        }
    }

    /// The page's colors and inks. `first`, `second` and `picture` are only the glow's: Today has no big word, no door
    /// and no picture.
    var light: RoomLight {
        switch self {
        case .dawn:
            Self.make(paper: [0xF3BFB4, 0xFBE3D3, 0xFFFBF7], ink: 0x3A1D2B, small: 0x6D4250, glow: 0x5B86C4,
                      black: [0x4A3264, 0x211833, 0x050409], inkDark: 0xFDEFEA, smallDark: 0xD3B4B6, glowDark: 0xE8A9A0)
        case .day:
            Self.make(paper: [0x9CCBEA, 0xDAECF6, 0xFBFDFE], ink: 0x10293F, small: 0x35526A, glow: 0xF6E9C8,
                      black: [0x1E4F7A, 0x0E2538, 0x02060A], inkDark: 0xEAF4FB, smallDark: 0xC4D9E8, glowDark: 0x9CC6E0)
        case .sunset:
            Self.make(paper: [0xF5B08E, 0xFADCCB, 0xFFFBF8], ink: 0x35163A, small: 0x653A5C, glow: 0xC2567E,
                      black: [0x5A2A5C, 0x291531, 0x060309], inkDark: 0xFFEDE6, smallDark: 0xDDB3BB, glowDark: 0xFFAE78)
        case .night:
            Self.make(paper: [0xB4B7E3, 0xDFE0F4, 0xFBFBFE], ink: 0x171A45, small: 0x3A3E6C, glow: 0x8E86C8,
                      black: [0x222859, 0x10143C, 0x03040D], inkDark: 0xEEEFFC, smallDark: 0xB3B6D9, glowDark: 0x8A7CC8)
        }
    }

    private static func make(paper: [UInt32], ink: UInt32, small: UInt32, glow: UInt32, black: [UInt32],
                             inkDark: UInt32, smallDark: UInt32, glowDark: UInt32) -> RoomLight
    {
        RoomLight(paper: .init(page: paper, ink: ink, inkSecondary: small, first: ink, second: glow, picture: []),
                  black: .init(page: black, ink: inkDark, inkSecondary: smallDark, first: inkDark, second: glowDark,
                               picture: []))
    }

    /// The half for the scheme on screen; nil in a look that keeps its own ground.
    @MainActor
    func half(isDark: Bool) -> RoomLight.Half? {
        guard Theme.retired == nil else { return nil }
        let pair = ThemeStore.shared.pair
        let look = isDark ? pair.night : pair.day
        return look.wearsRoomLight ? light.half(dark: look.isDark) : nil
    }
}
