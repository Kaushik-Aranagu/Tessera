import Foundation
import TesseraCore

/// Judges which of his words are private off the main thread, once per store, before Home asks. Until it is done Home's
/// first frame shows only what needs no check: fixed words, and the last thing it already showed.
@MainActor
enum PrivateWarmUp {
    private static var tasks: [ObjectIdentifier: Task<Void, Never>] = [:]

    static func wait(for store: ObjectStore) async {
        let key = ObjectIdentifier(store.context)
        let task = tasks[key] ?? Task { await store.warmPrivateWords() }
        tasks[key] = task
        await task.value
    }
}
