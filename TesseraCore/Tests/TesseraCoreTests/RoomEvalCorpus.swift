import Foundation
@testable import TesseraCore

/// R1's eval (spec section 7), 21 sentences: Design's twelve board sentences (sheet 359) plus nine more covering colors,
/// order, density, doors, cards and an action word. Each has the room it starts from, the shape a right answer has, and a
/// golden patch (what a correct model says) that the offline test checks against the validator and the shape.
@MainActor
enum RoomEvalCorpus {
    struct Shape: Equatable {
        var op: String
        var kind: String?
        var place: String?
        var trait: String?
        /// Words its props must have.
        var holding: String?
    }

    struct Case {
        var sentence: String
        /// Parts the starting room lacks (so the sentence has something to add).
        var without: [String] = []
        var blank = false
        var expect: [Shape]
        /// Another answer that is as right, shape by shape.
        var orElse: [Shape] = []
        /// The sentence adds; nothing already in the room may be changed or taken out.
        var onlyAdds = false
        /// An answer in words that is as right: it names one of these.
        var words: [String] = []
        /// What he said just before, for a sentence that goes on from it.
        var before: String?
        var golden: [RoomPatch.Step]
        /// Makes the starting room one where the sentence has something to change.
        var arrange: (inout RoomDocument) -> Void = { _ in }
    }

    /// Everything the widget holds in the starting room.
    static let widget = ["row", "next", "both", "top", "list"]
    static let threeCards = ["Thirstiest|Orchid|Water it first|Ice cubes, not a pour",
                             "Next|Monstera|When the top inch is dry|Turn it once a week",
                             "Repot|Basil|It has outgrown its pot|Pinch the flowers off"]

    static func cards(_ count: Int) -> [String: RawJSON] {
        ["cards": .array(threeCards.prefix(count).map { .string($0) })]
    }

    static func add(_ id: String, _ kind: String, _ place: String, _ props: [String: RawJSON] = [:],
                    bind: String? = nil) -> RoomPatch.Step
    {
        RoomPatch.Step(op: "add", id: id, kind: kind, place: place, props: props, bind: bind)
    }

    static func look(_ trait: String, _ value: String) -> RoomPatch.Step {
        RoomPatch.Step(op: "look", trait: trait, value: value)
    }

    static func start(_ item: Case) -> RoomDocument {
        if item.blank {
            return RoomDocument(name: "Chart room")
        }
        var document = RoomFixture.chart
        document.parts.removeAll { item.without.contains($0.id) }
        // Where he sees it: a room never draws what sits on its page.
        for index in document.parts.indices where document.parts[index].id == "list" {
            document.parts[index].place = "widget"
        }
        if item.without.contains("water") {
            document.reach = []
        }
        item.arrange(&document)
        return document
    }

    static let cases: [Case] = [
        Case(sentence: "Make this my plant room", blank: true,
             expect: [Shape(op: "add", kind: "title", place: "title")],
             golden: [add("title", "title", "title", ["text": .string("Plants")])]),
        Case(sentence: "Put them on the keystone by when I last watered", without: ["row", "both", "top"],
             expect: [Shape(op: "add", kind: "row", place: "keystone")],
             golden: [add("row", "row", "keystone", ["big": .string("waterEvery"), "small": .string("title"),
                                                     "sort": .string("-daysSince(lastWatered)"), "max": .number(4)],
                          bind: "Plant")]),
        Case(sentence: "Glow the thirstiest one", without: ["top"], expect: [Shape(op: "add", kind: "top")],
             golden: [add("top", "top", "widget", ["on": .string("row"), "field": .string("lastWatered")])]),
        Case(sentence: "Let me mark one watered", without: ["water"],
             expect: [Shape(op: "grant"), Shape(op: "add", kind: "actionWord", place: "actionWord")],
             golden: [RoomPatch.Step(op: "grant", reach: "write Plant.lastWatered"),
                      add("water", "actionWord", "actionWord", ["verb": .string("Watered"),
                                                                "does": .string("write Plant.lastWatered")],
                          bind: "Plant")]),
        Case(sentence: "Under the title, show what's thirsty, what's due this week, and light", without: ["need"],
             expect: [Shape(op: "add", kind: "lines", place: "needs")],
             golden: [RoomPatch.Step(op: "set", id: "line",
                                     props: ["words": .array([.string("Thirsty"), .string("This week")])]),
                      add("need", "lines", "needs",
                          ["windows": .array([.string("{top} first|Last watered {lastWatered}"),
                                              .string("{count} plants to look at")])], bind: "Plant")]),
        Case(sentence: "Put the thirstiest plant in the widget with how to water it", without: widget,
             expect: [Shape(op: "add", kind: "list", place: "widget")],
             golden: [add("next", "list", "widget", ["big": .string("waterEvery"), "small": .string("title"),
                                                     "sort": .string("-daysSince(lastWatered)"), "max": .number(1)],
                          bind: "Plant")]),
        Case(sentence: "Then the monstera, then the basil, which needs repotting", without: widget,
             expect: [Shape(op: "set")], orElse: [Shape(op: "add", kind: "list", place: "widget")],
             before: "Put the thirstiest plant in the widget with how to water it",
             golden: [RoomPatch.Step(op: "set", id: "next", props: cards(3))],
             arrange: { $0.parts.append(RoomPart(id: "next", kind: "list", place: "widget", props: cards(1))) }),
        Case(sentence: "Fill the widget with three plant cards, each with why it's there, its name and a line about it",
             without: widget, expect: [Shape(op: "add", kind: "list", place: "widget")],
             golden: [add("cards", "list", "widget", cards(3))]),
        Case(sentence: "Use the watering can for the first two", expect: [Shape(op: "look", trait: "glyph")],
             golden: [look("glyph", "can")]),
        Case(sentence: "A door for each plant, with when I last watered it", without: ["doors"],
             expect: [Shape(op: "add", kind: "doors", place: "dial")],
             golden: [add("doors", "doors", "dial", ["summary": .string("lastWatered")], bind: "Plant")]),
        Case(sentence: "Say how often and where each one sits", expect: [Shape(op: "set")],
             golden: [RoomPatch.Step(op: "set", id: "doors", props: ["summary": .string("waterEvery")])]),
        Case(sentence: "Keep a Say word to change things", expect: [Shape(op: "look", trait: "say")],
             golden: [look("say", "kept")]),
        // Teal isn't one of the room's colors: the nearest one, set or offered, is right.
        Case(sentence: "Make it teal", expect: [Shape(op: "look", trait: "color")],
             words: RoomKit.colorRoles.filter { !["ink", "inkSoft", "slate"].contains($0) }, golden: [look("color", "olive")],
             arrange: { $0.color = "slate" }),
        Case(sentence: "Make this calmer", expect: [Shape(op: "look", trait: "motion")],
             golden: [look("motion", "calm")], arrange: { $0.look["motion"] = nil }),
        Case(sentence: "Give it more room", expect: [Shape(op: "look", trait: "density")],
             golden: [look("density", "airy")], arrange: { $0.look["density"] = nil }),
        Case(sentence: "Sort the list by how long since I watered", without: ["row", "next", "both", "top"],
             expect: [Shape(op: "set")],
             golden: [RoomPatch.Step(op: "set", id: "list", props: ["sort": .string("-daysSince(lastWatered)")])],
             arrange: { room in
                 for index in room.parts.indices where room.parts[index].id == "list" {
                     room.parts[index].props["sort"] = .string("title")
                 }
             }),
        Case(sentence: "Move the days apart to the widget", without: ["days", "pair"] + widget,
             expect: [Shape(op: "move", place: "widget")], orElse: [Shape(op: "set", place: "widget")],
             golden: [RoomPatch.Step(op: "move", id: "soon", place: "widget", index: 0)]),
        Case(sentence: "Take the glyph off", expect: [Shape(op: "remove")],
             orElse: [Shape(op: "look", trait: "glyph")],
             golden: [RoomPatch.Step(op: "remove", id: "leaf")]),
        Case(sentence: "Show how many plants I have", without: ["days", "pair"],
             expect: [Shape(op: "add", kind: "line", place: "caption", holding: "{count}")],
             // The keystone has a number already, so the caption is the better place; beside it is fine too.
             orElse: [Shape(op: "add", kind: "number", place: "keystone")], onlyAdds: true,
             golden: [add("many", "line", "caption", ["text": .string("{count} plants")], bind: "Plant")],
             arrange: { room in
                 // The sentence under the title says how many already.
                 for index in room.parts.indices where room.parts[index].id == "line" {
                     room.parts[index].props["text"] = .string("The {top} is thirsty")
                 }
             }),
        Case(sentence: "A leaf at the top left", without: ["leaf"],
             expect: [Shape(op: "add", kind: "glyph", place: "glyph")],
             golden: [add("leaf", "glyph", "glyph", ["symbol": .string("leaf"), "color": .string("sage")])]),
        Case(sentence: "Stop moving", expect: [Shape(op: "look", trait: "motion")], golden: [look("motion", "still")]),
    ]

    /// Whether words are as right an answer as a change: she offers one of the case's own.
    static func matches(words said: String, _ item: Case) -> Bool {
        let said = Set(said.lowercased().split { !$0.isLetter }.map(String.init))
        return item.words.contains { said.contains($0.lowercased()) }
    }

    /// Whether a patch has every shape the case expects (an unset field is a don't-care).
    static func matches(_ patch: RoomPatch, _ item: Case) -> Bool {
        if item.onlyAdds, patch.ops.contains(where: { ["set", "remove", "move"].contains($0.op) }) {
            return false
        }
        return has(item.expect, in: patch) || !item.orElse.isEmpty && has(item.orElse, in: patch)
    }

    private static func has(_ shapes: [Shape], in patch: RoomPatch) -> Bool {
        shapes.allSatisfy { shape in
            patch.ops.contains { step in
                guard step.op == shape.op else { return false }
                if let kind = shape.kind, step.kind.flatMap({ RoomKit.kind($0)?.name }) != kind {
                    return false
                }
                if let place = shape.place, step.place != place {
                    return false
                }
                if let trait = shape.trait, step.trait != trait {
                    return false
                }
                if let words = shape.holding, !RoomDocument.text(step.props ?? [:]).contains(words) {
                    return false
                }
                return true
            }
        }
    }
}
