import Foundation

/// How a set felt, in the live workout's own three words. It is his word and nothing more: it never becomes an RPE, so
/// it never moves an estimated max or makes a best. (Guesses of reps left are poor far from failure.)
public enum SetFelt: String, Codable, Sendable, CaseIterable {
    case easy, right, hard
}

/// Keeps his answer on a logged set, or takes it off with no answer.
public struct SayHowSetFelt: EngineAction {
    public static let descriptor = ActionDescriptor(
        name: "sayHowSetFelt", summary: "Keep how a set felt",
        parameters: [
            .init("set", .object, "The logged set"),
            .init("felt", .string, "easy, right or hard; leave out to take it off", required: false),
        ], isOfferedToModel: false
    )

    public var set: UUID
    public var felt: SetFelt?

    public init(set: UUID, felt: SetFelt?) {
        self.set = set
        self.felt = felt
    }

    public func apply(_ transaction: inout Transaction) throws {
        let set = try transaction.object(set, is: .set)
        try transaction.set("felt", to: felt.map { .choice($0.rawValue) }, on: set)
    }

    public func summary(in _: ObjectStore) -> String {
        felt.map { "Felt \($0.rawValue)" } ?? "Took off how it felt"
    }
}

@MainActor
public extension TrainingLedger {
    /// How a logged set felt, when he said.
    func felt(_ set: LoggedSet) -> SetFelt? {
        store.object(id: set.id).flatMap { store.value("felt", of: $0)?.stringValue }.flatMap(SetFelt.init(rawValue:))
    }

    /// A session he called easy: his last answer was "easy", none was "hard", and every set at the top weight reached
    /// the bottom of the rep range.
    internal func wasEasy(_ session: Session, low: Int) -> Bool {
        let answers = session.sets.compactMap(felt)
        guard answers.last == .easy, !answers.contains(.hard), let top = session.sets.map(\.weight).max(), top > 0
        else { return false }
        return session.sets.filter { $0.weight >= top - 0.001 }.allSatisfy { Int($0.reps.rounded()) >= low }
    }
}
