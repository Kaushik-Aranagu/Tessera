import Foundation
import TesseraCore

/// The one thing Home showed last, so its words are there on the first frame while Core works out the new one. Only
/// what was already on screen is kept (Core walls private words before they reach a `HomeThing`). The copy is stale:
/// it can't be tapped or struck, and it is only used on the day it was written.
struct HomeLastThing: Codable, Equatable {
    var id: String
    var kind: String
    var big: String
    var bigIsNumber: Bool
    var mid: String
    var keyword: String?
    var small: String
    /// The app of an app's color, or the color of a thing he made.
    var app: String?
    var accent: String
    var at: Date

    private static func key(isSample: Bool) -> String {
        isSample ? "home.lastThing.sample" : "home.lastThing"
    }

    init?(_ thing: HomeThing, at date: Date) {
        id = thing.id
        kind = thing.kind.rawValue
        big = thing.big
        bigIsNumber = thing.bigIsNumber
        mid = thing.mid
        keyword = thing.keyword
        small = thing.small
        at = date
        switch thing.accent {
        case .ink: accent = "ink"
        case let .app(named):
            accent = "app"
            app = named.rawValue
        case .birthday: accent = "birthday"
        case .sky: accent = "sky"
        case let .made(role):
            accent = "made"
            app = role
        }
    }

    var thing: HomeThing? {
        guard let kind = OneThing.Kind(rawValue: kind) else { return nil }
        let color: HomeThing.Accent = switch accent {
        case "app": app.flatMap(HomeApp.init(rawValue:)).map(HomeThing.Accent.app) ?? .ink
        case "birthday": .birthday
        case "sky": .sky
        case "made": app.map(HomeThing.Accent.made) ?? .ink
        default: .ink
        }
        return HomeThing(last: self, kind: kind, accent: color)
    }

    static func save(_ thing: HomeThing?, isSample: Bool, now: Date, defaults: UserDefaults = .standard) {
        guard let kept = thing.flatMap({ HomeLastThing($0, at: now) }), let data = try? JSONEncoder().encode(kept)
        else {
            defaults.removeObject(forKey: key(isSample: isSample))
            return
        }
        defaults.set(data, forKey: key(isSample: isSample))
    }

    static func load(isSample: Bool, now: Date, defaults: UserDefaults = .standard) -> HomeThing? {
        guard let data = defaults.data(forKey: key(isSample: isSample)),
              let kept = try? JSONDecoder().decode(HomeLastThing.self, from: data),
              TesseraDay().isSameDay(kept.at, now)
        else { return nil }
        return kept.thing
    }
}
