import Foundation
import TesseraCore
import TesseraTess
import UIKit

/// Talking to a room (sheet 407): who a sentence is for, the room's answer, and the one Undo line for a change it made.
extension AppModel {
    /// The room on screen, when it can be talked to; nil when something covers it.
    func expertHere() -> TessSpeaker? {
        guard let live = tessLive, let frame = tessScreen.read?()?.frame else { return nil }
        return live.expert(inRoom: frame.room)
    }

    /// Who `phrase` is said to, from where he is.
    func addressee(_ phrase: String) -> RoomAddress? {
        guard let live = tessLive else { return nil }
        let frame = tessScreen.read?()?.frame
        if let frame, RoomTalk.hearsItself(frame.room) {
            return RoomAddress.parse(phrase, experts: live.run.experts)
        }
        return live.address(phrase, frame: frame)
    }

    /// Where a room would answer `phrase`: on its own page, or in Tess's layer. Nil when it is said to Tess.
    func roomSite(for phrase: String) -> RoomTalk.Site? {
        guard let expert = addressee(phrase)?.expert else { return nil }
        return expertHere()?.agent == expert.name ? .room : .layer
    }

    /// The names a listen should hear right: what is on screen, then his own (exercises, foods, what he made).
    func spokenNames() -> VoiceLexicon {
        VoiceLexicon(
            engine: engine,
            frame: tessScreen.read?()?.frame,
            experts: tessLive?.run.experts.map(\.title) ?? []
        )
    }

    /// He said something to a room: its title starts to think. Said to Tess instead, a room that was listening stops.
    func beginRoomTalk(_ said: String, to: RoomAddress) {
        guard let expert = to.expert else {
            roomTalk.close()
            return
        }
        roomTalk.isStill = UIAccessibility.isReduceMotionEnabled
        roomTalk.ask(said, to: to, site: expertHere()?.agent == expert.name ? .room : .layer)
    }

    /// "Back to Tess": the next thing he says is hers again.
    func backToTess() {
        tessLive?.backToTess()
        roomTalk.unfollow()
    }

    /// Puts the words away. One still thinking is stopped first.
    /// `forNext`: he didn't close it, he is saying something else, so he hears that this one wasn't finished.
    /// Returns that line. Home's own layer shows it itself, since the line beside Tess is hidden under it.
    @discardableResult
    func closeRoomTalk(forNext: Bool = false) -> String? {
        var line: String?
        if roomTalk.isBusy {
            let whole = tessLive?.cancel()
            if forNext {
                roomTalk.told = roomTalk.turn
                let unfinished = TessRun.replacedLine(roomTalk.question, whole: whole)
                if !homeTessLayerActive {
                    Tessera.TessVoice.shared.say(unfinished)
                }
                line = unfinished
            }
        }
        roomTalk.close()
        return line
    }

    func stopRoomTalk() {
        let whole = tessLive?.cancel()
        roomTalk.stop(nothingChanged: whole == true)
    }

    /// "Again", with the same words.
    func askRoomAgain() {
        guard let to = roomTalk.address else { return }
        let question = roomTalk.question
        let site = roomTalk.site
        Task {
            roomTalk.ask(question, to: to, site: site)
            let turn = roomTalk.turn
            let line = await landRoom(to, turn: turn)
            if !roomTalk.answered, !line.isEmpty {
                Tessera.TessVoice.shared.say(line)
            }
        }
    }

    /// Asks the room and lands what it changed. Returns the line someone still has to say: Tess's after a pass, or
    /// nothing when the room said its own.
    func landRoom(_ to: RoomAddress, turn: Int) async -> String {
        // He stopped it, or said something else to a room, while the phone's own grammar was still reading.
        guard roomTalk.turn == turn, roomTalk.phase == .thinking else {
            if roomTalk.turn != turn, roomTalk.told != turn, roomTalk.phase == .thinking {
                Tessera.TessVoice.shared.say(TessRun.replacedLine(to.text, whole: nil))
            }
            return ""
        }
        let (result, speaker) = await askRoom(to)
        let line = land(result)
        if roomTalk.answered || line.isEmpty {
            sayChange(result.records, by: speaker)
        }
        return line
    }

    func askRoom(_ to: RoomAddress) async -> (TessCapture, TessSpeaker) {
        let nothing = (TessCapture(records: [], line: "", source: .claude), TessSpeaker.tess)
        guard let live = tessLive else { return nothing }
        let talk = roomTalk
        let turn = talk.turn
        let map = tessScreen.read?()
        talk.giveUp = { [weak live] in live?.cancel() }
        let answer = await live.ask(to, frame: map?.frame) { event in
            if talk.turn == turn {
                talk.receive(event)
            }
        }
        tessSaved = answer.saved
        guard talk.turn == turn else {
            // He put the words away before they ended: the answer stands, and nobody says it again.
            guard answer.failed else {
                return (TessCapture(records: answer.records, line: "", source: .claude), answer.speaker)
            }
            // He stopped it, or it gave up: a change it had started is not kept.
            let tookBack = answer.records.isEmpty ? answer.tookBack : engine.takeBack(all: answer.records).isEmpty
            // "Stopped, nothing changed" is already in its title's place.
            if answer.replaced {
                Tessera.TessVoice.shared.say(answer.line)
            } else if talk.told != turn, let tookBack, talk.phase == .stopped ? !tookBack : talk.phase == .rest {
                sayStopped(whole: tookBack, by: to)
            }
            touch()
            return nothing
        }
        if answer.failed, !answer.speaker.isTess {
            talk.fail(answer.failure, line: answer.line)
        }
        if let tookBack = answer.tookBack {
            // It gave up after 12 s: why is in its title's place, and what became of its change is at the foot.
            sayStopped(whole: tookBack, by: to)
        }
        tessScreen.answer(answer.shell, on: map)
        return (TessCapture(records: answer.records, line: answer.line, source: .claude), answer.speaker)
    }

    /// It stopped after it had started a change.
    private func sayStopped(whole: Bool, by address: RoomAddress) {
        let who = address.expert.map { "\($0.title), stopped" } ?? "Stopped"
        Tessera.TessVoice.shared.say(who + (whole ? " and taken back" : ", but not fully taken back"))
    }

    /// A change made in a talk is the usual pending change; the one Undo line says who, then what. Tess needs no name.
    private func sayChange(_ records: [OpRecord], by speaker: TessSpeaker) {
        guard let first = records.first(where: { $0.state == .pending }) else { return }
        let who = speaker.isTess ? "" : "\(speaker.title), "
        let what = first.receipt ?? "changed"
        let id = first.id
        Tessera.TessVoice.shared.say(who + what, takeBack: { [weak self] in
            guard let self else { return }
            if pendingCapture?.id == id {
                discardCapture()
            } else if lastCapture?.id == id {
                undoLastCapture()
            } else {
                for record in records.reversed() {
                    engine.undo(record)
                }
                touch()
            }
            Tessera.TessVoice.shared.say(speaker.isTess ? "Taken back" : who + "taken back")
        })
    }
}
