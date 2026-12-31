import Foundation
import TesseraCore
import TesseraTess

/// What UNDO says once it has taken something back.
enum UndoCopy {
    /// The receipt's thing, then "taken back": "Tacos, 7 added." → "Tacos, taken back."; "Private item, on
    /// Groceries." → "Private item, taken back.". A line with no thing first reads "Taken back."
    static func takenBack(after receipt: String) -> String {
        guard let comma = receipt.range(of: ", ") else { return "Taken back" }
        let thing = receipt[..<comma.lowerBound].trimmingCharacters(in: .whitespaces)
        return thing.isEmpty ? "Taken back" : "\(thing), taken back"
    }

    /// A workout's start can't be taken back once a set is logged in it: the set would go too.
    static let stays = "It has a set in now, so it stays"

    /// What a talk's Undo says. When none of it went because its workout has a set in now, that is why.
    @MainActor static func takenBack(who: String?, records: [OpRecord], left: [OpRecord]) -> String {
        guard !records.isEmpty, records.allSatisfy({ $0.state != .undone && $0.isReadable }) else {
            return ChangeLine.takenBack(who: who, records: records, left: left)
        }
        return stays
    }
}

/// The Ask slot's rule for a capture's UNDO (Kitchen hunt 26; QA on #995): it takes back only the capture its own reply
/// reported, whether still wet (a ghost) or dried; never an earlier one.
enum AskSlot {
    enum CaptureUndo: Equatable {
        /// Still a ghost: drop it, nothing written.
        case discard
        /// Dried: undo it through the op log.
        case undo
    }

    static func captureUndo(reply: UUID?, pending: UUID?, last: UUID?) -> CaptureUndo? {
        guard let reply else { return nil }
        if pending == reply {
            return .discard
        }
        return last == reply ? .undo : nil
    }
}

/// The Ask's own rules for a reply.
enum AskCopy {
    /// Whether the Ask keeps what he typed after this reply: only when the engine flagged the capture
    /// (`TessCapture.keepsWords`), never by matching Tess's words.
    static func keepsDraft(_ keepsWords: Bool) -> Bool {
        keepsWords
    }
}

/// The paper over the page while Tess is open: 50% for the modes and Speak, 94% under the Write field.
enum CommandVeil {
    static let recede = 0.5
    static let writing = 0.94

    static func paperOpacity(writing isWriting: Bool) -> Double {
        isWriting ? writing : recede
    }
}
