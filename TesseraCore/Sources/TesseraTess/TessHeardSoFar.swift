import Foundation
import TesseraCore

/// What is known of a set while he is still saying it (sheet 413): the weight goes on the bar as soon as it is
/// understood, then the reps. A look only: nothing is written, and the words when he stops are read again whole.
public struct TessHeardSoFar: Equatable, Sendable {
    /// In kilograms, as it would be logged; nil until he has said one. The screen keeps the planned weight meanwhile.
    public var weight: Double?
    public var reps: Double?

    public init(weight: Double? = nil, reps: Double? = nil) {
        self.weight = weight
        self.reps = reps
    }
}

public extension TessCaptureEngine {
    /// The set in his words so far, for the exercise in focus. Empty while it could be either, and for words that
    /// would be asked about ("848").
    func heardSoFar(_ words: String, context: TessContext) -> TessHeardSoFar {
        guard let entry = context.entry.flatMap({ engine.store.object(id: $0) }) else { return TessHeardSoFar() }
        return grammar.heardSoFar(words, entry: entry, context: context)
    }
}

extension TessGrammar {
    /// A set with one part said, the other from the board. A bare number that could be the weight is still asked about.
    func parseWithPlan(_ phrase: String, entry: ObjectRecord, planned: TessHeardSoFar) -> Parse? {
        let text = Self.normalize(TessSpoken.numbers(phrase))
        if let weight = planned.weight, let match = text.firstMatch(of: /^(just |only )?(\d+)( reps?)?(?: only)?$/),
           let reps = Double(match.2).flatMap(Self.countable)
        {
            let dial = store.linkedClass("exercise", of: entry).map { store.weightDial(for: $0) }
            guard match.1 != nil || match.3 != nil || weight == 0 || !nearLastWeight(reps, last: weight, dial: dial)
            else { return nil }
            return .set(entry: entry, weight: weight, reps: reps, kind: .working, phrase: .full, unit: TessUnits.weight)
        }
        if let reps = planned.reps, let match = text.firstMatch(of: /^(\d+(?:\.\d+)?) ?(kg|kilos?|lb|pounds?)$/),
           let weight = Double(match.1), let unit = MassUnit(parsing: String(match.2))
        {
            return snap(.set(entry: entry, weight: unit.toKilograms(weight), reps: reps, kind: .working, phrase: .full,
                             unit: unit), entry: entry)
        }
        return nil
    }

    func heardSoFar(_ words: String, entry: ObjectRecord, context: TessContext) -> TessHeardSoFar {
        // The word that says the number before it was the weight comes off first: at the end, "for" is read as a 4.
        let lead = words.replacing(/(?i)\s+(?:for|x|by|times)\W*$/, with: "")
        let text = Self.normalize(TessSpoken.numbers(lead)).replacing(/^(?:log|logged|did)\s/, with: "")
        // "just 6", "8 reps": the reps alone.
        if let match = text.firstMatch(of: /^(?:just |only )(\d+)(?: reps?)?$|^(\d+) reps?$/) {
            return TessHeardSoFar(reps: (match.1 ?? match.2).flatMap { Double($0) }.flatMap(Self.countable))
        }
        // One number, and what may come after it: "80", "80 kg", "80 for".
        if let match = text.firstMatch(of: /^(\d+(?:\.\d+)?)(?: ?(kg|kilos?|lb|lbs|pounds?))?$/),
           let number = Double(match.1)
        {
            let unit = match.2.flatMap { MassUnit(parsing: String($0)) }
            let isSaid = unit != nil || lead != words
            return TessHeardSoFar(weight: weightSoFar(number, unit: unit ?? TessUnits.weight, isSaid: isSaid,
                                                      planned: context.planned?.weight,
                                                      entry: entry))
        }
        guard case let .set(focus, weight, reps, _, _, _, _, _)? = parse(TessSpoken.numbers(words), context: context),
              focus.id == entry.id else { return TessHeardSoFar() }
        return TessHeardSoFar(weight: weight, reps: reps)
    }

    /// A number he has said as the weight, on the kit. One said alone counts only near the weight he is on: "8" may be
    /// the reps, or the start of "80".
    private func weightSoFar(_ number: Double, unit: MassUnit, isSaid: Bool, planned: Double?,
                             entry: ObjectRecord) -> Double?
    {
        let kilograms = unit.toKilograms(number)
        let dial = store.linkedClass("exercise", of: entry).map { store.weightDial(for: $0) }
        guard let current = planned ?? lastSet(in: entry)?.weight ?? store.number("targetWeight", of: entry) else {
            return isSaid ? onKit(kilograms, unit: unit, dial: dial) : nil
        }
        guard isSaid || nearLastWeight(kilograms, last: current, dial: dial) else { return nil }
        return onKit(kilograms, unit: unit, dial: dial)
    }

    func onKit(_ kilograms: Double, unit: MassUnit, dial: WeightDial?) -> Double? {
        // Pounds stay as said, as when they are logged.
        guard unit == .kilograms, let dial, let lightest = dial.detents.first, let heaviest = dial.detents.last else {
            return kilograms
        }
        return (lightest - 0.001 ... heaviest + 0.001).contains(kilograms) ? dial.snap(kilograms) : nil
    }

    static func countable(_ number: Double) -> Double? {
        (1 ... 100).contains(number) ? number : nil
    }
}
