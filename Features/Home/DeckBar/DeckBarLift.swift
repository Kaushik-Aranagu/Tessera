import Foundation
import TesseraCore

/// One of tonight's lifts as the Deck's centerpiece shows it (sheet 407), every weight in his unit. Plain values.
struct DeckBarLift: Identifiable, Equatable {
    /// What he lifts it with, which decides the drawing.
    enum Kind: Equatable {
        /// A bar with plates.
        case bar
        /// A dumbbell or a kettlebell, one weight.
        case dumbbell
        /// A machine or a cable: a pin in a stack.
        case stack
        /// Pull-ups, dips, bands: nothing to load, so the number is the reps.
        case body
    }

    /// A weight he can really load, and what goes on one side of the bar for it (empty for everything but a bar).
    struct Load: Equatable {
        var weight: Double
        var side: [Double] = []
    }

    /// The routine's slot, or the entry of a workout already made for tonight.
    let id: UUID
    var exercise: UUID
    var name: String
    var kind: Kind
    var planned: Double?
    /// His first set last time, which tonight's weight is told against; nil the first time.
    var last: Double?
    var sets: Int
    var reps: Int
    /// Every weight he can load, lightest first.
    var loads: [Load] = []
    var unit: MassUnit
    /// Whether a drag may change tonight's weight (not once the workout is under way).
    var canChange = true

    /// The place in `loads` nearest a weight.
    func index(nearest weight: Double) -> Int {
        loads.indices.min { abs(loads[$0].weight - weight) < abs(loads[$1].weight - weight) } ?? 0
    }
}

/// What the centerpiece shows: tonight's lifts, or a bare bar with two lines when there are none.
struct DeckBarFacts: Equatable {
    var lifts: [DeckBarLift] = []
    var title = ""
    var detail = ""
}

/// The piece's words. No full stops, no streaks.
enum DeckBarWords {
    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0 ... 2)))
    }

    /// "45, 25 a side", "2 x 45, 5 a side", "just the bar".
    static func side(_ plates: [Double]) -> String {
        guard !plates.isEmpty else { return "just the bar" }
        var runs: [(plate: Double, count: Int)] = []
        for plate in plates {
            if runs.last?.plate == plate {
                runs[runs.count - 1].count += 1
            } else {
                runs.append((plate, 1))
            }
        }
        return runs.map { $0.count > 1 ? "\($0.count) x \(number($0.plate))" : number($0.plate) }
            .joined(separator: ", ") + " a side"
    }

    /// The small line under the lift's name. A plan the plates can't make exactly says what the plates shown weigh.
    static func under(_ lift: DeckBarLift, weight: Double, load: DeckBarLift.Load?) -> String {
        switch lift.kind {
        case .bar:
            if let load, abs(load.weight - weight) > 0.01 {
                "\(number(load.weight)) on the bar"
            } else {
                side(load?.side ?? [])
            }
        case .dumbbell: "each"
        case .stack: "on the stack"
        case .body: lift.sets == 1 ? "1 set" : "\(lift.sets) sets"
        }
    }

    /// The caption: tonight against last time.
    static func against(_ weight: Double, last: Double?, unit: MassUnit) -> String {
        guard let last else { return "First time for this one" }
        let change = weight - last
        guard abs(change) > 0.01 else { return "Same as last time" }
        return "\(number(abs(change))) \(unit.symbol) \(change > 0 ? "more" : "less") than last time"
    }

    /// "Bench Press, 190 lb": the line that carries the Undo, short enough to stand in one line beside it.
    static func changed(_ name: String, to weight: Double, unit: MassUnit) -> String {
        "\(name), \(number(weight)) \(unit.symbol)"
    }

    static func spoken(_ lift: DeckBarLift, weight: Double, load: DeckBarLift.Load?) -> String {
        guard lift.kind != .body else { return "\(lift.sets) sets of \(lift.reps)" }
        let unit = lift.unit == .pounds ? "pounds" : "kilograms"
        return "\(number(weight)) \(unit), \(under(lift, weight: weight, load: load)), "
            + against(weight, last: lift.last, unit: lift.unit).lowercased()
    }
}
