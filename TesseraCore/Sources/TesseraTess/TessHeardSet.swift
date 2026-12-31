import Foundation
import TesseraCore

/// "Eighty for eight" often comes off the microphone as "848" or "84 8": "for" is heard as "four" and runs into the
/// numbers. In a live workout Tess asks "80 for 8?" and writes nothing until he answers, by a tap or by saying "yes",
/// the weight or the whole set. When the weight ending in 4 fits as well, she offers both.
public struct TessHeardSetAsk: Sendable, Equatable {
    public struct Option: Sendable, Equatable {
        /// In the ask's unit.
        public let weight: Double
        public let reps: Double

        /// "80 for 8", as he would say it: the words of its button.
        public var words: String {
            "\(TessVoice.number(weight)) for \(TessVoice.number(reps))"
        }
    }

    /// What a said answer means.
    enum Reply: Equatable {
        case log(Option)
        /// "Yes" to two of them.
        case unclear
        case no
        /// "No, 85 for 8": the rest is read fresh.
        case instead(String)
    }

    /// A "yes" after this long is about something else.
    static let lifetime: TimeInterval = 60

    /// The exercise in focus when he said it.
    let focus: UUID
    /// A lift said by name that isn't the one in focus.
    let exercise: UUID?
    /// "Romanian Deadlift", when he named it.
    let name: String?
    /// One or two, the likelier first.
    public let options: [Option]
    let unit: MassUnit
    let kind: SetKind
    var askedAt = Date.distantPast
    /// Waits as long as its lift is the one in front (`TessContext.keepsHeardSet`).
    var isKept = false

    /// The same ask, whichever copy the screen holds: the one in a capture has no time on it yet.
    func isSame(as other: TessHeardSetAsk) -> Bool {
        focus == other.focus && line == other.line && options == other.options
            && [askedAt, other.askedAt].contains { $0 == .distantPast || askedAt == other.askedAt }
    }

    /// "80 for 8?", "Romanian Deadlift 80 for 8?" or "20 for 12, or 24 for 12?"
    public var line: String {
        let load = unit == TessUnits.weight ? "" : " \(unit.symbol)"
        let words = options.map { "\(TessVoice.number($0.weight))\(load) for \(TessVoice.number($0.reps))" }
        return (name.map { "\($0) " } ?? "") + words.joined(separator: ", or ") + "?"
    }

    @MainActor func reply(to phrase: String) -> Reply? {
        let text = TessGrammar.normalize(TessSpoken.numbers(phrase))
        if ["yes", "yeah", "yep", "yup", "ok", "okay", "right", "correct", "that's right", "yes please", "log it"]
            .contains(text)
        {
            return options.count == 1 ? .log(options[0]) : .unclear
        }
        if ["no", "nope", "not now", "neither", "cancel"].contains(text) {
            return .no
        }
        if let match = text.firstMatch(of: /^(?:yes|yeah|yep|no|nope) (.+)$/) {
            return .instead(String(match.1))
        }
        let weight = text.replacing(/\s(?:kg|kilos?|lb|pounds?)$/, with: "")
        return options.first { TessVoice.number($0.weight) == weight }.map(Reply.log)
    }
}

extension TessGrammar {
    /// The ask for a set whose "for" was heard as "four", or nil when it reads as anything else.
    func parseHeardSet(_ phrase: String, entry: ObjectRecord) -> Parse? {
        guard phrase.contains(where: \.isNumber), !phrase.contains(",") else { return nil }
        var words = Self.normalize(TessSpoken.numbers(phrase)).split(separator: " ").map(String.init)
        if let first = words.first, ["log", "logged", "add", "did"].contains(first) {
            words.removeFirst()
        }
        if words.last == "reps" {
            words.removeLast()
        }
        // The numbers at the end, with the unit he may have said after the weight ("80 kg 48").
        var tail: [String] = []
        var said: MassUnit?
        while let last = words.last {
            if TessSpoken.digits(last) != nil {
                tail.insert(last, at: 0)
            } else if tail.count == 1 || tail.count == 2, said == nil, let unit = MassUnit(parsing: last) {
                said = unit
            } else {
                break
            }
            words.removeLast()
        }
        guard (1 ... 3).contains(tail.count), !words.contains(where: { $0.contains(where: \.isNumber) }) else {
            return nil
        }
        var kind = SetKind.working
        var named: ClassDef?
        switch words.joined(separator: " ") {
        case "": break
        case "drop", "drop to": kind = .drop
        case "warmup", "warm up", "warm-up": kind = .warmup
        case let name:
            guard let found = resolveExercise(name) else { return nil }
            named = found
        }
        let focused = store.linkedClass("exercise", of: entry)
        guard let exercise = named ?? focused, store.equipmentKind(of: exercise) != .bodyweight else { return nil }
        let unit = said ?? TessUnits.weight
        let isFocused = exercise.id == focused?.id
        let last = (isFocused ? lastSet(in: entry)?.weight : nil)
            ?? TrainingLedger(store: store, classes: classes).sessions(of: exercise).first?.sets.last?.weight
        let options = heardSets(tail, exercise: exercise, unit: unit, last: last)
        guard !options.isEmpty else { return nil }
        return .askHeardSet(TessHeardSetAsk(focus: entry.id, exercise: isFocused ? nil : exercise.id,
                                            name: named.map { TessCaptureEngine.shortName($0.name) },
                                            options: options, unit: unit, kind: kind))
    }

    /// What the numbers may stand for, the likelier first: only weights this lift can load, near what he lifts.
    private func heardSets(_ tail: [String], exercise: ClassDef, unit: MassUnit, last: Double?)
        -> [TessHeardSetAsk.Option]
    {
        let detents = store.weightDial(for: exercise).detents
        let usual = last.map { unit == .pounds ? $0 / unit.toKilograms(1) : $0 }.flatMap { $0 > 0 ? $0 : nil }
        func fits(_ weight: Double) -> Bool {
            guard weight > 0 else { return false }
            if let usual {
                if abs(weight - usual) < 0.3 {
                    return true
                }
                guard (0.35 ... 1.8).contains(weight / usual) else { return false }
            }
            if unit == .pounds || detents.isEmpty {
                return weight <= 600 && weight.truncatingRemainder(dividingBy: 2.5) == 0
            }
            return detents.contains { abs($0 - weight) < 0.01 }
        }
        // "145" and "102.5" are weights he may well mean: the usual question stands ("145 for how many reps?").
        if tail.count == 1, let whole = Double(tail[0]), fits(whole) {
            return []
        }
        // "84 8" when 84 is what he lifts is that set.
        if tail.count == 2, tail[1].first != "4", let first = Double(tail[0]), let usual,
           abs(first - usual) < 0.3
        {
            return []
        }
        var found: [TessHeardSetAsk.Option] = []
        var isHeardWrong = false
        for (weight, reps, asHeard) in Self.heardReadings(tail) where fits(weight) {
            isHeardWrong = isHeardWrong || !asHeard
            let option = TessHeardSetAsk.Option(weight: weight, reps: reps)
            if !found.contains(option) {
                found.append(option)
            }
        }
        // Only the numbers just as they came are left: nothing was heard wrong, so it isn't this ask's.
        guard isHeardWrong else { return [] }
        if let usual {
            found = found.enumerated().sorted {
                (abs($0.element.weight - usual), $0.offset) < (abs($1.element.weight - usual), $1.offset)
            }.map(\.element)
        }
        return Array(found.prefix(2))
    }

    /// Every way a "for" heard as 4 can sit in the numbers: "848" and "84 8" (80 for 8, or 84 for 8), "16410" and
    /// "16 410" (16 for 10), "25 4 15".
    static func heardReadings(_ tail: [String]) -> [(weight: Double, reps: Double, asHeard: Bool)] {
        func reps(_ text: Substring) -> Double? {
            guard let first = text.first, first != "0", text.count <= 2, let value = Int(text), value <= 30 else {
                return nil
            }
            return Double(value)
        }
        func readings(before: Substring, reps: Double) -> [(weight: Double, reps: Double, asHeard: Bool)] {
            [(before + "0", false), (before, false), (before + "4", true)].compactMap { text, asHeard in
                Double(text).map { ($0, reps, asHeard) }
            }
        }
        switch tail.count {
        case 1:
            let digits = Substring(tail[0])
            return digits.indices.dropFirst().filter { digits[$0] == "4" }.flatMap { at in
                let before = digits[..<at]
                guard before.last != ".", let count = reps(digits[digits.index(after: at)...]) else {
                    return [(weight: Double, reps: Double, asHeard: Bool)]()
                }
                // "82.548": the point is in the weight, so nothing joined it.
                return before.contains(".") ? [(Double(before) ?? 0, count, false)] : readings(
                    before: before,
                    reps: count
                )
            }
        case 2:
            let (first, second) = (Substring(tail[0]), Substring(tail[1]))
            if first.count > 1, first.last == "4", !first.contains("."), let count = reps(second) {
                return [(Double(first.dropLast() + "0") ?? 0, count, false), (Double(first) ?? 0, count, true)]
            }
            if second.first == "4", let count = reps(second.dropFirst()), let weight = Double(first) {
                return [(weight, count, false)]
            }
            return []
        default:
            guard tail[1] == "4", let weight = Double(tail[0]), let count = reps(Substring(tail[2])) else { return [] }
            return [(weight, count, false)]
        }
    }
}

public extension TessCaptureEngine {
    /// The heard-set ask waiting for an answer: its options are the words to tap.
    var pendingHeardSet: TessHeardSetAsk? {
        heardSet
    }

    /// A tap on one of the ask's options. Nothing happens if the ask has gone.
    func answer(_ option: TessHeardSetAsk.Option, context: TessContext) -> TessCapture {
        guard let ask = heardSet, ask.options.contains(option) else {
            return TessCapture(records: [], line: "", source: .none)
        }
        heardSet = nil
        guard let entry = engine.store.object(id: ask.focus) else {
            return TessCapture(records: [], line: "That exercise is gone", source: .grammar)
        }
        var parse = TessGrammar.Parse.set(entry: entry, weight: ask.unit.toKilograms(option.weight), reps: option.reps,
                                          kind: ask.kind, phrase: ask.kind == .drop ? .drop : .full, unit: ask.unit)
        if let id = ask.exercise {
            guard let exercise = engine.store.classDef(id: id) else {
                return TessCapture(records: [], line: "That exercise is gone", source: .grammar)
            }
            parse = .lift(exercise: exercise, sets: 1, reps: option.reps, weight: option.weight, unit: ask.unit)
        }
        engine.attribution = (.grammar, nil)
        defer { engine.attribution = nil }
        do {
            let (record, line) = try perform(parse, context: context)
            return TessCapture(records: [record], line: line, source: .grammar)
        } catch {
            return TessCapture(records: [], line: Self.line(for: error), source: .grammar)
        }
    }

    /// A tap on "No": the ask goes, nothing is saved, and the line is the one a spoken no gets. An ask that has gone or
    /// been replaced does nothing.
    @discardableResult
    func decline(_ ask: TessHeardSetAsk) -> TessCapture {
        guard let waiting = heardSet, waiting.isSame(as: ask) else { return TessCapture(
            records: [],
            line: "",
            source: .none
        ) }
        heardSet = nil
        return Self.heardSetDeclined
    }

    private static var heardSetDeclined: TessCapture {
        TessCapture(records: [], line: "Say the set, like 80 × 8", source: .grammar, asking: .line)
    }

    /// What he said while the ask was up. Nil when it is no answer: it is then read as usual, and the ask is gone.
    internal func answerHeardSet(_ phrase: String, context: TessContext) async -> TessCapture? {
        guard let ask = heardSet else { return nil }
        heardSet = nil
        let age = context.now.timeIntervalSince(ask.askedAt)
        guard ask.focus == context.entry, ask.isKept || (0 ... TessHeardSetAsk.lifetime).contains(age) else {
            return nil
        }
        switch ask.reply(to: phrase) {
        case let .log(option)?:
            heardSet = ask
            return answer(option, context: context)
        case .unclear?:
            heardSet = ask
            return TessCapture(records: [], line: ask.line, source: .grammar, asking: .heardSet(ask))
        case .no?:
            return Self.heardSetDeclined
        case let .instead(rest)?:
            // "Yes, 848" heard the same way again is still a yes.
            if case let .askHeardSet(again)? = grammar.parse(rest, context: context), again.options == ask.options,
               again.options.count == 1, phrase.lowercased().hasPrefix("y")
            {
                heardSet = ask
                return answer(ask.options[0], context: context)
            }
            return await capture(rest, context: context)
        case nil:
            // Kept through the rest: only another set takes its place ("30 more seconds" doesn't).
            if ask.isKept, !(grammar.parse(phrase, context: context)?.isSet ?? false) {
                heardSet = ask
            }
            return nil
        }
    }
}

extension TessGrammar.Parse {
    /// A set, asked about or not.
    var isSet: Bool {
        switch self {
        case .set, .sets, .lift, .askSetCount, .askHeardSet: true
        default: false
        }
    }
}
