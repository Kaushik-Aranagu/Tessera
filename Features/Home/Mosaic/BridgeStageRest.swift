import SwiftUI

/// When Home is only being looked at. What iOS lays over the screen by itself (the icon's alert) waits for this, so it
/// never lands on a room that is opening, a workout or a cook.
extension BridgeStage {
    /// How long he has done nothing before Home counts as resting.
    static let restsAfter = 3.0

    /// The count starts again: he did something.
    func restAgain() {
        restingSince = nil
        stillSince = nil
    }

    /// The glance the wheel sets off (sheet 206) only plays on by itself.
    private var isGlancing: Bool {
        if case .glance = moment?.moment { true } else { false }
    }

    /// What keeps Home from resting, for the console; nil at rest. A glance doesn't: the room in front is made ready
    /// under it, or it would wait those 3.4 s after every turn of the wheel.
    var busy: String? {
        guard let model, active, onScreen else { return "not on Home" }
        if isTouched || wheelHeld {
            return "his finger"
        }
        if moment != nil, !isGlancing {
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
            restAgain()
            return
        }
        let since = restingSince ?? now
        restingSince = since
        rests?(now - since)
        // iOS's own alert waits for the glance too.
        guard !isGlancing else {
            stillSince = nil
            return
        }
        let still = stillSince ?? now
        stillSince = still
        if now - still >= Self.restsAfter {
            DayIconKeeper.shared.homeRests()
        }
    }
}
