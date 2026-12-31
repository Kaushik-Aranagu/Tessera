import SwiftUI
import TesseraCore

/// How a room's parts are drawn, from its look (`RoomKit.looks`): how big the numbers are, how much room is between
/// things and how the top one breathes. The defaults are the room as designed (sheet 357).
struct PartLook: Equatable, Sendable {
    /// The keystone's numerals: Outfit 64 light as designed.
    var numeral: CGFloat = 64
    /// Between a number and the name under it.
    var nameGap: CGFloat = 6
    var listRow: CGFloat = 48
    /// One breath of the top item, down and back; nil holds it still.
    var breath: Double? = 3.6

    static let designed = PartLook()

    init() {}

    init(_ look: [String: String]) {
        switch look["size"] {
        case "smaller": numeral = 52
        case "bigger": numeral = 72
        default: break
        }
        switch look["density"] {
        case "airy": (nameGap, listRow) = (12, 60)
        case "dense": (nameGap, listRow) = (2, 40)
        default: break
        }
        switch look["motion"] {
        case "still": breath = nil
        // Calmer is slower, never less: 7 s a breath.
        case "calm": breath = 7
        default: break
        }
    }

    /// The gap between a stack's children by the density trait ("tight" is what a room made before December says).
    static func gap(_ density: String?) -> CGFloat {
        switch density {
        case "airy": 16
        case "dense", "tight": 6
        default: 10
        }
    }

    /// The parts as this look shows them in a place this high: numbers and gaps that would leave the place go back to
    /// their designed size, and a list shows the rows that fit whole.
    func fitted(_ nodes: [PartNode], height: CGFloat) -> (nodes: [PartNode], look: PartLook) {
        if nodes.count == 1, case let .list(id, items) = nodes[0] {
            let rows = max(1, Int(height / listRow))
            return ([.list(id: id, items: Array(items.prefix(rows)))], self)
        }
        func fits(_ look: PartLook) -> Bool {
            nodes.map { PartLayout.extent($0, look: look) }.reduce(0, +) <= height
        }
        var look = self
        if !fits(look) {
            look.numeral = min(look.numeral, Self.designed.numeral)
        }
        if !fits(look) {
            look.nameGap = min(look.nameGap, Self.designed.nameGap)
            look.listRow = min(look.listRow, Self.designed.listRow)
        }
        return (nodes, look)
    }
}

/// A color word at the end of one of Claude's records ("Next|Fern|Dry|wine") is a color, never words to show.
enum RecordColor {
    static func take(from fields: inout [String]) -> Color? {
        guard fields.count > 1, let last = fields.last, RoomKit.colorRoles.contains(last) else { return nil }
        fields.removeLast()
        // Ink is what the words wear anyway.
        return last == "ink" ? nil : ChartRoomSummary.color(last)
    }
}

/// The room's own word for its small drawing (the `glyph` look): the two the kit draws, and two symbols.
enum LookGlyph {
    static func payload(_ look: String?, accent: Color) -> SlotPayload? {
        switch look {
        // The kit picks its drawing by the words it is given.
        case "can": .glyph(WidgetItem(id: "look.can", header: "Water", big: ""), color: accent)
        case "grove": .glyph(WidgetItem(id: "look.grove", header: "Grove", big: ""), color: accent)
        case let symbol? where ["leaf", "drop"].contains(symbol):
            .parts(PartTree(nodes: [.glyph(id: "look.\(symbol)", symbol: symbol)], accent: accent))
        default: nil
        }
    }
}

extension EnvironmentValues {
    @Entry var partLook = PartLook.designed
}
