import SwiftUI

/// When Home is only being looked at. What iOS lays over the screen by itself (the icon's alert) waits for this, so it
/// never lands on a room that is opening, a workout or a cook.
extension BridgeStage {
    /// How long he has done nothing before Home counts as resting.
    static let restsAfter = 3.0

    var isResting: Bool {
        busy == nil
    }

    /// What keeps Home from resting, for the console; nil at rest.
    var busy: String? {
        guard let model, active, onScreen else { return "not on Home" }
        if isTouched || wheelHeld {
            return "his finger"
        }
        if moment != nil {
            return "a moment on the mosaic"
        }
        if link != nil || roomDoor != nil || tessOpen || model.doorway.isRunning || !model.path.isEmpty
            || model.isCommandExpanded || model.pendingCapture != nil
        {
            return "something open"
        }
        if model.session != nil || model.isWorkoutPresented || model.cookLink != nil {
            return "a live mode"
        }
        if faces.evening.isAway || faces.evening.isMoving {
            return "the lake"
        }
        return faces.drag.isActive || freeStep != nil ? "a slide" : nil
    }

    /// Called with the faces' clock, a few times a second. `now` is time that never jumps.
    func tickRest(now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        if let busy {
            if restingSince != nil {
                ShellProbe.say("Home stopped resting: \(busy)")
            }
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
