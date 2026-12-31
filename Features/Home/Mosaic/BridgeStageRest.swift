import SwiftUI

/// When Home is only being looked at. What iOS lays over the screen by itself (the icon's alert) waits for this, so it
/// never lands on a room that is opening, a workout or a cook.
extension BridgeStage {
    /// How long he has done nothing before Home counts as resting.
    static let restsAfter = 3.0

    var isResting: Bool {
        guard let model, active, onScreen, !isTouched, !wheelHeld else { return false }
        let somethingOpen = link != nil || roomDoor != nil || tessOpen || moment != nil || model.doorway.isRunning
            || !model.path.isEmpty || model.isCommandExpanded || model.pendingCapture != nil
        let isLive = model.session != nil || model.isWorkoutPresented || model.cookLink != nil
        let isPlaying = faces.evening.isAway || faces.evening.isMoving || faces.drag.isActive || freeStep != nil
        return !somethingOpen && !isLive && !isPlaying
    }

    /// Called with the faces' clock, a few times a second. `now` is time that never jumps.
    func tickRest(now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard isResting else {
            restingSince = nil
            return
        }
        let since = restingSince ?? now
        restingSince = since
        rests?(now - since)
        if now - since >= Self.restsAfter {
            DayIconKeeper.shared.homeRests()
        }
    }
}
