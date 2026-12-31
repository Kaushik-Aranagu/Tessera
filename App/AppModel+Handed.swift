import SwiftUI
import TesseraCore
import TesseraTess

/// What he does with a hand, said or tapped instead (sheets 426, 428 and 431).
extension AppModel {
    /// The questions for a thing he carried to Tess. Nil when there is nothing true to say about it, or it is private.
    func handed(_ id: UUID) -> Handed? {
        handedThings.about(id)
    }

    /// The same for several list items carried as one.
    func handed(items: [UUID]) -> Handed? {
        handedThings.about(items: items)
    }

    /// He said this while she holds the thing. Her line when it was about that thing, with the usual Undo; nil when the
    /// words are for Tess as usual.
    func said(_ phrase: String, about handed: Handed) -> String? {
        handedThings.alreadyDone(phrase, about: handed)
            ?? handedThings.hears(phrase, about: handed).map { landHanded($0) }
    }

    /// A tap on something he could say.
    func say(_ saying: Handed.Saying) async -> String {
        guard let action = saying.action else { return await ask(saying.words) }
        return landHanded(action)
    }

    /// "Link lamp repair and weekend". Nil when it isn't that.
    func joinNotes(_ phrase: String, frame: TessFrame?) -> String? {
        switch SpokenHands.link(in: phrase, onScreen: frame?.referent()?.item.id, engine: engine) {
        case let .notes(note, other)?:
            let names = [note, other].compactMap { store.object(id: $0)?.title }
            return landHanded(LinkNotes(note: note, to: other), line: names.count == 2 && !names.contains("")
                ? "\(names[0]) and \(names[1].prefix(1).lowercased() + names[1].dropFirst()), linked" : nil)
        case .already?: return "Those two are linked"
        case .refused?: return "I can’t link those two"
        case nil: return nil
        }
    }

    /// "Show pounds": the same as turning the unit on the Deck's bar. Nil when it isn't that.
    func turnWeights(_ phrase: String) -> String? {
        guard let unit = SpokenHands.weightUnit(in: phrase) else { return nil }
        DeckActions(model: self) { _ in }.showWeights(in: unit)
        return unit == .pounds ? "Weights are in pounds" : "Weights are in kilograms"
    }

    private var handedThings: HandedThings {
        HandedThings(engine: engine, now: AppClock.now, unit: Format.unit)
    }

    /// Does it as Tess, drying like everything she writes, so Undo is there for 10 s.
    private func landHanded(_ action: some EngineAction, line: String? = nil) -> String {
        do {
            let done = try engine.perform(action, by: .tess, pending: true)
            let record = done.record
            let said = line ?? action.receipt(in: store, output: done.output) ?? record.summary
            return land(TessCapture(records: [record], line: said.hasSuffix(".") ? String(said.dropLast()) : said,
                                    source: .grammar))
        } catch {
            return "That didn’t work, nothing changed"
        }
    }
}
