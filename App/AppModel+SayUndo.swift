import TesseraCore
import TesseraTess
import UIKit

/// "Undo", said or typed to Tess.
extension AppModel {
    /// Does what a tap on the Undo that stands does. With none standing it takes back the last thing that still can be,
    /// and `line` says what that was. An empty `line`: the room he is in took it back and says so itself.
    func takeBackSaid(voice: Tessera.TessVoice = .shared) -> (line: String, isBack: Bool) {
        // A room he builds by talking has an Undo of its own.
        if tessScreen.hear?("undo") == true {
            return ("", true)
        }
        if let note = [voice.note, voice.waiting?.note].compactMap(\.self).first(where: { $0.canUndo }) {
            let before = voice.note?.id
            voice.undo(note, in: self, reduceMotion: UIAccessibility.isReduceMotionEnabled)
            // It says by itself what it took back.
            guard let said = voice.note, said.id != before, !said.canUndo else { return ("Taken back", true) }
            return (said.text, true)
        }
        commitCapture()
        guard let entry = UndoLog.latest(engine: engine, now: .now) else { return (SaidUndo.nothing, false) }
        // What one sentence did goes back as one.
        let sentences = [lastCaptures] + landedAsks.reversed().map(\.records)
        let together = sentences.first { $0.contains { $0.id == entry.id } }?.filter { $0.state == .committed } ?? []
        guard together.count > 1 else {
            let done = SaidUndo.takeBack(engine: engine)
            session?.refreshAfterExternalWrite()
            touch(naming: false)
            return done ?? (SaidUndo.nothing, false)
        }
        let left = takeBack(all: together)
        return (left.isEmpty ? "\(together.count) changes, taken back"
            : UndoCopy.takenBack(who: nil, records: together, left: left), left.count < together.count)
    }
}
