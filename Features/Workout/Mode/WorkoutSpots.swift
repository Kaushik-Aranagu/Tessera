import CoreGraphics

/// Where everything on the full-screen workout stands (sheets 327 and 413), on the sheet's 402 x 874 pt screen. The
/// screen keeps the sheet's heights scaled to its own; nothing flows, so nothing can push its neighbor. Pure, so a test
/// can check that no two that are up together overlap.
enum WorkoutSpots {
    static let screen = CGSize(width: 402, height: 874)

    // Always there
    static let title = CGRect(x: 20, y: 62, width: 212, height: 44)
    static let clock = CGRect(x: 238, y: 54, width: 144, height: 24)
    static let hold = CGRect(x: 262, y: 78, width: 120, height: 44)
    static let verb = CGRect(x: 20, y: 736, width: 152, height: 60)
    static let verbNote = CGRect(x: 20, y: 796, width: 152, height: 24)
    static let undo = CGRect(x: 176, y: 768, width: 130, height: 76)
    static let tess = CGRect(x: 318, y: 772, width: 66, height: 66)

    // On a set
    static let name = CGRect(x: 20, y: 126, width: 256, height: 38)
    static let place = CGRect(x: 280, y: 130, width: 102, height: 30)
    static let number = CGRect(x: 20, y: 166, width: 362, height: 164)
    /// His words, "Listening", the hint and "Logged" share this line.
    static let words = CGRect(x: 20, y: 332, width: 362, height: 34)
    /// The bar's drawing is taller than this; its plates stay inside.
    static let bar = CGRect(x: 0, y: 368, width: 402, height: 124)
    static let barTop: CGFloat = 320
    static let plates = CGRect(x: 20, y: 504, width: 362, height: 30)
    static let sets = CGRect(x: 20, y: 548, width: 362, height: 34)
    static let lastTime = CGRect(x: 20, y: 600, width: 362, height: 26)
    static let estimate = CGRect(x: 20, y: 632, width: 170, height: 26)
    static let lifts = CGRect(x: 200, y: 632, width: 182, height: 104)
    static let liftRow: CGFloat = 26

    // In a rest
    static let restTitle = CGRect(x: 20, y: 126, width: 100, height: 30)
    static let best = CGRect(x: 124, y: 126, width: 258, height: 30)
    static let time = CGRect(x: 20, y: 160, width: 362, height: 184)
    static let strokes = CGRect(x: 20, y: 356, width: 362, height: 24)
    static let next = CGRect(x: 20, y: 432, width: 362, height: 36)
    static let nextPlates = CGRect(x: 20, y: 474, width: 362, height: 30)
    static let felt = CGRect(x: 20, y: 560, width: 362, height: 46)
    static let feltWords = CGRect(x: 20, y: 612, width: 362, height: 64)
    /// What he says in a rest stands where "How did it feel" was.
    static let restWords = CGRect(x: 20, y: 584, width: 362, height: 56)

    // What she asks
    static let lead = CGRect(x: 20, y: 440, width: 362, height: 34)
    static let one = CGRect(x: 20, y: 496, width: 362, height: 116)
    static let first = CGRect(x: 20, y: 482, width: 362, height: 112)
    static let second = CGRect(x: 20, y: 604, width: 362, height: 112)
    static let yes = CGRect(x: 20, y: 732, width: 150, height: 112)
    static let no = CGRect(x: 176, y: 732, width: 130, height: 112)

    // Done
    static let doneNumber = CGRect(x: 20, y: 166, width: 362, height: 150)
    static let doneHead = CGRect(x: 20, y: 330, width: 362, height: 40)
    static let doneTotal = CGRect(x: 20, y: 378, width: 362, height: 60)
    static let doneBests = CGRect(x: 20, y: 456, width: 362, height: 110)

    /// The touch that talks: from the lift's name to the plates, and in a rest from "Rest" to the strokes.
    static let ear = CGRect(x: 0, y: 122, width: 402, height: 380)
    static let restEar = CGRect(x: 0, y: 122, width: 402, height: 290)

    /// What is up together on each board, but for the ear, which lies over some of it.
    static let boards: [String: [CGRect]] = [
        "set": [title, clock, hold, name, place, number, words, bar, plates, sets, lastTime, estimate, lifts, verb,
                verbNote, undo, tess],
        "rest": [title, clock, hold, restTitle, best, time, strokes, next, nextPlates, felt, feltWords, verb, undo,
                 tess],
        "talking in the rest": [title, clock, hold, restTitle, best, time, strokes, next, nextPlates, restWords, verb,
                                verbNote, undo, tess],
        "one it could be": [title, clock, hold, restTitle, best, time, strokes, lead, one, yes, no, tess],
        "two it could be": [title, clock, hold, restTitle, best, time, strokes, lead, first, second, yes, no, tess],
        "asked on a set": [title, clock, hold, name, place, number, words, lead, one, yes, no, tess],
        "done": [title, clock, doneNumber, doneHead, doneTotal, doneBests, verb, undo, tess],
    ]
}
