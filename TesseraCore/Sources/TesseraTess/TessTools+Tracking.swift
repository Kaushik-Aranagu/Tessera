import Foundation
import TesseraCore

/// `startTracking` and `logThing`: what he wants to keep track of, made real by saying it. Both schemas are strict and
/// use no unions, like `patchRoom`: an empty string means "not given".
@MainActor
extension TessTools {
    private static var valuesSchema: TessSchema {
        .array(.object([
            ("field", .string("The field's name")),
            ("value", .string("Its value in words: a plain number, yes or no, today, yesterday or YYYY-MM-DD, "
                    + "YYYY-MM-DDTHH:MM:SS for a time, or one of its choices, or his own word when none is what he said")),
        ]))
    }

    private static var fieldSchema: TessSchema {
        .object([
            ("name", .string("A short plain name, sentence case, e.g. Cups. A day to meet says so: Due back, "
                    + "Expires, Renews. A day something was done is Last and what was done: Last watered. How often is "
                    + "what is done and every: Water every, with its unit in days, weeks, months or years")),
            ("kind", .choice(TrackedKind.fieldKinds.map(\.rawValue), "text, number, bool (yes or no), date or choice")),
            ("unit", .string("For a number: its unit, e.g. min, mi or oz; empty otherwise")),
            ("options", .array(.string("For a choice: one thing it can be"))),
            ("reads", .choice(TrackedField.Reads.allCases.map(\.rawValue),
                              "For a number: total when it adds up (cups, miles), average for a rating; none otherwise")),
            ("word", .string("The one word of his sentence that names it, exactly as he said it; empty when none does")),
        ])
    }

    static var startTracking: Tool {
        let first = TessSchema.object([
            ("title", .string("Its name, e.g. Fern or Flat white; empty when he gave none")),
            ("values", valuesSchema),
        ])
        return Tool(
            name: "startTracking",
            description: "Start keeping track of a new kind of thing he names. It makes the kind, its room and anything "
                + "he already told you, in one go. For anything none of his kinds keeps yet",
            input: .object([
                ("kind", .string("One of them, singular, e.g. Coffee, Plant or Film")),
                ("title", .string("The room's title, e.g. Coffee, Plants or Films")),
                ("shape", .choice(TrackedShape.allCases.map(\.rawValue),
                                  "entries for moments that add up (a coffee, a run, a mood); things for what stays and "
                                      + "changes (a plant, a film, a tool)")),
                ("fields", .array(fieldSchema)),
                ("first", .array(first)),
                ("glyph", .choice(RoomKit.glyphs, "The symbol nearest to it")),
                ("color", .choice(RoomKit.madeColors, "The color nearest to it in meaning")),
            ])
        ) { args, call in
            try tracked { try [call.perform(startTrackingAction(args, sentence: nil))] }
        }
    }

    static var logThing: Tool {
        Tool(
            name: "logThing",
            description: "Add to a kind of thing he made, or change one of its things: a coffee he just had, a plant "
                + "he watered. For a plant or film he has, name it and give only what changed",
            input: .object([
                ("kind", .string("The kind, as listed, e.g. Coffee")),
                ("thing", .string("Its name, e.g. Fern; empty for a moment with none")),
                ("values", valuesSchema),
            ])
        ) { args, call in
            let action = try logThingAction(args)
            return try tracked { try [call.perform(action)] }
        }
    }

    static var changeKeeps: Tool {
        Tool(
            name: "changeKeeps",
            description: "Change what a kind of thing he made keeps about each one: add a field, rename one, take one "
                + "out, or put one back. What he already said for a field stays with it",
            input: .object([
                ("kind", .string("The kind, as listed, e.g. Coffee")),
                ("add", .array(fieldSchema)),
                ("out", .array(.string("The name of a field to take out"))),
                ("back", .array(.string("The name of a field he took out before, to put back"))),
                ("rename", .array(.object([
                    ("field", .string("The field's name now")),
                    ("name", .string("What he calls it from now on, sentence case")),
                ]))),
            ])
        ) { args, call in
            let action = try changeKeepsAction(args, sentence: nil)
            return try tracked { try [call.perform(action)] }
        }
    }

    static func changeKeepsAction(_ args: [String: Any], sentence: String?) throws -> ChangeKeeps {
        try LooseInput.only(["kind", "add", "out", "back", "rename"], in: args)
        return try ChangeKeeps(kind: args.string("kind"), add: fields(args["add"], "add"),
                               out: LooseInput.names(args["out"], "out"), back: LooseInput.names(args["back"], "back"),
                               rename: LooseInput.objects(args["rename"], "rename", one: ["field", "name"]).map {
                                   try .init($0.string("field"), to: $0.string("name"))
                               }, sentence: sentence)
    }

    private static func fields(_ raw: Any?, _ key: String) throws -> [TrackedField] {
        try LooseInput.objects(raw, key, one: ["name", "kind"]).map { raw -> TrackedField in
            guard let kind = try FieldKind(rawValue: raw.string("kind").lowercased()) else {
                throw TessToolError("a field's kind is wrong")
            }
            let name = try raw.string("name"), reads = try LooseInput.text(raw["reads"], "reads").lowercased()
            guard let reads = reads.isEmpty ? TrackedField.Reads.none : TrackedField.Reads(rawValue: reads) else {
                throw TessToolError("reads of \(name) is total, average or none")
            }
            return try TrackedField(name: name, kind: kind, unit: LooseInput.text(raw["unit"], "unit"),
                                    options: LooseInput.names(raw["options"], "options"), reads: reads,
                                    word: raw["word"] as? String)
        }
    }

    static func startTrackingAction(_ args: [String: Any], sentence: String?) throws -> StartTracking {
        try LooseInput.only(["kind", "title", "shape", "fields", "first", "glyph", "color"], in: args)
        guard let shape = try TrackedShape(rawValue: args.string("shape").lowercased()) else {
            throw TessToolError("shape is things or entries")
        }
        // None is an answer (a headache keeps only when), but it has to be given.
        guard let given = args["fields"], !(given is NSNull) else { throw TessToolError("fields is missing") }
        let fields = try fields(given, "fields")
        let first = try LooseInput.objects(args["first"], "first", one: ["title", "values"]).map { raw in
            try LooseInput.only(["title", "values"], in: raw)
            return try TrackedEntry(title: LooseInput.text(raw["title"], "title"), values: values(raw["values"]))
        }
        return try StartTracking(kind: args.string("kind"), title: args.string("title"), shape: shape, fields: fields,
                                 first: first, glyph: args["glyph"] as? String, color: args["color"] as? String,
                                 sentence: sentence)
    }

    static func logThingAction(_ args: [String: Any], sentence: String? = nil) throws -> LogThing {
        try LooseInput.only(["kind", "thing", "values"], in: args)
        return try LogThing(kind: args.string("kind"), thing: LooseInput.text(args["thing"], "thing"),
                            values: values(args["values"]), sentence: sentence)
    }

    /// Pairs of a field and its value. An object by field name ({"Cups": 2}) says the same.
    private static func values(_ raw: Any?) throws -> [String: String] {
        let raw = LooseInput.opened(raw)
        if let named = raw as? [String: Any], named["field"] == nil {
            return try named.reduce(into: [:]) { $0[$1.key] = try LooseInput.text($1.value, $1.key) }
        }
        var out: [String: String] = [:]
        for pair in try LooseInput.objects(raw, "values", one: ["field"]) {
            let name = try pair.string("field")
            guard let value = pair["value"] else { throw TessToolError("the value of \(name) is missing") }
            out[name] = try LooseInput.text(value, name)
        }
        return out
    }

    /// The engine's refusal is a line the model can read and correct.
    private static func tracked(_ work: () throws -> [OpRecord]) throws -> [OpRecord] {
        do {
            return try work()
        } catch let ActionError.invalidArguments(_, reason) {
            throw TessToolError(reason)
        }
    }
}

/// Reads what Claude sends when nothing holds it to the shape: what is clear is taken (2 for "2", one name for a list of
/// one), and anything else is an error she can put right, never a blank or an empty list.
@MainActor
enum LooseInput {
    /// Words as sent, a number in plain digits, yes or no; nothing given is "".
    static func text(_ raw: Any?, _ key: String) throws -> String {
        switch raw {
        case nil, is NSNull: return ""
        case let words as String: return words
        case let value? where ToolInputCheck.isBool(value): return (value as? Bool) == true ? "yes" : "no"
        case let number as NSNumber:
            // Past these the digits come out as 1e+21, which would be read as 1.
            let digits = Int(exactly: number.doubleValue).map(String.init) ?? "\(number.doubleValue)"
            guard abs(number.doubleValue) < 1e12, !digits.contains("e") else { throw TessToolError("\(key) isn't a plain number") }
            return digits
        default: throw TessToolError("\(key) isn't text")
        }
    }

    /// A list or an object sent as JSON in a string is that list or object.
    static func opened(_ raw: Any?) -> Any? {
        guard let words = (raw as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              words.hasPrefix("[") || words.hasPrefix("{") else { return raw }
        return (try? JSONSerialization.jsonObject(with: Data(words.utf8))) ?? raw
    }

    private static func isNothing(_ raw: Any?) -> Bool {
        raw == nil || raw is NSNull || (raw as? String)?.allSatisfy(\.isWhitespace) == true
    }

    static func names(_ raw: Any?, _ key: String) throws -> [String] {
        let raw = opened(raw)
        if isNothing(raw) { return [] }
        let list = raw as? [Any] ?? (raw is String ? [raw as Any] : nil)
        guard let list else { throw TessToolError("\(key) is a list of names") }
        return try list.map { try text($0, key) }.filter { !$0.allSatisfy(\.isWhitespace) }
    }

    /// A list of objects; one alone is taken for a list of one when it holds one of `one`.
    static func objects(_ raw: Any?, _ key: String, one: [String]) throws -> [[String: Any]] {
        let raw = opened(raw)
        if isNothing(raw) { return [] }
        if let single = raw as? [String: Any], one.contains(where: { single[$0] != nil }) { return [single] }
        guard let list = raw as? [Any] else { throw TessToolError("\(key) is a list of objects") }
        return try list.map {
            guard let object = $0 as? [String: Any] else { throw TessToolError("\(key) is a list of objects") }
            return object
        }
    }

    /// Something sent under a name nothing reads would be lost without a word.
    static func only(_ keys: Set<String>, in args: [String: Any]) throws {
        for (key, value) in args.sorted(by: { $0.key < $1.key }) where !keys.contains(key) && !isNothing(value) {
            throw TessToolError("\(key) isn't one of its parts: \(keys.sorted().joined(separator: ", "))")
        }
    }
}
