import SwiftUI
import TesseraCore
import TesseraTess
import UIKit

/// Several asks at once (Design's ruling "a second ask waits its turn"; docs/ai/harness/direct-talk.md): the line lives
/// in the engine (`AskLine`), and this is what the app does with it.
extension AppModel {
    /// What one ask came to. Several can be under way, so each carries its own.
    struct Asked {
        var line = ""
        /// He stopped it, took it out or replaced it before it ran: there is nothing to say.
        var isQuiet = false
        var toRoom = false
        var saved = TessLive.Saved()
        var source: TessCapture.Source?
        var failure: ClaudeFailure?
    }

    /// What an ask learns on its way. Several can be under way, so each has its own and none reads another's.
    @MainActor
    final class AskFacts {
        var saved = TessLive.Saved()
        var source: TessCapture.Source?
        var failure: ClaudeFailure?
        /// He stopped it, or what he said next did.
        var wasStopped = false

        func take(_ answer: TessLive.Answer) {
            saved = answer.saved
            failure = answer.failure
            wasStopped = answer.wasStopped
        }
    }

    /// What one ask changed.
    struct LandedAsk {
        let records: [OpRecord]
        let at: Date
    }

    /// The first answer stays at least this long, even when the second is ready.
    static let answerStays = 2.5
    /// How long "Go on" is offered after a stop, and how long what waits is held for his answer to a question of hers.
    static let offerStays = 10.0, replyStays = 20.0

    var askLine: AskLine? {
        tessLive?.run.line
    }

    /// Says one of the held asks again, to whom it was said.
    func asked(_ held: AskLine.Held, onTurn: @escaping @MainActor () -> Void = {}) async -> Asked {
        let to = held.expert.flatMap { name in tessLive?.run.experts.first { $0.name == name } }.map {
            RoomAddress(
                expert: $0,
                text: addressee(held.text).flatMap { $0.expert == nil ? nil : $0.text } ?? held.text
            )
        }
        return await asked(held.text, to: to, onTurn: onTurn)
    }

    /// Hears him at once, and does it when everything he said before has landed. What the phone does by itself (a set,
    /// a task) never waits. `onTurn` runs once, when it starts or is done; never for one he takes out while it waits.
    func asked(_ said: String, to named: RoomAddress? = nil,
               onTurn: @escaping @MainActor () -> Void = {}) async -> Asked
    {
        // Who and what he means is what it was when he said it, however long it waits.
        let to = named ?? addressee(said)
        let map = tessScreen.read?()
        // It never waits its turn, and it is no room's to answer.
        if SaidUndo.isSaid(said) {
            onTurn()
            return await Asked(line: ask(said, to: nil, map: map, at: nil, into: AskFacts()))
        }
        guard let live = tessLive else {
            onTurn()
            let facts = AskFacts()
            let line = await ask(said, to: to, map: map, at: nil, into: facts)
            return Asked(line: line, saved: facts.saved, source: facts.source, failure: claudeFailure)
        }
        let line = live.run.line
        if AskWords.isStop(said), line.isBusy || !line.waiting.isEmpty {
            onTurn()
            // An ask that Claude was at says by itself that it was cancelled, and what became of its changes.
            let saysSo = live.run.isAsking
            stopAsk()
            return saysSo ? Asked(isQuiet: true) : Asked(line: "Stopped")
        }
        guard let place = live.run.lineUp(said, expert: to?.expert?.name) else { return Asked(isQuiet: true) }
        let waits = line.waiting.contains { $0 === place }
        if waits {
            // With one there already, the small line has its words, and his go in behind them.
            heard(said, at: place, joins: line.waiting.count > 1)
            place.onTurn = onTurn
        } else {
            onTurn()
        }
        if to?.expert != nil {
            // A room has one place for its words, so nothing of this one shows before its turn.
            guard place.twin == nil, await line.turn(place) else {
                line.leave(place)
                return Asked(isQuiet: true, toRoom: true)
            }
            if waits {
                askMove.risesNext = AskMove.then
            }
        }
        var answer = Asked(toRoom: to?.expert != nil)
        let facts = AskFacts()
        answer.line = await ask(said, to: to, map: map, at: place, into: facts)
        answer.saved = facts.saved
        answer.source = facts.source
        answer.failure = place.isRunning ? facts.failure : claudeFailure
        guard !place.isOut || !answer.line.isEmpty else {
            line.leave(place)
            answer.isQuiet = true
            return answer
        }
        if waits, !place.isRunning {
            // The phone did it alone, out of turn.
            onTurn()
        }
        if facts.wasStopped {
            // Nothing to read, and nothing of Claude's: what he said instead starts right away.
            line.leave(place)
        } else {
            finish(place, answer, on: line)
        }
        return answer
    }

    /// Lets the next one go, once this answer has been read.
    private func finish(_ place: AskLine.Place, _ answer: Asked, on line: AskLine) {
        guard place.isRunning, !line.waiting.isEmpty else { return line.leave(place) }
        if let failure = answer.failure, failure.stopsTheNext {
            line.holdUnreachable(place)
            return line.leave(place)
        }
        let words = answer.toRoom && roomTalk.answered ? roomTalk.shown : answer.line
        if words.hasSuffix("?") {
            // She asked him something: what he says next is for her.
            line.expectReply(true)
            Task {
                try? await Task.sleep(for: .seconds(Self.replyStays))
                if line.expectsReply {
                    line.expectReply(false)
                }
            }
            return line.leave(place)
        }
        let reading = answer.toRoom ? min(6, Double(words.split(separator: " ").count) * 0.25) : 0
        line.leave(place, reading: .seconds(max(Self.answerStays, reading)))
    }

    /// The sign that it was heard: his words move to where they wait, with one light tap.
    private func heard(_ said: String, at place: AskLine.Place, joins: Bool) {
        let isRoomBusy = roomTalk.isBusy && roomTalk.site == .room
        askMove.waits(said, id: place.id, smallLine: Tessera.TessVoice.shared.foot.smallLine, joins: joins,
                      isReady: isRoomBusy && roomTalk.slow != .no)
        if roomTalk.phase == .listening {
            // He said it to a room's own page: the page is there again once his words have left it.
            roomTalk.close()
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        AccessibilityNotification.Announcement("Heard, next: \(said)").post()
    }

    /// Stop: the one being done, and its changes. What waits is offered as "Go on" for a while. Returns whether all it
    /// had changed was taken back, or nil when it had changed nothing.
    @discardableResult
    func stopAsk() -> Bool? {
        let whole = tessLive?.run.stopCurrent()
        roomTalk.stop(nothingChanged: whole == true)
        if let line = askLine, let offer = line.offer {
            Task {
                try? await Task.sleep(for: .seconds(Self.offerStays))
                if line.offer == offer {
                    line.takeOffer()
                }
            }
        }
        return whole
    }

    /// He touched "Go on" or "Again" at a room's foot: what was held, in order. A line of Tess's is said beside her.
    func goOn() {
        for (index, held) in (askLine?.takeOffer() ?? []).enumerated() {
            Task {
                // The words he touched are the ones that go up.
                askMove.risesNext = index == 0 ? 0 : nil
                await sayBesideTess(asked(held))
            }
        }
    }

    /// A line of Tess's, for an ask said outside her layer. A room says its own on its page.
    func sayBesideTess(_ answer: Asked) {
        guard !answer.isQuiet, !answer.line.isEmpty, !(answer.toRoom && roomTalk.answered) else { return }
        Tessera.TessVoice.shared.say(answer.line)
    }

    /// The app is in front again, maybe on another day.
    func dropOldAsks() {
        askLine?.dropOld()
    }

    /// He opened another page: an offer from the one before goes.
    func leaveOffer() {
        if askLine?.offer != nil {
            askLine?.takeOffer()
        }
    }

    /// Until when Home's Undo for a change just made keeps the foot from an offer; nil when there is nothing to hold
    /// back. Undo is only fresh for 10 s, and "Go on" can wait. An offer after a stop can't: it goes by itself.
    func freshUndoEnds() -> Date? {
        _ = (revision, askMove.footTurns)
        guard Tier1b.undoIsOn, let offer = askLine?.offer, offer.why != .stopped,
              let entry = UndoLog.latest(engine: engine, now: AppClock.now) else { return nil }
        // A change is stamped with the real time, also when a demo shifts the app's clock.
        let end = entry.at.addingTimeInterval(Self.offerStays)
        return end > .now ? end : nil
    }

    /// The foot's action word while something waits or is held, in `room`; nil leaves the room's own.
    func askFoot(in room: String) -> SlotContent? {
        guard let line = askLine else { return nil }
        func action(_ act: RoomTalk.FootAction, _ verb: String, _ object: String) -> SlotContent {
            SlotContent(id: ContentID(act.rawValue), kind: .action,
                        payload: .action([ShellStep(id: act.rawValue, verb: verb, object: object)],
                                         accent: RoomTalk.color(room.capitalized)))
        }
        if let offer = line.offer {
            guard room != BridgeRoomContent.room || freshUndoEnds() == nil else { return nil }
            guard offer.why == .unreachable else {
                return action(.goOn, "Go on", AskWords.small(offer.asks.map(\.text)))
            }
            return action(.goOn, "Again", "\(WaitingAsks.all(offer)), with the same words")
        }
        let waiting = line.waiting.map(\.text)
        guard !waiting.isEmpty else { return nil }
        return action(.stop, "Stop", "then \(AskWords.small(waiting, limit: 25))")
    }

    // MARK: Undo per ask

    /// The newest change has the Undo line. When that goes, the one before it comes back for 4 s, so a quick second ask
    /// never costs him the first one's Undo.
    func landed(_ records: [OpRecord]) {
        let now = Date()
        let ids = Set(records.map(\.id))
        guard landedAsks.last?.records.contains(where: { ids.contains($0.id) }) != true else { return }
        let before = landedAsks.last { now.timeIntervalSince($0.at) < Self.offerStays }
        landedAsks = [before, LandedAsk(records: records, at: now)].compactMap(\.self)
        guard let before else { return }
        Task {
            try? await Task.sleep(for: .seconds(Self.offerStays))
            guard landedAsks.last?.at == now else { return }
            let left = before.records.filter { $0.state != .undone }
            guard let line = ChangeLine.line(who: nil, records: left, refused: []) else { return }
            Tessera.TessVoice.shared.say(line, holds: .seconds(4), takeBack: { [weak self] in
                guard let self else { return }
                let kept = takeBack(all: left)
                Tessera.TessVoice.shared.say(UndoCopy.takenBack(who: nil, records: left, left: kept))
            })
        }
    }

    /// Puts a room's words away once the phone did it alone. Without `turn` the ask wasn't the room's, and one still at
    /// an earlier ask keeps its place.
    func putAway(_ turn: Int?) {
        if let turn {
            guard roomTalk.turn == turn else { return }
            roomTalk.close()
        } else {
            restRoomTalk()
        }
    }
}
