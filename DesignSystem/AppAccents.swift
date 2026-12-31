import SwiftUI
import TesseraCore

/// Each app's one accent (Design 131 table E, then sheet 443: a room's own color is `RoomLight`'s). Light then dark.
/// Only the app it belongs to uses it: its sentence's key word and its one action.
extension Theme.Colors {
    enum Accent {
        /// A look can tune an accent (sheet 213): the day look by day, the night look by night; else the app's own.
        private static func tuned(_ key: KeyPath<LookAccents, UInt32>, light: UInt32, dark: UInt32) -> Color {
            let pair = ThemeStore.shared.pair
            return Color(
                light: pair.day.accents?[keyPath: key] ?? light,
                dark: pair.night.accents?[keyPath: key] ?? dark
            )
        }

        /// Training: the blue of a clear morning (sheet 443, "Lake light", like the rooms below).
        static var training: Color {
            RoomLight.first(.training)
        }

        /// Kitchen: the gold of a late sun.
        static var kitchen: Color {
            RoomLight.first(.kitchen)
        }

        /// Kitchen's small words (sheet 231: Cook now, Undo, low, Get it).
        static var kitchenText: Color {
            RoomLight.first(.kitchen)
        }

        /// Kitchen's section names (a slate, so the names stand apart from the place and its actions).
        static var kitchenSection: Color {
            Color.inRoom(.second, light: 0x34506F, dark: 0xA7BCD6)
        }

        /// Kitchen's low, eat by tomorrow and throw out today (a wine).
        static var kitchenWarn: Color {
            Color.inRoom(.second, light: 0x9A2541, dark: 0xEE8E9C)
        }

        /// Kitchen's leftover days that are fine (a pine).
        static var kitchenFresh: Color {
            Color.inRoom(.first, light: 0x2F6450, dark: 0x8EC7AE)
        }

        /// Money: the green after rain.
        static var money: Color {
            RoomLight.first(.money)
        }

        /// Notes: the violet of dusk.
        static var notes: Color {
            RoomLight.first(.notes)
        }

        /// Lists: olive.
        static var lists: Color {
            tuned(\.lists, light: 0x5E6B1F, dark: 0xB5BE7A)
        }

        /// Routines: the pink of dawn.
        static var routines: Color {
            RoomLight.first(.routines)
        }

        /// Rain (Home 236 v2.1): the colour of a rain highlight, in place of the sunset wash. Light
        /// 557A93, dark 9DBACE.
        static var rain: Color {
            Color(light: 0x557A93, dark: 0x9DBACE)
        }

        /// The sky word's two stops ("Sunset").
        static var skyFrom: Color {
            tuned(\.skyFrom, light: 0xC9772E, dark: 0xE8A06A)
        }

        static var skyTo: Color {
            tuned(\.skyTo, light: 0xB0466A, dark: 0xE07A9A)
        }
    }
}
