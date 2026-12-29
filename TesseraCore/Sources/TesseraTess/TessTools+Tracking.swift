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
                + "he already told you, in one go. Only for something none of his kinds and none of the app's rooms "
                + "already keeps",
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
        try ChangeKeeps(kind: args.string("kind"), add: fields(args["add"]), out: args["out"] as? [String] ?? [],
                        back: args["back"] as? [String] ?? [],
                        rename: (args["rename"] as? [[String: Any]] ?? []).map {
                            try .init($0.string("field"), to: $0.string("name"))
                        }, sentence: sentence)
    }

    private static func fields(_ raw: Any?) throws -> [TrackedField] {
        try (raw as? [[String: Any]] ?? []).map { raw -> TrackedField in
            guard let kind = try FieldKind(rawValue: raw.string("kind")) else {
                throw TessToolError("a field's kind is wrong")
            }
            return try TrackedField(name: raw.string("name"), kind: kind, unit: raw["unit"] as? String,
                                    options: raw["options"] as? [String] ?? [],
                                    reads: (raw["reads"] as? String).flatMap(TrackedField.Reads.init) ?? .none,
                                    word: raw["word"] as? String)
        }
    }

    static func startTrackingAction(_ args: [String: Any], sentence: String?) throws -> StartTracking {
        let shape = try TrackedShape(rawValue: args.string("shape"))
        guard let shape else { throw TessToolError("shape is things or entries") }
        let fields = try fields(args["fields"])
        let first = try (args["first"] as? [[String: Any]] ?? []).map { raw in
            try TrackedEntry(title: raw["title"] as? String ?? "", values: values(raw["values"]))
        }
        return try StartTracking(kind: args.string("kind"), title: args.string("title"), shape: shape, fields: fields,
                                 first: first, glyph: args["glyph"] as? String, color: args["color"] as? String,
                                 sentence: sentence)
    }

    static func logThingAction(_ args: [String: Any], sentence: String? = nil) throws -> LogThing {
        try LogThing(kind: args.string("kind"), thing: args["thing"] as? String ?? "", values: values(args["values"]),
                     sentence: sentence)
    }

    private static func values(_ raw: Any?) throws -> [String: String] {
        var out: [String: String] = [:]
        for pair in raw as? [[String: Any]] ?? [] {
            out[try pair.string("field")] = pair["value"] as? String ?? ""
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
