import Foundation
import TesseraCore

/// How a set felt, in his own three words, kept on the set itself. It changes no estimate and no best.
extension WorkoutSession {
    /// Keeps his answer on the last logged set of a lift; nil takes back what he said about it.
    func sayFelt(_ felt: SetFelt?, of entry: ObjectRecord) {
        guard let set = setRows(of: entry).last?.id else { return }
        if let felt {
            guard felt != self.felt(set),
                  let said = try? model.engine.perform(SayHowSetFelt(set: set, felt: felt), by: .user) else { return }
            feltRecords.append((set, said.record))
        } else {
            takeBackFelt(of: set)
        }
        model.touch()
    }

    func felt(_ set: UUID) -> SetFelt? {
        model.store.object(id: set).flatMap { model.store.value("felt", of: $0)?.stringValue }
            .flatMap(SetFelt.init(rawValue:))
    }

    /// Every answer about a set, the last one first: Easy and then Hard goes back to no answer, as the board does.
    func takeBackFelt(of set: UUID) {
        for said in feltRecords.reversed() where said.set == set {
            model.engine.undo(said.record)
        }
        feltRecords.removeAll { $0.set == set }
    }
}
