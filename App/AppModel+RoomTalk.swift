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
            restRoomTalk()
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
    func closeRoomTalk() {
        if roomTalk.isBusy {
            tessLive?.cancel()
        }
        roomTalk.close()
    }

    /// Something else is being said or answered: the words go, but a room still at it keeps its place.
    func restRoomTalk() {
        guard !roomTalk.isBusy else { return }
        roomTalk.close()
    }

    /// "Again", with the same words.
    func askRoomAgain() {
        guard let to = roomTalk.address else { return }
        let question = roomTalk.question
        Task {
            // The question holds its address already, or the room it was said in.
            let answer = await asked(question, to: to)
            if !answer.isQuiet, !answer.line.isEmpty, !roomTalk.answered {
                Tessera.TessVoice.shared.say(answer.line)
            }
        }
    }

    /// Asks the room and lands what it changed. Returns the line someone still has to say: Tess's after a pass, or
    /// nothing when the room said its own.
    func landRoom(_ to: RoomAddress, turn: Int, map: TessScreenMap?, into facts: AskFacts) async -> String {
        // He stopped it while the phone's own grammar was still reading.
        guard roomTalk.turn == turn, roomTalk.phase == .thinking else { return "" }
        let (result, refused, speaker) = await askRoom(to, map: map, into: facts)
        let line = land(result)
        if roomTalk.answered || line.isEmpty {
            sayChange(result.records, refused: refused, by: speaker)
        }
        return line
    }

    func askRoom(_ to: RoomAddress, map: TessScreenMap?,
                 into facts: AskFacts) async -> (TessCapture, refused: [String], TessSpeaker)
    {
        let nothing = (TessCapture(records: [], line: "", source: .claude), refused: [String](), TessSpeaker.tess)
        guard let live = tessLive else { return nothing }
        let talk = roomTalk
        let turn = talk.turn
        var gaveUp = false
        talk.giveUp = { [weak live] in
            gaveUp = true
            live?.cancel()
        }
        let answer = await live.ask(to, frame: map?.frame) { event in
            if talk.turn == turn {
                talk.receive(event)
            }
        }
        facts.take(answer)
        if gaveUp {
            // After 12 s with no word Claude can't be reached, so what waits isn't tried either.
            facts.failure = .timeout
            facts.wasStopped = false
        }
        guard talk.turn == turn else {
            // He put the words away before they ended: the answer stands, and nobody says it again.
            guard answer.failed else {
                return (TessCapture(records: answer.records, line: "", source: .claude), answer.refused, answer.speaker)
            }
            // He stopped it, or it gave up: a change it had started is not kept.
            let tookBack = answer.records.isEmpty ? answer.tookBack : engine.takeBack(all: answer.records).isEmpty
            // "Stopped, nothing changed" is already in its title's place.
            if answer.replaced {
                Tessera.TessVoice.shared.say(answer.line)
            } else if let tookBack, talk.phase == .stopped ? !tookBack : talk.phase == .rest {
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
        // With no answer and nothing changed, its own line already says that nothing was done.
        let refused = answer.failed && answer.records.isEmpty ? [] : answer.refused
        return (TessCapture(records: answer.records, line: answer.line, source: .claude), refused, answer.speaker)
    }

    /// It stopped after it had started a change.
    private func sayStopped(whole: Bool, by address: RoomAddress) {
        let who = address.expert.map { "\($0.title), stopped" } ?? "Stopped"
        Tessera.TessVoice.shared.say(who + (whole ? " and taken back" : ", but not fully taken back"))
    }

    /// The one line for what a talk changed: who, everything done (or the first ones and how many more), and what was
    /// asked for and couldn't be done. Its Undo takes back all of it. Tess needs no name.
    func sayChange(_ records: [OpRecord], refused: [String], by speaker: TessSpeaker) {
        let done = records.filter { $0.state != .undone }
        let who = speaker.isTess ? nil : speaker.title
        guard let line = ChangeLine.line(who: who, records: done, refused: refused) else { return }
        guard !done.isEmpty else {
            Tessera.TessVoice.shared.say(line)
            return
        }
        Tessera.TessVoice.shared.say(line, takeBack: { [weak self] in
            guard let self else { return }
            let left = takeBack(all: done)
            Tessera.TessVoice.shared.say(ChangeLine.takenBack(who: who, records: done, left: left))
        })
    }
}
