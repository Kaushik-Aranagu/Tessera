import Foundation

/// Everything he changed in one round of "Change" on a routine, as one action with one Undo ("Push A, changed").
/// The edits run in order. If one can't be done, none of them is.
public struct ChangeRoutine: EngineAction {
    public enum Edit: Codable, Sendable {
        /// Sets, reps, rest, rule or next weight of a lift already in it.
        case edit(EditSlot)
        /// A new lift with its numbers, at a position (0-based), else last.
        case add(AddSlot, toIndex: Int?)
        case remove(RemoveSlot)
        case move(MoveSlot)
        case swap(SwapSlotExercise)
        case rename(String)
    }

    public static let descriptor = ActionDescriptor(
        name: "changeRoutine",
        summary: "Change a routine's lifts, numbers, order and name in one go",
        parameters: [
            .init("routine", .object, "The routine"),
            .init("edits", .json, "The changes, in order"),
        ],
        isOfferedToModel: false
    )

    public var routine: UUID
    public var edits: [Edit]

    public init(routine: UUID, edits: [Edit]) {
        self.routine = routine
        self.edits = edits
    }

    /// The lifts it added, in the order they were asked for.
    public func apply(_ transaction: inout Transaction) throws -> [ObjectRecord] {
        let routine = try transaction.object(routine, is: .routine)
        guard !edits.isEmpty else { throw refusal("nothing to change") }
        var added: [ObjectRecord] = []
        for edit in edits {
            switch edit {
            case let .edit(change):
                try own(change.slot, of: routine, transaction)
                try change.apply(&transaction)
            case let .add(new, index):
                guard new.routine == routine.id else { throw refusal("a new lift belongs to another routine") }
                let slot = try new.apply(&transaction)
                try MoveSlot(slot: slot.id, toIndex: index ?? Int.max).apply(&transaction)
                added.append(slot)
            case let .remove(gone):
                try own(gone.slot, of: routine, transaction)
                try gone.apply(&transaction)
            case let .move(move):
                try own(move.slot, of: routine, transaction)
                try move.apply(&transaction)
            case let .swap(swap):
                try own(swap.slot, of: routine, transaction)
                try swap.apply(&transaction)
            case let .rename(title):
                let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { throw refusal("a routine needs a name") }
                try RenameObject(object: routine.id, title: name).apply(&transaction)
            }
        }
        return added
    }

    public func summary(in store: ObjectStore) -> String {
        "\(store.object(id: routine)?.title ?? "Routine"), changed"
    }

    @MainActor
    private func own(_ slot: UUID, of routine: ObjectRecord, _ transaction: Transaction) throws {
        guard try transaction.object(slot, is: .slot).parent?.id == routine.id else {
            throw refusal("a lift belongs to another routine")
        }
    }

    private func refusal(_ reason: String) -> ActionError {
        .invalidArguments(action: Self.descriptor.name, reason: reason)
    }
}
