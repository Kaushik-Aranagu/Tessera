import Foundation
import TesseraCore

// Where the bar's facts come from: Core's `tonightLifts`, for the workout or routine the Today page is about.

@MainActor
extension DeckBarFacts {
    static func load(model: AppModel, day: TrainingDay, now: Date, unit: MassUnit = Format.unit) -> DeckBarFacts {
        switch day {
        case let .done(name, next):
            return DeckBarFacts(title: "\(name) done", detail: next.map { "\($0) is next" } ?? "")
        case let .rest(next, _):
            return DeckBarFacts(title: "Rest today", detail: next.map { "\($0) is next" } ?? "")
        case .nothing:
            return DeckBarFacts(title: "No plan yet", detail: "Pick a routine to load the bar")
        case let .ready(name, _, _), let .running(name, _):
            guard name != ObjectPrivacy.routineLabel, let source = DeckPages.todaySource(model: model, now: now)
            else { return DeckBarFacts(title: name) }
            // Once a set could be logged, the weight belongs to the workout's own screen.
            let isStarted = model.session != nil || model.store.value("startedAt", of: source)?.dateValue != nil
            let lifts = model.ledger.tonightLifts(of: source, unit: unit)
                .map { DeckBarLift($0, unit: unit, canChange: !isStarted) }
            return lifts.isEmpty ? DeckBarFacts(title: name) : DeckBarFacts(lifts: lifts)
        }
    }
}

extension DeckBarLift {
    init(_ lift: TonightLift, unit: MassUnit, canChange: Bool) {
        let kind = Kind(lift.equipment)
        let most = max(kind.most(unit), (lift.planned ?? 0) + (unit == .pounds ? 50 : 20))
        self.init(
            id: lift.id, exercise: lift.exercise, name: lift.name, kind: kind,
            planned: kind == .body ? nil : lift.planned, last: lift.last,
            sets: max(lift.sets, 1), reps: lift.reps,
            loads: kind == .body ? [] : lift.loads.filter { $0 > 0 && $0 <= most + 0.001 }.compactMap { weight in
                guard kind == .bar else { return Load(weight: weight) }
                return lift.platesPerSide(weight).map { Load(weight: weight, side: $0) }
            },
            unit: unit, canChange: canChange
        )
    }
}

extension DeckBarLift.Kind {
    init(_ equipment: EquipmentKind?) {
        self = switch equipment {
        case .barbell, .ezBar, .smith: .bar
        case .dumbbell, .kettlebell: .dumbbell
        case .machine, .cable: .stack
        case .bodyweight, .band, nil: .body
        }
    }

    /// The most a drag goes to, unless he already plans more.
    func most(_ unit: MassUnit) -> Double {
        switch self {
        case .bar: unit == .pounds ? 405 : 185
        case .dumbbell: unit == .pounds ? 120 : 55
        case .stack: unit == .pounds ? 300 : 135
        case .body: 0
        }
    }
}
