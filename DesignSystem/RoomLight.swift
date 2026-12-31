import SwiftUI
import TesseraCore

/// "Lake light" (sheet 443): each room is one hour over Home's lake, two neighboring colors that fall in from the top
/// and fade down the page. The room's name, its door and its lines wear the first color, the big word and the action
/// word the second, so two big things never share one. Only color changes, never a place, a size or a word.
///
/// White and Black looks wear it; the others (Plein, Lacquer, Celadon) keep their own ground and ink.
struct RoomLight: Sendable, Equatable {
    struct Half: Sendable, Equatable {
        /// The page at its top, a third down, and at its foot.
        var page: [UInt32]
        var ink: UInt32
        var inkSecondary: UInt32
        /// The room's own color.
        var first: UInt32
        /// The color of what is biggest.
        var second: UInt32
        /// The same family, stronger, for the centerpiece. Never for small words.
        var picture: [UInt32]
    }

    /// The light half of a look, and the dark one.
    var paper: Half
    var black: Half

    func half(dark: Bool) -> Half {
        dark ? black : paper
    }

    /// Where the page's three colors stand.
    static let stops = [0.0, 0.36, 0.82]

    /// Deck: morning over the lake.
    static let training = RoomLight(
        paper: Half(page: [0xA3D6FF, 0xDCEFFF, 0xF9FCFF], ink: 0x0A1E40, inkSecondary: 0x324E74,
                    first: 0x0846BE, second: 0x006478, picture: [0x1B62E8, 0x19AFC4, 0x7AB6F5, 0x0A2F86]),
        black: Half(page: [0x0D468F, 0x071D40, 0x01040A], ink: 0xEAF4FF, inkSecondary: 0xB2C9E4,
                    first: 0x86C4FF, second: 0x6FE3E8, picture: [0x4C9BFF, 0x45CFDA, 0xA6D3FF, 0x2C62D6])
    )

    /// Galley: late sun.
    static let kitchen = RoomLight(
        paper: Half(page: [0xFFDB55, 0xFFF1BF, 0xFFFCF3], ink: 0x3A2600, inkSecondary: 0x6E5520,
                    first: 0x7C5400, second: 0xA62463, picture: [0xE8B400, 0xD2437F, 0xF7D154, 0x8C6200]),
        black: Half(page: [0x5C4300, 0x2C2004, 0x070501], ink: 0xFFF6DC, inkSecondary: 0xDBCB9F,
                    first: 0xFFDA5E, second: 0xFF9DC0, picture: [0xFFD23C, 0xFF82B0, 0xFFE896, 0xC79A1E])
    )

    /// Watch: dawn.
    static let routines = RoomLight(
        paper: Half(page: [0xFFC2D2, 0xFFE6E4, 0xFFFAF6], ink: 0x33122A, inkSecondary: 0x7A4A62,
                    first: 0xA81A58, second: 0x6440B4, picture: [0xE0457F, 0x9A7BE0, 0xF29AB8, 0x5C6FD6]),
        black: Half(page: [0x5A1C44, 0x220D26, 0x050307], ink: 0xFFEAF1, inkSecondary: 0xC9A3B8,
                    first: 0xFF9CBC, second: 0xC5ABFF, picture: [0xFF86B0, 0xB596FF, 0xFFC0D3, 0x8FA0FF])
    )

    /// Log: dusk.
    static let notes = RoomLight(
        paper: Half(page: [0xD0BDFF, 0xEDE0FF, 0xFEF9FD], ink: 0x241047, inkSecondary: 0x523D7C,
                    first: 0x561CC0, second: 0xA01A6D, picture: [0x6A2FE0, 0xD23C96, 0xA78BF5, 0x3A1A8C]),
        black: Half(page: [0x3D2694, 0x1B1140, 0x05030B], ink: 0xF3EDFF, inkSecondary: 0xB7A9DB,
                    first: 0xC6ABFF, second: 0xFF9BD6, picture: [0xA47CFF, 0xFF7AC6, 0xCDB8FF, 0x6E5BE8])
    )

    /// Purse: after rain.
    static let money = RoomLight(
        paper: Half(page: [0xA9E8D5, 0xDDF4EA, 0xF9FDFB], ink: 0x06302C, inkSecondary: 0x335A54,
                    first: 0x006A57, second: 0x205FA6, picture: [0x0E9E82, 0x3E8FDB, 0x7FD8BC, 0x0B5E7C]),
        black: Half(page: [0x0A574D, 0x062823, 0x010605], ink: 0xE6FBF4, inkSecondary: 0xB0D3C9,
                    first: 0x7DE6C5, second: 0x92C6FF, picture: [0x38CFA6, 0x62AEF5, 0x9BEBD2, 0x2A8FB0])
    )

    /// Lists live in the Log.
    static func of(_ room: AppID) -> RoomLight {
        switch room {
        case .training: training
        case .kitchen: kitchen
        case .routines: routines
        case .notes, .lists: notes
        case .money: money
        }
    }

    /// The room's own color wherever it is named: on Home, in a widget, on its own page.
    static func first(_ room: AppID) -> Color {
        let light = of(room)
        return Color(light: light.paper.first, dark: light.black.first)
    }
}

extension Look {
    /// Whether a room's page takes the lake's light in this look: only a plain white or black ground does.
    var wearsRoomLight: Bool {
        (field == .pigmentBloom || field == .emissive) && (ground == 0xFFFFFF || ground == 0x000000)
    }
}

extension EnvironmentValues {
    /// The room whose light the page stands in; nil on Home, in the Lookout and in rooms he made.
    @Entry var roomLight: AppID?
    /// False in Settings: it stands in the light of the room he came from, but its big words, doors and marks keep
    /// their own ink, since the room's two colors are the room's.
    @Entry var roomColorsWords = true
}

/// A color that is the room's inside a room and its own everywhere else. It is worked out where it is drawn, so a view
/// names the same token on every page and nothing is redrawn when he walks from one room to the next.
struct RoomInk: ShapeStyle, Hashable {
    enum Role: Hashable {
        /// `tertiary` is the second ink, let through.
        case page, ink, secondary, tertiary, first, second
    }

    var role: Role
    var light: UInt32
    var dark: UInt32
    var lightAlpha: CGFloat = 1
    var darkAlpha: CGFloat = 1
    /// Which half of the room's light each scheme wears (true is black); nil where the look keeps its own colors.
    var day: Bool?
    var night: Bool?

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        let isDark = environment.colorScheme == .dark
        let own = isDark ? (hex: dark, alpha: darkAlpha) : (hex: light, alpha: lightAlpha)
        guard let room = environment.roomLight, let black = isDark ? night : day else {
            return Self.resolved(own.hex, own.alpha)
        }
        if role == .first || role == .second, !environment.roomColorsWords {
            return Self.resolved(own.hex, own.alpha)
        }
        let half = RoomLight.of(room).half(dark: black)
        return switch role {
        case .page: Self.resolved(half.page[2])
        case .ink: Self.resolved(half.ink)
        case .secondary: Self.resolved(half.inkSecondary)
        case .tertiary: Self.resolved(half.inkSecondary, 0.72)
        case .first: Self.resolved(half.first)
        case .second: Self.resolved(half.second)
        }
    }

    private static func resolved(_ hex: UInt32, _ alpha: CGFloat = 1) -> Color.Resolved {
        Color.Resolved(red: Float((hex >> 16) & 0xFF) / 255, green: Float((hex >> 8) & 0xFF) / 255,
                       blue: Float(hex & 0xFF) / 255, opacity: Float(alpha))
    }
}

extension Color {
    /// A token that takes the room's light: `light` and `dark` are what it is outside a room.
    static func inRoom(_ role: RoomInk.Role, light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1,
                       darkAlpha: CGFloat = 1) -> Color
    {
        let pair = Theme.retired == nil ? ThemeStore.shared.pair : nil
        func half(_ look: Look?) -> Bool? {
            look.flatMap { $0.wearsRoomLight ? $0.isDark : nil }
        }
        return Color(RoomInk(role: role, light: light, dark: dark, lightAlpha: lightAlpha, darkAlpha: darkAlpha,
                             day: half(pair?.day), night: half(pair?.night)))
    }
}

extension Theme.Colors {
    /// What a big word or the action word wears: the room's second color, or `own` where there is no room's light.
    static func big(_ room: AppID?, isDark: Bool, else own: Color) -> Color {
        guard let half = half(of: room, isDark: isDark) else { return own }
        return Color(hex: half.second)
    }

    /// The room's light for the scheme on screen; nil where the page has none.
    static func half(of room: AppID?, isDark: Bool) -> RoomLight.Half? {
        guard let room, Theme.retired == nil else { return nil }
        let pair = ThemeStore.shared.pair
        let look = isDark ? pair.night : pair.day
        return look.wearsRoomLight ? RoomLight.of(room).half(dark: look.isDark) : nil
    }
}

extension View {
    /// The page behind a screen of one room, and everything on it in that room's light.
    func roomPage(_ room: AppID) -> some View {
        background { ThemedBackground() }
            .environment(\.roomLight, room)
    }
}
