import SwiftUI
@testable import Tessera
import TesseraCore
import Testing

/// "Lake light" (sheet 443): every word reads on its own page, the rooms stay apart, and a token takes the room's
/// color only inside a room, in a white or black look.
@MainActor
struct RoomLightTests {
    private static let rooms: [AppID] = [.training, .kitchen, .routines, .notes, .money]

    private static func mix(_ base: UInt32, _ over: UInt32, _ part: Double) -> UInt32 {
        [16, 8, 0].reduce(UInt32(0)) { sum, shift in
            let below = Double((base >> UInt32(shift)) & 0xFF), above = Double((over >> UInt32(shift)) & 0xFF)
            return sum << 8 | UInt32((below + (above - below) * part).rounded())
        }
    }

    @Test func everyWordReadsOnItsPage() {
        for room in Self.rooms {
            for dark in [false, true] {
                let half = RoomLight.of(room).half(dark: dark)
                let glow = RoomLightPage.glow(half, isDark: dark, isKitchen: room == .kitchen)
                // The top of the page with the soft light at its strongest over the room's name (y 72).
                let top = Self.mix(half.page[0], glow.color, glow.strength * 0.7)
                #expect(LookoutPlate.contrast(half.ink, top) >= 5.5, "\(room) \(dark)")
                #expect(LookoutPlate.contrast(half.first, top) >= 3.9, "\(room) \(dark)")
                #expect(LookoutPlate.contrast(half.inkSecondary, top) >= 3.9, "\(room) \(dark)")
                // From a third down, where the small words are.
                for page in half.page.dropFirst() {
                    for word in [half.ink, half.inkSecondary, half.first, half.second] {
                        #expect(LookoutPlate.contrast(word, page) >= 4.5, "\(room) \(dark)")
                    }
                }
            }
        }
    }

    /// The Log's wall stands a tenth to a half down the page, and its small words need 4.5 too.
    @Test func everyWordOfTheWallReads() {
        for (scheme, half) in [(ColorScheme.light, RoomLight.notes.paper), (.dark, RoomLight.notes.black)] {
            var place = EnvironmentValues()
            place.colorScheme = scheme
            for index in 0 ..< WordWallLayout.colorCount {
                let color = WordWallView.color(index, scheme: scheme).resolve(in: place)
                let hex = [color.red, color.green, color.blue]
                    .reduce(UInt32(0)) { $0 << 8 | UInt32(($1 * 255).rounded()) }
                #expect(LookoutPlate.contrast(hex, half.page[1]) >= 4.5, "\(scheme) \(index)")
            }
        }
    }

    @Test func noTwoRoomsShareAColor() {
        for (index, room) in Self.rooms.enumerated() {
            for other in Self.rooms.dropFirst(index + 1) {
                for dark in [false, true] {
                    let apart = RoomColor.deltaE(RoomLight.of(room).half(dark: dark).first,
                                                 RoomLight.of(other).half(dark: dark).first)
                    #expect(apart >= RoomColor.minimumDistance, "\(room) and \(other)")
                }
            }
        }
    }

    /// The widget extension and Core can't see `RoomLight`, so each keeps a copy.
    @Test func theCopiesAgree() {
        for (room, name, ship) in [(AppID.training, "training", LayoutRoom.deck), (.kitchen, "kitchen", .galley),
                                   (.routines, "routines", .watch), (.notes, "notes", .log), (.money, "money", .purse)]
        {
            let light = RoomLight.of(room)
            #expect(SurfaceAccent.hex(app: name, dark: false) == light.paper.first)
            #expect(SurfaceAccent.hex(app: name, dark: true) == light.black.first)
            #expect(ship.hex?.light == light.paper.first && ship.hex?.dark == light.black.first)
        }
    }

    @Test func aTokenTakesTheRoomsColorOnlyInARoom() {
        let ink = RoomInk(role: .ink, light: 0x112233, dark: 0xDDEEFF, day: false, night: true)
        var place = EnvironmentValues()
        place.colorScheme = .light
        let outside = ink.resolve(in: place)
        #expect(abs(outside.blue - 0x33 / 255) < 0.01)
        place.roomLight = .training
        #expect(abs(ink.resolve(in: place).blue - 0x40 / 255) < 0.01)
        // Settings stands in the room's light, but the room's two colors stay the room's.
        let first = RoomInk(role: .first, light: 0x112233, dark: 0xDDEEFF, day: false, night: true)
        #expect(abs(first.resolve(in: place).blue - 0xBE / 255) < 0.01)
        place.roomColorsWords = false
        #expect(abs(first.resolve(in: place).blue - 0x33 / 255) < 0.01)
        #expect(abs(ink.resolve(in: place).blue - 0x40 / 255) < 0.01)
        place.colorScheme = .dark
        #expect(abs(ink.resolve(in: place).red - 0xEA / 255) < 0.01)
        // A look with its own ground keeps its own ink.
        let own = RoomInk(role: .ink, light: 0x112233, dark: 0xDDEEFF)
        #expect(abs(own.resolve(in: place).red - 0xDD / 255) < 0.01)
        #expect(Look.all.filter(\.wearsRoomLight).map(\.name) == ["Porcelain", "Obsidian", "White", "Black"])
    }

    /// A screen that reads a token each time it is asked must not look changed (the freeze of Dec 26).
    @Test func aTokenEqualsItself() {
        #expect(Theme.Colors.ink == Theme.Colors.ink)
        #expect(Theme.Colors.RankInk.done == Theme.Colors.RankInk.done)
        #expect(RoomLight.first(.money) == RoomLight.first(.money))
    }
}
