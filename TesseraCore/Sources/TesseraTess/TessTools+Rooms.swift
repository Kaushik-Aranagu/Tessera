import Foundation
import TesseraCore

/// The strict `patchRoom` tool (Chart room R1 spec section 2): one sentence's change to a room, as ops on named parts.
/// Every field is required so the schema stays strict and small (an empty string or -1 means "not given", which keeps
/// the union count down); `props` carries a JSON object as text, since a strict schema cannot hold free keys. The
/// validator runs inside the action, and a refusal comes back to the model as the error line, once: the second
/// refusal is shown to him.
@MainActor
extension TessTools {
    static var patchRoom: Tool {
        let step = TessSchema.object([
            ("op", .choice(["add", "set", "remove", "move", "look", "grant"], "What to do to the room")),
            ("id", .string("The part's id, for add, set, remove and move; empty otherwise")),
            ("kind", .string("The kind of part for add, as said; empty otherwise")),
            ("place", .string("The place for add and move; empty otherwise")),
            ("props", .string("The part's props as one JSON object, e.g. {\"text\":\"Plants\"}; empty for none")),
            ("bind", .string("The class whose objects the part shows, e.g. Plant; empty for none")),
            ("trait", .string("For look: the trait, or color; empty otherwise")),
            ("value", .string("For look: its value; empty otherwise")),
            ("reach", .string("For grant: what the room may do, e.g. write Plant.lastWatered; empty otherwise")),
            ("index", .integer("For move: where in the place, from 0; -1 otherwise")),
        ])
        return Tool(
            name: "patchRoom",
            description: "Change the Chart room he talks to: add, set, remove or move its parts, change its look, "
                + "or ask for what it may do. Plan in plain words first, then call this once.",
            input: .object([("room", .string("The room's name, e.g. Chart room")),
                            ("say", .string("What to say when it is set, no full stop, e.g. Plants, set")),
                            ("ops", .array(step))])
        ) { args, call in
            let room = try args.string("room")
            let say = try args.string("say")
            let steps = try Self.roomSteps(args["ops"])
            let patch = RoomPatch(room: room, say: say, ops: steps)
            switch try RoomPatcher.apply(patch, sentence: say, engine: call.engine, pending: call.pending) {
            case let .applied(record, _):
                return [record]
            case let .refused(refusal, queued):
                if let queued {
                    return [queued]
                }
                // The line goes back to the model for one retry; Tess shows the second.
                throw TessToolError(refusal.line)
            }
        }
    }

    /// The steps of a call. The room job sends this tool without strict, so nothing about their shape is promised: a
    /// step that can't be read, or that would change nothing, is an error, never a change that says it is set.
    static func roomSteps(_ raw: Any?) throws -> [RoomPatch.Step] {
        guard let list = raw as? [Any], !list.isEmpty else { throw TessToolError("ops is empty") }
        return try list.map {
            guard let step = $0 as? [String: Any] else { throw TessToolError("each of ops is an object with an op") }
            return try roomStep(step)
        }
    }

    static func roomStep(_ raw: [String: Any]) throws -> RoomPatch.Step {
        func text(_ key: String) throws -> String? {
            guard let value = raw[key], !(value is NSNull) else { return nil }
            guard let words = value as? String else { throw TessToolError("\(key) isn't text") }
            let trimmed = words.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        guard let op = try text("op") else { throw TessToolError("op is missing") }
        var props: [String: RawJSON]?
        // Without strict she may send the object itself, which says the same.
        let sent = raw["props"] as? [String: Any]
        if let json = try sent.map({ try String(decoding: JSONSerialization.data(withJSONObject: $0), as: UTF8.self) })
            ?? text("props")
        {
            guard let decoded = try? JSONDecoder().decode([String: RawJSON].self, from: Data(json.utf8)) else {
                throw TessToolError("props isn't a JSON object")
            }
            props = decoded
        }
        // `exactly`, as a number too big for an Int would crash.
        let index = (raw["index"] as? Int) ?? (raw["index"] as? Double).flatMap { Int(exactly: $0) }
        let step = try RoomPatch.Step(op: op, id: text("id"), kind: text("kind"), place: text("place"), props: props,
                                      bind: text("bind"), trait: text("trait"), value: text("value"),
                                      reach: text("reach"), index: (index ?? -1) >= 0 ? index : nil)
        if op == "set", (props ?? [:]).isEmpty, step.kind == nil, step.place == nil, step.bind == nil {
            throw TessToolError("a set needs props, a kind, a place or a bind")
        }
        return step
    }
}
