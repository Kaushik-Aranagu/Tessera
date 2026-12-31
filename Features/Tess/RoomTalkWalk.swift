#if DEBUG
    import SwiftUI
    import TesseraCore
    import TesseraTess

    /// `-talkWalk <scene>`: sheet 407's scenes, played with scripted words so they can be recorded with no key, no
    /// microphone and nothing sent. Simulator only (`LaunchFlags`). The words and the answers are made up; say so when
    /// a recording is shown.
    ///
    /// - ask: he asks in the Deck, it thinks and answers
    /// - talk: "Talk to the Deck", it says it is here and listens
    /// - hand: the Deck passes the question to Tess
    /// - slow: it takes long, and he stops it
    /// - off: Claude can't be reached
    /// - nokey: there is no key
    /// - long: a change with a line too long for the foot, and its Undo
    /// - several: two sets and a note are really logged into the demo store, a third can't be; Undo takes all back
    /// - many: the same with six exercises, so the line names the first ones and counts the rest
    /// - leave: he goes back to Home in the middle of an answer
    /// - home: asked from Home, in Tess's layer, then its word rests beside her
    /// - change: asked on a door page, with the Undo line a change gets; nothing is really changed
    /// - homehand: the same, passed to Tess
    /// - burst, burststop, homeburst, homeagain, homeagainundo: two things said quickly (`AskLineWalk`)
    /// - homedone, homeundo, backundo: a change's line with Undo beside her on Home (`UndoWalk`)
    /// - heardset, heardsettap, heardsetno, homeheardset: "848" heard in a workout, and "80 for 8?" (`HeardSetWalk`)
    @MainActor
    enum RoomTalkWalk {
        static func playIfRequested(_ model: AppModel, stage: BridgeStage, enter: (String) -> Void) async {
            guard let scene = LaunchFlags.value(after: "-talkWalk"), !scene.hasPrefix("workout") else { return }
            let talk = model.roomTalk
            talk.isStill = UIAccessibility.isReduceMotionEnabled
            await wait(3)
            let home = scene.hasPrefix("home")
            if scene.contains("heardset") {
                HeardSetWalk.lift(model)
            }
            if home {
                // Her layer opens once Home has its facts, later than 3 s on a busy Mac.
                for _ in 0 ..< 40 where !stage.layerOn {
                    await wait(0.25)
                }
                if !scene.hasPrefix("homeagain"), !UndoWalk.plays(scene) {
                    stage.tessTapped()
                }
                await wait(2)
            } else {
                enter("deck")
                await wait(3)
                if ["change", "long", "longer"].contains(scene) {
                    model.tessScreen.answer([TesseraTess.ShellIntent(call: "openDoor", arguments: ["door": "Bests"])],
                                            on: model.tessScreen.read?())
                    await wait(2.5)
                }
            }
            if scene.contains("heardset") {
                return await HeardSetWalk.shared.play(scene, stage: stage)
            }
            if UndoWalk.plays(scene) {
                return await UndoWalk.play(scene, model, stage: stage)
            }
            if AskLineWalk.plays(scene) {
                return await AskLineWalk.play(scene, model, stage: stage)
            }
            let question = switch scene {
            case "hand", "homehand": "what should I cook tonight"
            case "talk": "talk to the Deck"
            case "change", "long", "longer": "make bench 82.5 next time"
            default: "how did bench go last week"
            }
            if home {
                stage.tessModel.hear("ask the Deck \(question)", stored: false)
            } else {
                await speak(question, talk)
            }
            guard let to = address(question) else { return }
            talk.ask(question, to: to, site: home ? .layer : .room)
            switch scene {
            case "slow":
                await wait(6)
                talk.stop()
            case "off":
                await wait(1.5)
                talk.fail(.network, line: "")
            case "nokey":
                await wait(0.6)
                talk.fail(.noKey, line: "")
            case "hand", "homehand":
                await wait(1.4)
                await answer("That one is Tess's", talk, ends: false)
                await wait(0.8)
                talk.receive(.speaking(.tess))
                await wait(1.2)
                let line = "You have salmon and rice, so salmon bowls, about 25 minutes"
                await answer(line, talk)
                if !home {
                    Tessera.TessVoice.shared.say(line)
                }
            case "change":
                await wait(1.4)
                await answer("Done, bench is 82.5 kg next time", talk)
                Tessera.TessVoice.shared.say("Deck, bench 82.5 kg", takeBack: {
                    Tessera.TessVoice.shared.say("Deck, taken back")
                })
            case "long", "longer":
                await wait(1.4)
                await answer("Done", talk)
                // "longer" is long enough to roll at the largest text size.
                let more = scene == "longer"
                    ? ". Pull down stays at 60 kg, the deadlift goes to 120 kg, and Thursday is legs again" : ""
                let line = "Bench is 82.5 kg next time, squat stays at 100 kg and rows go up to 70 kg" + more
                Tessera.TessVoice.shared.say(line, takeBack: {
                    Tessera.TessVoice.shared.say("Deck, taken back")
                })
            case "several", "many":
                await wait(1.4)
                await answer(scene == "many" ? "All six are in" : "Bench, squat and your note are in", talk)
                let done = change(scene == "many" ? ["Bench Press", "Back Squat", "Barbell Row", "Deadlift",
                                                     "Overhead Press", "Lat Pulldown"] : ["Bench Press", "Back Squat"],
                                  note: scene == "several", model)
                _ = model.land(TessCapture(records: done, line: "", source: .claude))
                let deck = TessSpeaker(agent: AgentSpec.training.name, title: AgentSpec.training.title)
                model.sayChange(done, refused: scene == "several" ? ["zercher squat"] : [], by: deck)
            case "leave":
                await wait(1.4)
                Task { await answer(
                    "Better than the week before. You did 80 kg for 8, and the last set had two in it",
                    talk
                ) }
                await wait(0.5)
                model.tessScreen.answer([TesseraTess.ShellIntent(call: "goBack")], on: model.tessScreen.read?())
            case "talk":
                await wait(0.4)
                await answer("I'm here", talk)
                await wait(1.4)
                await speak("what's next", talk)
                guard let next = address("what's next") else { return }
                talk.ask("what's next", to: next, site: .room)
                await wait(1.3)
                await answer("Squats, 3 sets of 5 at 100 kg, then rows", talk)
            default:
                await wait(1.4)
                await answer(
                    "Better than the week before. You did 80 kg for 8, and the last set still had two in it",
                    talk
                )
                if home {
                    await wait(5)
                    stage.closeTess()
                }
            }
        }

        /// Real changes, made with the Deck's own tools in the demo store, as ghosts that dry like any other.
        private static func change(_ exercises: [String], note: Bool, _ model: AppModel) -> [OpRecord] {
            var calls: [(String, [String: Any])] = exercises.map {
                ("logSet", ["exercise": $0, "weight": 80, "reps": 8, "sets": 1, "unit": "kg"])
            }
            if note {
                calls.append(("createNote", ["body": "New grip on the bar"]))
            }
            return calls.flatMap { name, arguments in
                guard let data = try? JSONSerialization.data(withJSONObject: arguments) else { return [OpRecord]() }
                return (try? TessTools.run(name, arguments: data, engine: model.engine, now: AppClock.now)) ?? []
            }
        }

        private static func address(_ words: String) -> RoomAddress? {
            words.lowercased() == "talk to the deck" ? RoomAddress.parse(words, experts: [.training])
                : RoomAddress.parse("ask the Deck \(words)", experts: [.training])
        }

        /// His words come in one at a time and his voice moves the title.
        private static func speak(_ words: String, _ talk: RoomTalk) async {
            talk.listen(in: AgentSpec.training.title)
            var heard = ""
            for word in words.split(separator: " ") {
                heard += heard.isEmpty ? "\(word)" : " \(word)"
                talk.hear(heard)
                for level in [0.8, 0.45, 0.65] {
                    talk.hear(level: level)
                    await wait(0.11)
                }
            }
            talk.hear(level: 0.1)
            await wait(0.4)
        }

        private static func answer(_ line: String, _ talk: RoomTalk, ends: Bool = true) async {
            for word in line.split(separator: " ") {
                talk.receive(.words("\(word) "))
                await wait(0.05)
            }
            if ends {
                talk.receive(.finished(line))
            }
        }

        private static func wait(_ seconds: Double) async {
            try? await Task.sleep(for: .seconds(seconds))
        }
    }
#endif
