import Foundation
import TesseraCore
import TesseraTess

/// What his words mean on the full-screen workout (sheet 413), every weight in the screen's unit.
enum WorkoutHeard: Equatable {
    /// "80 for 8, that was hard". A part he left out is nil and comes from the plan.
    case set(weight: Double?, reps: Int?, felt: WorkoutModeState.Felt?)
    /// "848": she asks before anything is saved.
    case ask(options: [WorkoutModeState.Question.Option], heard: String)
    case next(weight: Double?, reps: Int?)
    case rest(seconds: Double)
    case felt(WorkoutModeState.Felt)
    case skipSet
    /// The lifts his words fit. Two or more: he is asked which.
    case skipLift(ids: [String])
    case start
    case finish
    case lastTime
    case undo
    /// The answer to what she asked.
    case yes, no
    case nothing
}

/// Reads his words for the workout screen. A look only: nothing is written here, the screen acts on what comes back.
/// The gym is loud, so only a set, an answer or one of the asks does anything.
struct WorkoutEar {
    /// What the screen shows as he says it.
    struct Moment: Equatable {
        /// The lift his words are about.
        var liftID: String
        /// The set as it stands, in the screen's unit.
        var weight: Double?
        var reps: Int?
        var question: WorkoutModeState.Question?
        /// "Finish now?" or "Skip which one?" is up.
        var isAskedYesOrNo = false
    }

    struct SoFar: Equatable {
        var weight: Double?
        var reps: Int?
    }

    var read: @MainActor (String, Moment) -> WorkoutHeard
    /// What is known while he is still talking.
    var soFar: @MainActor (String, Moment) -> SoFar

    /// Hears nothing: previews.
    static let deaf = WorkoutEar(read: { _, _ in .nothing }, soFar: { _, _ in SoFar() })
}

extension WorkoutEar {
    /// The phone's own reading, by Core's grammar. No model and no network, so it can't keep him waiting.
    @MainActor
    static func phone(_ tess: TessCaptureEngine, unit: MassUnit) -> WorkoutEar {
        let reader = PhoneReader(tess: tess, unit: unit)
        return WorkoutEar(read: { reader.read($0, at: $1) }, soFar: { reader.soFar($0, at: $1) })
    }

    @MainActor
    private struct PhoneReader {
        let tess: TessCaptureEngine
        let unit: MassUnit

        func soFar(_ words: String, at moment: Moment) -> SoFar {
            shown(tess.heardSoFar(SpokenPhrase.clean(words), context: context(moment)))
        }

        func read(_ heard: String, at moment: Moment) -> WorkoutHeard {
            let words = SpokenPhrase.clean(heard)
            guard !words.isEmpty else { return .nothing }
            if SpokenPhrase.isUndo(words) {
                return .undo
            }
            if moment.isAskedYesOrNo {
                return TessWorkoutSaid.isYes(words).map { $0 ? .yes : .no } ?? .nothing
            }
            if let question = moment.question, let answer = WorkoutAnswer.read(words, to: question) {
                return switch answer {
                case .yes: .yes
                case .no: .no
                case let .option(option): .set(weight: option.weight, reps: option.reps, felt: nil)
                case let .instead(rest): set(rest, heard: rest, felt: nil, at: moment)
                }
            }
            if let said = tess.workoutSaid(words, context: context(moment)) {
                return command(said, at: moment)
            }
            if WorkoutAnswer.asksLastTime(words) {
                return .lastTime
            }
            return set(words, heard: words, felt: nil, at: moment)
        }

        private func command(_ said: TessWorkoutSaid, at moment: Moment) -> WorkoutHeard {
            switch said.command {
            case let .next(set):
                let next = shown(set)
                return .next(weight: next.weight, reps: next.reps)
            case let .rest(seconds): return .rest(seconds: seconds)
            case let .felt(felt):
                let word: WorkoutModeState.Felt = switch felt {
                case .easy: .easy
                case .right: .right
                case .hard: .hard
                }
                return said.set.map { set($0, heard: $0, felt: word, at: moment) } ?? .felt(word)
            case .skipSet: return .skipSet
            case let .skipLift(entries): return .skipLift(ids: entries.map(\.uuidString))
            case .start: return .start
            case .finish: return .finish
            }
        }

        private func set(_ words: String, heard: String, felt: WorkoutModeState.Felt?, at moment: Moment)
            -> WorkoutHeard
        {
            let context = context(moment)
            switch tess.grammar.parse(TessSpoken.numbers(words), context: context) {
            case let .set(entry, weight, reps, kind, _, _, _, _)
                where entry.id.uuidString == moment.liftID && kind == .working:
                return .set(weight: inUnit(weight), reps: Int(reps.rounded()), felt: felt)
            case let .lift(exercise, 1, reps, weight, _) where isLift(exercise, moment):
                return .set(weight: inUnit(weight), reps: Int(reps.rounded()), felt: felt)
            case let .askHeardSet(ask):
                // One about another lift, or in the other unit, has more words than its numbers.
                guard let first = ask.options.first, ask.line.hasPrefix(first.words) else { return .nothing }
                let options = ask.options.prefix(2).map {
                    WorkoutModeState.Question.Option(weight: $0.weight, reps: Int($0.reps.rounded()))
                }
                return .ask(options: options, heard: TessSpoken.numbers(heard))
            default:
                // The first set of a lift has none before it to do again: the plan is what he means.
                guard WorkoutAnswer.isSameAgain(words), moment.reps != nil else { return .nothing }
                return .set(weight: nil, reps: nil, felt: felt)
            }
        }

        private func isLift(_ exercise: ClassDef, _ moment: Moment) -> Bool {
            guard let id = UUID(uuidString: moment.liftID), let entry = tess.engine.store.object(id: id) else {
                return false
            }
            return tess.engine.store.linkedClass("exercise", of: entry)?.id == exercise.id
        }

        private func context(_ moment: Moment) -> TessContext {
            var context = TessContext(now: AppClock.now, entry: UUID(uuidString: moment.liftID))
            context.keepsHeardSet = true
            context.planned = TessHeardSoFar(weight: moment.weight.map(unit.toKilograms),
                                             reps: moment.reps.map(Double.init))
            return context
        }

        private func shown(_ set: TessHeardSoFar) -> SoFar {
            SoFar(weight: set.weight.map(inUnit), reps: set.reps.map { Int($0.rounded()) })
        }

        /// Kilograms in his unit, without the crumbs of the conversion.
        private func inUnit(_ kilograms: Double) -> Double {
            (unit.fromKilograms(kilograms) * 100).rounded() / 100
        }
    }
}

/// His answer to "80 for 8?", and the few words that aren't a set or a command. Pure.
enum WorkoutAnswer: Equatable {
    case yes, no
    /// The one he named out of two, by its weight.
    case option(WorkoutModeState.Question.Option)
    /// "No, 85 for 8": the rest is read as a set.
    case instead(String)

    static func read(_ words: String, to question: WorkoutModeState.Question) -> WorkoutAnswer? {
        let text = plain(words)
        if yeses.contains(text) {
            return .yes
        }
        if noes.contains(text) {
            return .no
        }
        for lead in ["no ", "nope "] where text.hasPrefix(lead) {
            return .instead(String(text.dropFirst(lead.count)))
        }
        // "Yes, 80 for 8" names one; "yes" with anything else after it is still a yes.
        let isYes = ["yes ", "yeah "].first { text.hasPrefix($0) }
        let numbers = TessSpoken.numbers(isYes.map { String(text.dropFirst($0.count)) } ?? text)
        return question.options.first { $0.words == numbers || PlateLoad.number($0.weight) == numbers }
            .map(WorkoutAnswer.option) ?? (isYes == nil ? nil : .yes)
    }

    static func isSameAgain(_ words: String) -> Bool {
        ["same", "same again", "again", "repeat", "one more", "as planned"].contains(plain(words))
    }

    /// "What did I do last time".
    static func asksLastTime(_ words: String) -> Bool {
        let text = plain(words)
        return text == "last time"
            || ["what", "how"].contains { text.hasPrefix($0) } && text.hasSuffix("last time")
    }

    private static let yeses: Set<String> = [
        "yes", "yeah", "yep", "yup", "ok", "okay", "right", "correct", "that's right", "yes please", "log it",
    ]
    private static let noes: Set<String> = ["no", "nope", "neither", "wrong", "not that", "cancel", "none"]

    private static func plain(_ words: String) -> String {
        words.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            // "82.5" keeps its point.
            .replacing(/[,!?]|\.(?!\d)/, with: " ")
            .split(separator: " ").joined(separator: " ")
    }
}
