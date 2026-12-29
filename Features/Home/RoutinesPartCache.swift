import Foundation
import TesseraCore

/// Reading every routine's history is the slowest read Home makes, and Home asked for it three times as it opened. One
/// read serves them all until something is written or the minute turns.
@MainActor
enum RoutinesPartCache {
    private struct Key: Equatable {
        let engine: ObjectIdentifier
        let revision: Int
        let minute: Int
    }

    private static var last: (key: Key, part: HomeSentence.RoutinesPart)?

    static func part(model: AppModel, now: Date) -> HomeSentence.RoutinesPart {
        let key = Key(engine: ObjectIdentifier(model.engine), revision: model.revision,
                      minute: Int(now.timeIntervalSince1970 / 60))
        if let last, last.key == key {
            return last.part
        }
        let part = HomeSentence.RoutinesPart.make(engine: model.engine, now: now)
        last = (key, part)
        return part
    }
}
