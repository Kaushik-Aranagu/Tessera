import SwiftUI
import TesseraCore

extension DoneSky.Thing {
    /// Home's finished thing as its star (sheet 430). A to do has no room, so it keeps the window's own warm light.
    init(_ done: DoneThing) {
        self.init(id: done.id, line: done.line(), tone: Self.tone(HomeThing.Accent(done.accent)))
    }

    /// The room's color as light: lifted until it is as bright as a lamp, and a third of the way to white, so it reads
    /// over a day sky and a night one. The picture is the same in every look, and so are its stars.
    private static func tone(_ accent: HomeThing.Accent) -> SIMD3<Double> {
        guard accent != .ink else { return SIMD3(1, 0.86, 0.60) }
        var night = EnvironmentValues()
        night.colorScheme = .dark
        let color = accent.color.resolve(in: night)
        let tone = SIMD3(Double(color.red), Double(color.green), Double(color.blue))
        let lamp = tone / max(tone.max(), 0.01)
        return lamp + (SIMD3(repeating: 1) - lamp) / 3
    }
}
