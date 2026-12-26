import Foundation
import os

/// What the private-text checks already answered, so the same words are judged once: a title is asked about three times
/// in one read of the store, and a room asks about one category for every spend in it. In memory only, never on disk.
/// An answer belongs to the exact text and his last weight, and the rules can't change while the app runs: words he
/// writes or edits are a new text, judged fresh, so an older answer can never pass for them.
final class PrivateAnswers: Sendable {
    static let titles = PrivateAnswers()
    static let texts = PrivateAnswers()

    /// Only a text with a number in it can be his weight, so a new weigh-in leaves every other answer standing.
    private struct Asked: Hashable {
        let text: String
        let weight: Double?
    }

    private static let limit = 60000
    private let known = OSAllocatedUnfairLock<[Asked: Bool]>(initialState: [:])

    func answer(_ text: String, lastWeightKg: Double?, judge: () -> Bool) -> Bool {
        let asked = Asked(text: text, weight: PrivateFacts.hasDigit(text) ? lastWeightKg : nil)
        if let hit = known.withLock({ $0[asked] }) {
            return hit
        }
        let isPrivate = judge()
        // A secret is judged again each time rather than kept here.
        if !isPrivate || !SecretWords.mentions(text) {
            known.withLock { known in
                if known.count >= Self.limit {
                    known.removeAll()
                }
                known[asked] = isPrivate
            }
        }
        return isPrivate
    }

    /// His weight changed: answers that went with another one are dropped.
    func forget(weightsOtherThan weight: Double?) {
        known.withLock { known in
            known = known.filter { $0.key.weight == nil || $0.key.weight == weight }
        }
    }

    func forgetAll() {
        known.withLock { $0.removeAll() }
    }
}

public extension ObjectStore {
    /// Judges every title and text off the main thread, so the first read of what is private finds the answers ready.
    /// Await it before the first screen that says his words. Until then nothing is shown wrong: whoever asks early
    /// waits for the real answer.
    ///
    /// `kilograms`: a weight he is about to log, so the read that follows it finds its answers ready too.
    @MainActor
    func warmPrivateWords(weighing kilograms: Double? = nil) async {
        let last = kilograms ?? BodyWeight.lastKg(in: self)
        var titles = Set<String>(), texts = Set<String>()
        for (index, object) in context.all(ObjectRecord.self).enumerated() where !object.isClassObject {
            titles.insert(object.title)
            for value in object.values.storage.values {
                switch value {
                case let .text(text), let .richText(text): texts.insert(text)
                default: break
                }
            }
            // The main thread is only borrowed: a long history hands it back between batches.
            if index % 2000 == 1999 {
                await Task.yield()
            }
        }
        let asks = titles.map { ($0, true) } + texts.subtracting(titles).map { ($0, false) }
        let parts = 4
        await withTaskGroup(of: Void.self) { group in
            for part in 0 ..< parts {
                group.addTask(priority: .userInitiated) {
                    for index in stride(from: part, to: asks.count, by: parts) {
                        let (text, isTitle) = asks[index]
                        _ = isTitle ? ObjectPrivacy.isPrivateTitle(text, lastWeightKg: last)
                            : ObjectPrivacy.isPrivateText(text, lastWeightKg: last)
                    }
                }
            }
        }
    }
}
