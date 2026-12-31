#if DEBUG
    import SwiftUI

    /// Sheet 413's scenes, played on the open workout with made-up words, so they can be recorded with no microphone.
    /// The words go through the real reading, and the sets are really logged into the demo store. Simulator only:
    /// `-openWorkout -talkWalk <scene>`. Say that the words are made up when a recording is shown.
    ///
    /// - workoutset: "80 for 8" said, landed, then Undo
    /// - workoutask: "848", she asks "80 for 8?", and a spoken yes
    /// - workoutasked: "848", and her question stays
    /// - workoutno: the same, No, and "85 for 8"
    /// - workouttwo: two it could be, and a touch on the second
    /// - workoutlost: she asks, and the rest is over before he answers
    /// - workoutrest: "next one 85", "30 more seconds", "that was hard", "what did I do last time"
    /// - workoutskip: a whole lift left out, and Undo
    /// - workoutfinish: "finish", and No
    /// - workoutnoise: words that are no set
    @MainActor
    enum WorkoutTalkWalk {
        static func playIfRequested(on screen: WorkoutModeScreen) async {
            guard let scene = LaunchFlags.value(after: "-talkWalk"), scene.hasPrefix("workout") else { return }
            await wait(3)
            if screen.state.current.isWarmUp, let first = screen.state.lifts.firstIndex(where: { !$0.isWarmUp }) {
                screen.state.select(lift: first)
                await wait(1)
            }
            // The same numbers whatever the plan is, so what is heard can be told apart from what was planned.
            let isTwo = scene == "workouttwo"
            // 24 and 20 are both on the rack: a barbell can't be loaded to 24, so there she asks about one.
            if isTwo, let pair = screen.state.lifts.firstIndex(where: { screen.barLifts[$0.id]?.kind == .dumbbell }) {
                screen.state.select(lift: pair)
                await wait(1)
            }
            screen.state.fill(weight: isTwo ? 20 : 80, reps: isTwo ? 12 : 8)
            await wait(2)
            switch scene {
            case "workoutnoise":
                await say("turn that up please", on: screen)
                return
            case "workoutfinish":
                await say("finish the workout", on: screen)
                await wait(3)
                screen.declined()
                return
            default:
                await say(isTwo ? "20 for 12" : "80 for 8", on: screen)
            }
            await wait(4)
            switch scene {
            case "workoutset":
                screen.takeBack(AppClock.now)
            case "workoutask", "workoutasked", "workoutno", "workouttwo", "workoutlost":
                screen.startNow(AppClock.now)
                await wait(2)
                await say(isTwo ? "2412" : "848", on: screen)
                await wait(3)
                switch scene {
                case "workoutask": await answer("yes", on: screen)
                case "workoutasked":
                    await wait(2)
                    silence(on: screen)
                case "workoutno":
                    screen.declined()
                    await wait(1.5)
                    await answer("85 for 8", on: screen)
                case "workouttwo": screen.pick(1)
                default:
                    // The rest never ends while she listens: she gives up after five quiet seconds, and then the
                    // clock runs out by itself.
                    await wait(2)
                    silence(on: screen)
                    await wait(1)
                    let now = AppClock.now
                    screen.state.rest(at: now, extendBy: 2 - (screen.state.restRemaining(at: now) ?? 2))
                }
            case "workoutrest":
                for words in ["next one 85", "30 more seconds", "that was hard", "what did I do last time"] {
                    await say(words, on: screen)
                    await wait(3.5)
                }
            case "workoutskip":
                let last = screen.state.lifts.last { !$0.isComplete }
                await say("skip \(last?.name.lowercased() ?? "press")", on: screen)
                await wait(4)
                screen.takeBack(AppClock.now)
            default: break
            }
        }

        private static func say(_ words: String, on screen: WorkoutModeScreen) async {
            screen.touchedToTalk()
            await wait(0.9)
            await answer(words, on: screen)
        }

        /// She is listening already.
        private static func answer(_ words: String, on screen: WorkoutModeScreen) async {
            var said = ""
            for word in words.split(separator: " ") {
                said += said.isEmpty ? String(word) : " \(word)"
                screen.talk.hear(said)
                await wait(0.35)
            }
            let end = AppClock.now
            await wait(0.6)
            screen.talk.end(said, at: end)
        }

        /// He said nothing. The scenes have no microphone, so its own five seconds don't run here.
        private static func silence(on screen: WorkoutModeScreen) {
            screen.talk.end(nil, at: AppClock.now)
        }

        private static func wait(_ seconds: Double) async {
            try? await Task.sleep(for: .seconds(seconds))
        }
    }
#endif
