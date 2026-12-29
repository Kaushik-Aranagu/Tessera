import Foundation
import TesseraCore

public extension ActionEngine {
    /// Takes back every one of `records`, newest first, whether it is still drying or already kept. What it returns
    /// could not be taken back, or not whole, because something else changed it since.
    func takeBack(all records: [OpRecord]) -> [OpRecord] {
        var left: [OpRecord] = []
        for record in records.reversed() {
            switch undo(record) {
            case .applied, .nothingToDo: break
            case .partial, .unreadable: left.insert(record, at: 0)
            }
        }
        return left
    }
}
