import Foundation

/// What Tess reads in the Lookout: weather is no object, so each row says what it is, and the sky says the weather now.
/// Never a place (docs/ai/harness/tess-screen.md).
@MainActor
enum LookoutTess {
    static let skyID = "sky"

    static func hook(_ facts: LookoutRoomContent.Facts) -> TessRoomHook {
        let snapshot = facts.snapshot
        let word = WeatherWords.name(snapshot.kind, night: snapshot.night)
        return TessRoomHook(
            shown: { id, _ in
                let kind = switch id.split(separator: ".").first {
                case "hours": "hour"
                case "week": "day"
                default: "weather"
                }
                return TessShown(id: id, kind: kind)
            },
            keystone: [TessShown(id: skyID, name: "\(WeatherWords.degrees(snapshot.temperature)), \(word)",
                                 kind: "weather")]
        )
    }
}
