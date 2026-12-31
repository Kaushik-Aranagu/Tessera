import Foundation

// The Chart room's kit (R1, docs/design/tess-built-rooms/r1-spec.md section 3): the twelve kinds of part a room can
// hold, the places each may sit in, the props each takes, and the limits the validator holds a patch to. Builder A
// draws the kinds; Core only names and checks them. The kit description that goes to the model is generated from
// this table, so a kind added here reaches the model and the validator at once.

public enum RoomKit {
    public struct Kind: Sendable, Equatable {
        public let name: String
        /// The shell places this kind may sit in (`Place` raw values).
        public let places: [String]
        /// The prop keys it takes, and nothing else.
        public let props: [String]
        /// One line for the model.
        public let summary: String
    }

    public nonisolated static let kinds: [Kind] = [
        Kind(name: "title", places: ["title"], props: ["text", "color"], summary: "The room's title, 40 pt"),
        Kind(name: "line", places: ["switcher", "caption", "page"], props: ["text", "color", "words"],
             summary: "One sentence, or static words; {count}, {top} (the name of the first one) and {fieldKey} fill in from "
                 + "the bound class, and a date reads as how long ago, like 6 days ago"),
        Kind(name: "lines", places: ["needs", "caption", "page"], props: ["lines", "windows"],
             summary: "Up to two short lines. For a switcher line with words: windows, one record for each word in the same "
                 + "order, a|b, its two lines. Both fill in like a line when the part has its class"),
        Kind(name: "number", places: ["keystone", "widget", "page"], props: ["label", "unit", "field", "agg", "way", "span", "pick", "out"],
             summary: "One big number from the bound class: agg is count, sum, avg, min, max or latest, or days since a "
                 + "date. way block fills the keystone with it, its unit and pick, a second field; span today counts today; "
                 + "out lists fields he took out, and only changeKeeps changes it"),
        Kind(name: "row", places: ["keystone", "widget"], props: ["big", "small", "sort", "max"],
             summary: "A ranked row of numerals over names, at most 4"),
        Kind(name: "list", places: ["widget", "page"], props: ["big", "small", "sort", "max", "cards", "way"],
             summary: "A ranked list, or with way latest the last one's details line by line: big field, small field, "
                 + "sort, max rows; cards are static records, why it is here|its name|a line about it|a smaller line|color"),
        Kind(name: "stack", places: ["keystone", "widget"], props: ["children", "axis", "gap"],
             summary: "Layout only: child part ids in the same place, axis h or v"),
        Kind(name: "grid", places: ["keystone", "widget"], props: ["children", "columns"],
             summary: "Layout only: child part ids in the same place, 2 to 4 columns"),
        Kind(name: "glyph", places: ["glyph"], props: ["symbol", "color"],
             summary: "An SF Symbol from the vetted list"),
        Kind(name: "doors", places: ["dial", "doorSummary"], props: ["doors", "summary"],
             summary: "Doors bound to a class (one per object; summary is the field its line reads), or a list of {name, bind} or static records a|b|c"),
        Kind(name: "actionWord", places: ["actionWord"], props: ["verb", "object", "does"],
             summary: "A hold-to-do word; does is one field write, e.g. write Plant.lastWatered"),
        Kind(name: "top", places: ["keystone", "widget", "page"], props: ["on", "field"],
             summary: "Modifier: highlights the top item of the row or list named by on, ranked by field"),
    ]

    public nonisolated static func kind(_ name: String) -> Kind? {
        kinds.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// The shell places a room can fill, in the order the shell draws them.
    public nonisolated static let places = [
        "title",
        "switcher",
        "needs",
        "keystone",
        "caption",
        "widget",
        "glyph",
        "dial",
        "doorSummary",
        "page",
        "actionWord",
    ]
    /// Places a part may name that a room itself never draws: "page" is for the page of one of his things (`PatchPage`),
    /// and the words beside the doors come from the doors part. Claude isn't offered them, and a change there is refused.
    public nonisolated static let unseen: Set<String> = ["page", "doorSummary"]
    /// Where each place is, as he sees it.
    public nonisolated static let front = "Where each place is on the front of the room, from the top: title is its name; "
        + "switcher is the sentence under the name; needs is two short lines beside that; keystone is the big picture in "
        + "the middle; caption is the line under the keystone; widget is under the caption, what he swipes through one "
        + "card at a time; glyph is the small drawing beside the widget; dial is the doors, at the lower right; "
        + "actionWord is the word at the foot. When he names a place, use that place."
    /// Places that hold exactly one part.
    public nonisolated static let singleOccupantPlaces: Set<String> = ["title", "glyph", "actionWord"]
    public nonisolated static let maxParts = 24
    public nonisolated static let maxText = 80
    public nonisolated static let maxRows = 12
    /// A static record (a|b|c with | between its parts) holds 120 characters, each part 80.
    public nonisolated static let maxRecord = 120
    /// Props whose strings are records or lists of words, not single lines.
    public nonisolated static let recordProps: Set<String> = ["words", "windows", "cards", "doors"]
    /// Traits a room's look takes beyond the studio's LookCatalog: the room's own glyph set, its Say word, and the way
    /// a row is drawn.
    public nonisolated static let roomTraits: [String: Set<String>] = [
        "glyph": ["can", "leaf", "grove", "drop", "on", "off"], "say": ["kept", "off"], "way": ["row", "one", "ladder"],
    ]
    /// What a room's look really changes beyond its color, with what each does, as Claude is told it. The app draws these
    /// (`PartLook`, `DocumentRoom.glyph`); any other trait would be said to be set with nothing to see, so it is refused.
    public nonisolated static let looks: [(name: String, values: [String], does: String)] = [
        ("density", ["airy", "designed", "dense"], "how much room is between things; more room or less crowded is airy"),
        ("size", ["smaller", "designed", "bigger"], "how big the numbers are, never the space between things"),
        ("motion", ["still", "calm", "designed"], "how the top one breathes; calmer is calm, stop moving is still"),
        ("glyph", ["can", "leaf", "grove", "drop", "on", "off"], "the small drawing beside the widget, one for the whole "
            + "room: can is a watering can, on follows the card's words, off shows none"),
        ("say", ["kept"], "the word Say at the foot, which he taps to change things; it always stays there, so for keeping "
            + "it send kept"),
    ]

    public nonisolated static func look(_ name: String) -> (name: String, values: [String], does: String)? {
        looks.first { $0.name == name }
    }

    /// Whether a look changes anything he sees in this room as it stands. A room with nothing in it yet takes any.
    public nonisolated static func shows(_ look: String, in document: RoomDocument) -> Bool {
        guard ["density", "size", "motion"].contains(look), !document.parts.isEmpty else { return true }
        let seen = document.parts.filter { !unseen.contains($0.place) }
        let ranked = seen.filter {
            ["row", "list"].contains($0.kind) && $0.props["cards"] == nil && $0.text("way") != "latest"
        }
        let numbers = seen.filter { $0.kind == "number" && $0.text("way") != "block" }
        return switch look {
        case "motion": !ranked.isEmpty && document.parts.contains { $0.kind == "top" }
        case "size": !numbers.isEmpty || ranked.contains { $0.kind == "row" }
        default: !numbers.isEmpty || !ranked.isEmpty || seen.contains { $0.kind == "stack" }
        }
    }

    /// What to call for a sentence that is easy to take for another.
    public nonisolated static let howTo = """
        How some sentences are meant:
        - "Let me mark one watered", or any word he wants to tap to note something: he asks for the word at the foot, and \
        nothing happened yet, so never ask which one. In one call grant write Kind.field and add an actionWord whose does \
        is that same write, bound to its class.
        - "Them", "each one" or "by" something, such as "put them on the keystone by when I last watered": his things one \
        by one in that order. That is a row on the keystone or a list in the widget with a sort, never a number.
        - How many he has is one count: a number on the keystone when nothing is there, else a line in the caption with \
        {count}.
        - "Show how many" or "show" anything adds a part. What is already in the room stays: never change or remove a part \
        he didn't name to make place for it.
        - Several things "under the title": set the switcher line's words to them, one or two words each, and the needs \
        windows to one record for each. You don't know what his things hold, so never make that up: bind the part and use \
        {top}, {count} or {fieldKey}. These are words only, never a color.
        - When his kinds keep nothing about one of the things he names, do all the others in this answer and call cantDo \
        for that one: "say how often and where each one sits" sets the doors' summary to how often, and where is for \
        cantDo. Its part names just that thing in his words, six words at most and no reason, such as: show the light.
        - A color that isn't one of the roles: send the word he said as the color. The app offers him the nearest one.
        """
    /// A room shows three to four colors; counted in color roles.
    public nonisolated static let maxColors = 4
    /// Theme color roles only, never hex: ink and its softer self, the wine of a warning, slate (the Chart room's own),
    /// and each app's accent. Ember and cobalt are Tess's and never a room's or a part's.
    public nonisolated static let colorRoles = ["ink", "inkSoft", "wine", "slate", "ochre", "sage", "violet", "olive",
                                                "dusk", "rain"] + madeColors
    /// The colors a thing he makes may take (sheet 397), in the order a free one is given.
    public nonisolated static let madeColors = ["brown", "indigo", "pine", "brick", "magenta", "leaf"]
    /// Roles that are Tess's: a request for one gets a refusal with slate offered.
    public nonisolated static let tessRoles: Set<String> = ["ember", "cobalt"]
    /// The vetted SF Symbols a glyph part may name.
    public nonisolated static let glyphs = [
        "leaf", "drop", "flame", "bolt", "heart", "star", "moon", "sun.max", "cloud.rain", "figure.walk",
        "dumbbell", "fork.knife", "cup.and.saucer", "book", "pencil", "checklist", "calendar", "clock", "chart.bar",
        "chart.line.uptrend.xyaxis", "bed.double", "cart", "house", "sparkles",
    ]
    /// The money classes, the one list every wall reads: a room can never write them, Tess never names them.
    public nonisolated static let moneyClassKeys: [SystemCatalog.Key] = [
        .pool, .inflow, .poolMove, .spend, .rateNote, .bill, .debt, .moneyIndex,
    ]
    /// Functions a sort may wrap a field in.
    public nonisolated static let sortFunctions = ["daysSince"]
    public nonisolated static let aggregates = ["count", "sum", "avg", "min", "max", "latest", "days"]

    /// What the model reads: the kit, generated from the table above.
    public nonisolated static var description: String {
        var lines = ["Parts (kind: places; props; what it is):"]
        for kind in kinds {
            let places = kind.places.filter { !unseen.contains($0) }
            lines.append("- \(kind.name): \(places.joined(separator: ", ")); \(kind.props.joined(separator: ", ")); "
                + kind.summary)
        }
        lines.append(front)
        lines.append("Single-occupant places: \(singleOccupantPlaces.sorted().joined(separator: ", ")).")
        lines.append("At most \(maxParts) parts, \(maxText) characters a line, no full stop at the end of a line.")
        lines.append("Colors are roles only: \(colorRoles.joined(separator: ", ")); at most \(maxColors) in use.")
        lines.append("Glyph symbols: \(glyphs.joined(separator: ", ")).")
        lines.append("Looks: " + looks.map { "\($0.name) (\($0.values.joined(separator: ", "))): \($0.does)" }
            .joined(separator: "; ") + ".")
        lines.append(howTo)
        return lines.joined(separator: "\n")
    }
}
