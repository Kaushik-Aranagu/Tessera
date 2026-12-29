import Foundation
import TesseraCore

/// What he means when he talks to the full-screen workout about the workout itself, not a set (sheet 413): "next one
/// 85", "30 more seconds", "that was hard", "skip press", "start", "finish". A reading only: nothing is changed or
/// saved here, the workout screen acts on it. The screen asks this first and captures what it doesn't know as a set.
public struct TessWorkoutSaid: Equatable, Sendable {
    public enum Command: Equatable, Sendable {
        /// The next set's weight (in kilograms, on the kit) or reps; a part he didn't say is nil and stays as planned.
        case next(TessHeardSoFar)
        /// Seconds onto the rest; less than zero takes them off.
        case rest(seconds: Double)
        case felt(Felt)
        /// The set he is on.
        case skipSet
        /// The lifts of this workout still to do that his words fit. Two or more: ask which.
        case skipLift(entries: [UUID])
        /// Ends the rest: the next set starts now.
        case start
        /// Always asked about first ("Finish now?"), never done from the words alone.
        case finish
    }

    public enum Felt: String, Equatable, Sendable {
        case easy, right, hard
    }

    public let command: Command
    /// "80 for 8, that was hard": the set said before it, to capture as usual. Nil when he said only the command.
    public let set: String?

    init(_ command: Command, set: String? = nil) {
        self.command = command
        self.set = set
    }

    /// His answer to "Finish now?"; nil when it is neither yes nor no, and then nothing finishes.
    @MainActor
    public static func isYes(_ phrase: String) -> Bool? {
        switch plain(phrase) {
        case "yes", "yeah", "yep", "yes please", "yes finish", "yes finish now", "finish", "finish now": true
        case "no", "nope", "not yet", "no not yet", "keep going", "no keep going": false
        default: nil
        }
    }

    @MainActor
    static func plain(_ phrase: String) -> String {
        // "Next one eighty five" is 85, not 185: its "one" is not a number.
        let words = phrase.replacingOccurrences(of: "’", with: "'").replacing(
            /\bnext one(?=\s+\w)/.ignoresCase(),
            with: "next set"
        )
        return TessGrammar.normalize(TessSpoken.numbers(words))
    }
}

public extension TessCaptureEngine {
    /// The workout command in his words, or nil: then they are a set, or anything else he can say.
    func workoutSaid(_ phrase: String, context: TessContext) -> TessWorkoutSaid? {
        guard let entry = context.entry.flatMap({ engine.store.object(id: $0) }) else { return nil }
        return grammar.workoutSaid(phrase, entry: entry)
    }
}

extension TessGrammar {
    func workoutSaid(_ phrase: String, entry: ObjectRecord) -> TessWorkoutSaid? {
        let text = TessWorkoutSaid.plain(phrase)
        switch text {
        case "start", "start now", "start the next set", "start next set", "next set", "go", "i'm ready", "ready",
             "skip rest", "skip the rest":
            return TessWorkoutSaid(.start)
        case "finish", "finish now", "finish workout", "finish the workout", "finish my workout", "end workout",
             "end the workout", "i'm done for today", "done for today":
            return TessWorkoutSaid(.finish)
        case "skip", "skip it", "skip this", "skip set", "skip this set", "skip the set":
            return TessWorkoutSaid(.skipSet)
        default:
            break
        }
        if let seconds = Self.restChange(text) {
            return TessWorkoutSaid(.rest(seconds: seconds))
        }
        if let next = nextSet(text, entry: entry) {
            return TessWorkoutSaid(.next(next))
        }
        if let match = text.firstMatch(of: /^skip (?:the )?(.+)$/) {
            let lifts = liftsLeft(named: String(match.1), beside: entry)
            return lifts.isEmpty ? nil : TessWorkoutSaid(.skipLift(entries: lifts))
        }
        if let felt = Self.felt(text) {
            return TessWorkoutSaid(.felt(felt))
        }
        // "80 for 8, that was hard": the set, then how it felt.
        if let match = text.firstMatch(of: /^(.+?) (?:and )?((?:that|it) (?:was|felt) .+)$/),
           let felt = Self.felt(String(match.2)),
           match.1.contains(where: \.isNumber) || ["same", "same again", "again"].contains(String(match.1))
        {
            return TessWorkoutSaid(.felt(felt), set: String(match.1))
        }
        return nil
    }

    /// "30 more seconds", "another minute", "add 30 seconds", "30 seconds less". The unit has to be said: "30 more"
    /// could be anything.
    private static func restChange(_ text: String) -> Double? {
        let words = text.replacing(/^(?:give me|i need|rest|add|wait)\s/, with: "")
        let isAdded = words != text
        guard let match = words.firstMatch(
            of: /^(another |one )?(\d+|an?)? ?(more )?(seconds?|secs?|minutes?|mins?)(?: (more|less|longer))?$/
        ) else { return nil }
        guard isAdded || match.1 != nil || match.3 != nil || match.5 != nil else { return nil }
        let count = match.2.flatMap { Double($0) } ?? 1
        // "another second" is not a change worth making.
        let seconds = count * (match.4.hasPrefix("m") ? 60 : 1)
        guard (5 ... 600).contains(seconds) else { return nil }
        return match.5 == "less" ? -seconds : seconds
    }

    /// "Next one 85", "next set 85 for 6", "next one 6 reps".
    private func nextSet(_ text: String, entry: ObjectRecord) -> TessHeardSoFar? {
        guard let lead = text.firstMatch(of: /^(?:make )?(?:the )?next set(?: at| is| to| with)? (.+)$/)
        else {
            return nil
        }
        let said = String(lead.1)
        if let match = said.firstMatch(of: /^(\d+) reps?$/), let reps = Double(match.1).flatMap(Self.countable) {
            return TessHeardSoFar(reps: reps)
        }
        guard let match = said
            .firstMatch(of: /^(\d+(?:\.\d+)?)(?: ?(kg|kilos?|lb|pounds?))?(?:(?: for | ?x ?)(\d+))?$/),
            let number = Double(match.1)
        else { return nil }
        let unit = match.2.flatMap { MassUnit(parsing: String($0)) } ?? TessUnits.weight
        let dial = store.linkedClass("exercise", of: entry).map { store.weightDial(for: $0) }
        guard let weight = onKit(unit.toKilograms(number), unit: unit, dial: dial) else { return nil }
        guard let said = match.3 else { return TessHeardSoFar(weight: weight) }
        guard let reps = Double(said).flatMap(Self.countable) else { return nil }
        return TessHeardSoFar(weight: weight, reps: reps)
    }

    /// The whole phrase says how it felt. A bare "good" or "right" may be an answer to something else.
    private static func felt(_ text: String) -> TessWorkoutSaid.Felt? {
        let much = /^(?:(?:really|very|so|too|pretty|a bit|way too|super) )/
        guard let lead = text.firstMatch(of: /^(?:(?:that|it) (?:was|felt) |felt )/) else {
            switch text.replacing(much, with: "") {
            case "easy": return .easy
            case "hard", "heavy": return .hard
            case "just right", "about right": return .right
            default: return nil
            }
        }
        switch String(text[lead.range.upperBound...]).replacing(much, with: "") {
        case "easy", "light": return .easy
        case "right", "just right", "about right", "good", "fine", "ok", "okay": return .right
        case "hard", "heavy", "tough", "brutal": return .hard
        default: return nil
        }
    }

    /// The lifts of the same workout with sets still to do whose name, or one of its other names, has all his words.
    private func liftsLeft(named said: String, beside entry: ObjectRecord) -> [UUID] {
        func words(_ text: String) -> Set<String> {
            Set(Self.normalize(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
                .map { Self.equipmentWords[$0] ?? $0 }.map { $0.count > 3 && $0.hasSuffix("s") && !$0.hasSuffix("ss")
                    ? String($0.dropLast()) : $0
                })
        }
        let wanted = words(said)
        guard !wanted.isEmpty, let workout = entry.parent else { return [] }
        let left = workout.orderedChildren.filter { lift in
            let done = lift.orderedChildren.count { store.setKind(of: $0) != .warmup }
            return done < Int(store.number("targetSets", of: lift) ?? 3)
        }
        let fits = left.filter { lift in
            guard let exercise = store.linkedClass("exercise", of: lift) else { return false }
            let others = store.classValue("aliases", of: exercise)?.stringValue ?? ""
            return ([exercise.name] + others.split(separator: ",").map(String.init))
                .contains { wanted.isSubset(of: words($0)) }
        }
        // "Skip rdl": a gym name no title spells out.
        guard fits.isEmpty, let exercise = resolveExercise(said) else { return fits.map(\.id) }
        return left.filter { store.linkedClass("exercise", of: $0)?.id == exercise.id }.map(\.id)
    }
}
