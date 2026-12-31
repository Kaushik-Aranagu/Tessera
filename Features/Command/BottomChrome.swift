import SwiftUI
import TesseraCore
import TesseraTess

/// Tess at rest is only her soul in the bottom-right thumb corner: no bar, no band, no writing line. A tap opens
/// her capture surface (the soul swells, its three dabs rise into Speak · Write · Show over a wash with no top
/// edge, and the page recedes); a double tap goes Home from any depth. Write stretches the cobalt dab into a
/// writing line. Speak and Show are words only until their layers ship. Spec: `docs/design/no-buttons.md`.
struct BottomChrome: View {
    var onSoulDoubleTap: () -> Void = {}
    /// On a room's landing she wears the room's colour (sheet 283); nil keeps her own palette.
    var room: AppID?
    /// The scheme of the page she stands on where it isn't the phone's own: the Lookout's sky takes light words always.
    var pageScheme: ColorScheme?
    /// What she says when she opens here (the Deck's line about today); nil asks what is on his mind.
    var opening: String?
    /// Whether her corner says "Claude is on". Only where the page keeps the foot clear (Home and the rooms); a page
    /// that scrolls under her would run through the words. Her open layer says it everywhere.
    var saysClaude = false
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var focused: Bool
    @State private var layer = Layer.modes
    @State private var swell = false
    @State private var pressed = false
    @State private var undos = 0
    /// The open set-count ask, drawn beside the soul until he taps an answer or says something new.
    @State private var setAsk: TessSetCountAsk?
    /// "80 for 8?", up until he answers it or a minute has gone.
    @State private var heardAsk: TessHeardSetAsk?
    /// Where the question and the line about Claude stand (global), so neither is ever over the action word.
    @State private var heardFrame: CGRect?
    @State private var statusFrame = CGRect.zero
    private let voice = Tessera.TessVoice.shared
    /// Her touch box on the screen, which her words stand beside.
    @State private var soulFrame = CGRect.zero
    @State private var askOwner = UUID()
    @State private var breathe = false
    @State private var opens = 0
    @State private var reply: String?
    @State private var replyLeaving: Task<Void, Never>?
    @State private var replyLeavesAt = ContinuousClock.now
    /// The capture the reply on show reported (still wet or dried), the only one its UNDO may take back.
    @State private var replyCapture: UUID?
    /// The writing field's one-line height, and how far it has grown above that: "Asking Claude." rides on top.
    @State private var fieldBase: CGFloat?
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var fieldGrowth: CGFloat = 0
    @State private var ghost: String?
    @State private var drying: CGFloat = 0
    @State private var dryTask: Task<Void, Never>?
    @State private var isBusy = false
    /// How many things he said are still being done.
    @State private var asks = 0

    enum Layer { case modes, write, speak, talk }

    /// Tess's ears, and what she heard while it dries.
    @State private var listener = SpeechListener()
    @State private var voiceGhost: (clean: String, heard: String)?
    @State private var refusal: SpeechListener.Refusal?
    @State private var holdTimer: Task<Void, Never>?
    @State private var holdListening = false
    /// The hold timer fired on this press, so letting go is never a tap (even after a refused listen).
    @State private var holdFired = false
    /// A first tap waiting out the double-tap window.
    @State private var pendingTap: Task<Void, Never>?
    /// The one-time "Hold me to talk." hint: 0 not yet, 1 showing (after the first Allow), 2 done for good.
    @AppStorage("tess.holdHint") private var holdHint = 0
    /// The open dated-lift ask ("Bench 80 × 8 for Monday?"), answered with LOG or NOT NOW.
    @State private var liftAsk: TessDatedLiftAsk?

    /// The three modes, top to bottom. Their dabs are the soul's three colours.
    static let modes: [(word: String, seed: Int)] = [("Speak", 1), ("Write", 2), ("Show", 3)]
    static let rowHeight: CGFloat = 48
    /// The soul's centre sits this far above the bottom of the chrome; the mode column starts above it.
    static let soulLift: CGFloat = 54
    /// Her touch box beside the line: a short line is centered on it.
    nonisolated static let soulHeight: CGFloat = 64
    /// What a short line keeps free for her, from the chrome's own edge.
    static let besideHer: CGFloat = soulHeight + Theme.Spacing.m

    /// An open ask needs the room under it. The hold hint is short and stays for days, so nothing makes way for it.
    private var isAsking: Bool {
        setAsk != nil || liftAsk != nil || heardAsk != nil
    }

    private var holdHintWords: String {
        model.session != nil ? "Hold me to tell me a set" : "Hold me to talk"
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if model.isCommandExpanded {
                // The page recedes behind a veil of blurred ground (z); a tap on it closes Tess.
                // Calmer: the page blurs a little and drops to 50% (calm-capture.md). While he writes, the flat paper
                // rises to 94% so the page's words don't show through his own (Design on #1143's AX5 shot).
                ZStack {
                    Rectangle().fill(.ultraThinMaterial).opacity(0.35)
                    Theme.Colors.paper.opacity(CommandVeil.paperOpacity(writing: layer == .write))
                        .tesseraAnimation(.easeInOut(duration: 0.25), value: layer == .write)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                // A tap on the veil cancels a listen: nothing saved, no line.
                .onTapGesture {
                    if listener.state != .idle {
                        listener.stop(send: false)
                    }
                    close()
                }
                .accessibilityHidden(true)
                // The page comes back only after the words have gone, so they never overlap it.
                .transition(.asymmetric(insertion: .opacity,
                                        removal: .opacity.animation(.easeInOut(duration: 0.42).delay(0.12))))
                CaptureWash(dark: colorScheme == .dark)
                    .transition(.asymmetric(insertion: .offset(y: 60).combined(with: .opacity),
                                            removal: .offset(y: 40).combined(with: .opacity)))
                    .pullGesture { down in
                        if down {
                            close()
                        }
                    }
                surface
                    .transition(.asymmetric(insertion: .opacity,
                                            removal: .opacity.animation(.easeOut(duration: 0.16))))
            }
            resting
                // Beside an open layer she stands on the layer's own paper.
                .environment(\.colorScheme, model.isCommandExpanded ? colorScheme : pageScheme ?? colorScheme)
            // One host for every path to Claude (typed, spoken, or a waiting phrase drained on the way in): the line
            // sits above the soul whatever the chrome is showing (Design on #1123, sheet 106).
            if model.isAskingClaude {
                AskingClaudeLine { model.cancelAskingClaude() }
                    .padding(.horizontal, Theme.Spacing.gutter)
                    // 8 pt clear of the writing line and its drying ghost while the surface is open (Design on #1123).
                    .padding(.bottom, Self.soulLift + Self.rowHeight
                        + (model.isCommandExpanded ? Theme.Spacing.s + fieldGrowth : 0))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .tesseraAnimation(value: model.isAskingClaude)
        .onChange(of: model.isCommandExpanded) { _, expanded in
            if expanded {
                opened()
            } else {
                focused = false
                layer = .modes
                // Closing her surface ends a talk that was showing in it.
                if model.roomTalk.isInLayer {
                    model.closeRoomTalk()
                }
                if !isBusy {
                    model.soul.handle(.closed)
                }
            }
        }
        // An ask beside her owns the page while it waits (tess-motion.md §8, §15).
        .onChange(of: isAsking) { _, waiting in
            model.soul.handle(waiting ? .askWaiting : .askAnswered)
        }
        // Sheet 407: in its own room, holding her speaks to the room, and its title listens.
        .onChange(of: listener.heard) { _, words in model.roomTalk.hear(words) }
        .onChange(of: listener.level) { _, level in model.roomTalk.hear(level: level) }
        .onChange(of: model.roomTalk.invites) { listenAgain() }
        .onChange(of: model.roomTalk.phase) { old, new in
            if old == .listening, new == .rest, listener.state != .idle {
                holdListening = false
                listener.stop(send: false)
            }
        }
        // A set ask belongs to the workout: it goes when the workout ends (QA C3).
        .onChange(of: model.session == nil) { _, ended in
            if ended {
                setAsk = nil
                heardAsk = nil
            }
        }
        .task(id: heardAsk) {
            guard heardAsk != nil else { return }
            try? await Task.sleep(for: HeardSetWords.stays)
            guard !Task.isCancelled else { return }
            withTesseraAnimation(reduceMotion: reduceMotion) { heardAsk = nil }
        }
        .onChange(of: coversNote) { _, covers in voice.isCovered(covers) }
        .onDisappear {
            askLeft()
            carryReply()
            voice.isCovered(false)
        }
        .onAppear {
            model.soul.handle(.appeared)
            breathe = !reduceMotion
            #if DEBUG
                if LaunchFlags.has("-tessScript") {
                    playScript()
                }
                if LaunchFlags.has("-speakScript") {
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(2))
                        open()
                        try? await Task.sleep(for: .seconds(1.4))
                        speak(hold: false)
                    }
                }
            #endif
        }
        .tesseraFeedback(.selection, trigger: opens)
        .tesseraFeedback(trigger: model.soul.isBright) { _, lit in lit ? .made : nil }
        .tesseraFeedback(.undo, trigger: undos)
        .onChange(of: model.processNotes, initial: true) { voice.sayOvernight(in: model) }
        #if DEBUG
            .onChange(of: HeardSetWalk.shared.says) { _, words in
                guard let words else { return }
                HeardSetWalk.shared.says = nil
                Task { await commit(words) }
            }
            .onChange(of: HeardSetWalk.shared.taps) {
                if let option = heardAsk?.options.first {
                    answerHeard(option)
                }
            }
            .onChange(of: HeardSetWalk.shared.declines) { declineHeard() }
        #endif
    }

    // MARK: Rest

    // One line per capture: Tess's reply wins; there are no generic fallbacks. UNDO stays while there's a capture.

    private var resting: some View {
        // She stands on her own in the corner and every line is laid out from her, so no words can ever move her.
        ZStack(alignment: .bottomTrailing) {
            if !model.isCommandExpanded, !isAsking, let line {
                FootWords(text: line, soul: soulFrame, undo: canUndo ? { undo() } : nil, isHers: reply != nil,
                          dismiss: letLineGo,
                          rolls: lineRolls)
                    .transition(FootTurn.words(reduceMotion: reduceMotion))
            }
            if !model.isCommandExpanded, let heardAsk {
                let lift = HeardSetWords.lift(heardFrame, verb: voice.foot.verb, foot: soulFrame.maxY,
                                              isLargest: typeSize.isAccessibilitySize)
                HeardSetWords(ask: heardAsk, answer: answerHeard, decline: declineHeard)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { heardFrame = $0 }
                    .onChange(of: HeardPlace(frame: heardFrame, isLifted: lift != nil)) { _, now in
                        guard let frame = now.frame else { return }
                        voice.foot.say(frame, movesActionWord: !now.isLifted
                            && HeardSetWords.movesActionWord(frame, verb: voice.foot.verb), by: askOwner)
                    }
                    .onDisappear {
                        heardFrame = nil
                        voice.foot.say(nil, movesActionWord: false, by: askOwner)
                    }
                    .frame(minHeight: lift == nil ? Self.soulHeight : nil)
                    .padding(.bottom, lift ?? 0)
                    .shadow(color: Theme.Colors.paper.opacity(0.9), radius: 6)
                    .padding(.trailing, Self.besideHer)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .transition(FootTurn.ask(reduceMotion: reduceMotion))
            } else if !model.isCommandExpanded, isAsking || (line == nil && holdHint == 1) {
                VStack(alignment: .trailing, spacing: 2) {
                    if let liftAsk {
                        // "Bench 80 × 8 for Monday?" with LOG · NOT NOW as label words.
                        Text(liftAsk.line)
                            .font(Theme.voice)
                            .foregroundStyle(Theme.Colors.tess)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 270, alignment: .trailing)
                        HStack(spacing: 30) {
                            Button("Log") { answerLift(.log) }
                            Button("Not now") { answerLift(.notNow) }
                        }
                        .buttonStyle(.labelWord)
                    } else if setAsk == nil, !typeSize.isAccessibilitySize {
                        // At accessibility sizes the hint would sit over the page; it stays the soul's spoken hint.
                        Text(holdHintWords)
                            .font(Theme.voice)
                            .foregroundStyle(Theme.Colors.tess)
                    }
                    if let setAsk {
                        // "2 × 10: 2 sets, or 2 kg?": the two answers are value words in the line, ink at rest.
                        HStack(spacing: 0) {
                            Text("\(setAsk.count) × \(Format.kilograms(setAsk.reps)): ")
                                .foregroundStyle(Theme.Colors.tess)
                            Button(setAsk.setsAnswer) { answerAsk(.sets) }
                                .buttonStyle(.valueWash)
                                .fontWeight(.semibold)
                                .foregroundStyle(Theme.Colors.ink)
                            Text(", or ").foregroundStyle(Theme.Colors.tess)
                            Button(setAsk.kilogramsAnswer) { answerAsk(.kilograms) }
                                .buttonStyle(.valueWash)
                                .fontWeight(.semibold)
                                .foregroundStyle(Theme.Colors.ink)
                            Text("?").foregroundStyle(Theme.Colors.tess)
                        }
                        .font(Theme.voice)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    }
                }
                .padding(.vertical, Theme.Spacing.xs)
                .frame(minHeight: Self.soulHeight)
                .onGeometryChange(for: CGRect?.self) { [isAsking] in
                    isAsking ? $0.frame(in: .global) : nil
                } action: {
                    voice.foot.say($0, movesActionWord: true, by: askOwner)
                }
                .onDisappear { voice.foot.say(nil, movesActionWord: false, by: askOwner) }
                .shadow(color: Theme.Colors.paper.opacity(0.9), radius: 6)
                .padding(.trailing, Self.besideHer)
                .transition(FootTurn.ask(reduceMotion: reduceMotion))
            }
            if !model.isCommandExpanded, line == nil, !canUndo, !isAsking, holdHint != 1 {
                Group {
                    if let word = model.roomTalk.followWord {
                        RoomFollowWord(word: word, talk: model.roomTalk) { model.backToTess() }
                    } else if saysClaude {
                        // The corner Tess says whether Claude is behind her (the key's presence only). It stops
                        // growing where the other words beside her do, and a longer action word has the foot alone.
                        let nears = statusFrame.minX < (voice.foot.verb?.maxX ?? 0) + FootWordsSpot.clear
                        Text(TessLayerModel.statusLine(keyPresent: model.claudeKeyPresent))
                            .font(Theme.voice(size: 12))
                            .foregroundStyle(pageScheme == nil ? Theme.Colors.inkSecondary : Theme.Colors.ink)
                            .lineLimit(1)
                            .fixedSize()
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { statusFrame = $0 }
                            .opacity(nears && !statusFrame.isEmpty ? 0 : 1)
                            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                            .accessibilityIdentifier("tess.claudeStatus")
                    }
                }
                .frame(minHeight: Self.soulHeight)
                .padding(.trailing, Self.besideHer)
                // A room's name flies down from her layer at once; anything else waits until her words are gone.
                .transition(FootTurn.status(
                    waits: model.roomTalk.followWord == nil || model.roomTalk.layerFrame == nil,
                    reduceMotion: reduceMotion
                ))
            }
            soulKey
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { soulFrame = $0 }
        }
        // The foot is as wide as the screen and never wider: anything too wide runs off its left, away from her.
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .bottomTrailing)
        .padding(.leading, Theme.Spacing.gutter)
        .padding(.trailing, 13)
        .padding(.bottom, 2)
        .tesseraAnimation(value: line)
        .tesseraAnimation(value: canUndo)
        .tesseraAnimation(value: model.roomTalk.followWord)
    }

    /// The soul at 0.72, breathing 1 ↔ 1.08 over 3.2 s; tap opens, hold opens, double tap goes Home.
    private var soulKey: some View {
        TessSoul(mode: model.tessMode, hostScale: 0.72, eyes: model.tessHasEyes, gaze: model.soul.gaze,
                 pageAccents: room.map { [$0] } ?? [],
                 director: room.map { SoulRoomDirector(room: $0) as any SoulDirecting } ?? CoreSoulDirector(),
                 wake: model.soul.wake, stroke: model.soul.stroke, strokeBlink: model.soul.strokeBlink,
                 smileStart: model.soul.smileStart,
                 beat: model.soul.beat, wear: model.soul.wear(at:)) { model.soul.placeDock($0) }
            .scaleEffect(0.72)
            .liveBreath(on: breathe)
            .scaleEffect(swell ? 1.06 : 1)
            // She takes a word he carried to her (sheet 428).
            .scaleEffect(model.soul.isTaking ? 1.16 : 1)
            .tesseraAnimation(Theme.Motion.snappy, value: model.soul.isTaking)
            // The brighten after a local capture is the router's (900 ms), drawn here.
            .saturation(model.soul.isBright ? 1.35 : 1)
            .brightness(model.soul.isBright ? 0.08 : 0)
            .tesseraAnimation(.easeOut(duration: model.soul.isBright ? 0.25 : 0.6), value: model.soul.isBright)
            .frame(width: 46, height: 40)
            .frame(width: Self.soulHeight, height: Self.soulHeight)
            .contentShape(Rectangle())
            .opacity(model.isCommandExpanded ? 0 : 1)
            // Feedback on touch-down, so the double-tap wait never reads as lag.
            .simultaneousGesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !pressed else { return }
                    pressed = true
                    holdFired = false
                    opens += 1
                    if !reduceMotion {
                        withAnimation(.easeOut(duration: 0.13)) { swell = true }
                    }
                    // Holding the soul at rest is the fast path: listen while held (speak.md 1).
                    holdTimer = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(400))
                        guard !Task.isCancelled, pressed, !model.isCommandExpanded else { return }
                        holdFired = true
                        holdListening = true
                        speak(hold: true)
                    }
                }
                .onEnded { value in
                    pressed = false
                    holdTimer?.cancel()
                    withAnimation(.easeInOut(duration: 0.13)) { swell = false }
                    // Let go to send; drag left off the soul to cancel.
                    if holdListening {
                        holdListening = false
                        listener.stop(send: value.translation.width > -60)
                    } else if !holdFired, abs(value.translation.width) < 12, abs(value.translation.height) < 12 {
                        soulTapped()
                    }
                })
            .scaleEffect(holdListening ? 1.4 + listener.level * 0.15 : 1)
            .animation(.easeOut(duration: 0.12), value: listener.level)
            .accessibilityElement()
            .accessibilityLabel("Tess")
            .accessibilityHint(holdHint == 1 && typeSize
                .isAccessibilitySize ? "Opens Tess. \(holdHintWords)" : "Opens Tess")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { toggle() }
            .accessibilityAction(named: "Go home") { onSoulDoubleTap() }
            .accessibilityAction(named: "Talk to Tess") {
                if listener.state == .idle {
                    speak(hold: true)
                } else {
                    listener.stop(send: true)
                }
            }
    }

    // MARK: Open

    /// One question, on the mode layer only (calm-capture.md): never a command list.
    private var question: String {
        model.session != nil ? "Tell me a set" : opening ?? "What’s on your mind?"
    }

    /// At most one fast path, the likeliest for right now. "Today" is gone: a double tap on the soul goes home.
    private var fastPath: (String, () -> Void)? {
        if let session = model.session {
            return ("Back to \(session.shownTitle)", { [model] in
                model.isCommandExpanded = false
                model.isWorkoutPresented = true
            })
        }
        if let workout = model.tonightWorkout() {
            return ("Start \(ObjectPrivacy.routineTitle(workout.title, in: model.store))", { [model] in
                model.isCommandExpanded = false
                model.startWorkout(workout)
            })
        }
        return nil
    }

    private var surface: some View {
        VStack(alignment: .trailing, spacing: 0) {
            if layer == .modes {
                VStack(alignment: .trailing, spacing: Theme.Spacing.m) {
                    Text(question)
                        .font(Theme.voice)
                        .foregroundStyle(Theme.Colors.tess)
                        .multilineTextAlignment(.trailing)
                    if let fastPath {
                        Button(fastPath.0, action: fastPath.1)
                            .buttonStyle(.labelWord)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, Theme.Spacing.gutter)
                .padding(.bottom, Theme.Spacing.l)
                .transition(.opacity)
            }

            if layer == .write {
                writing
                    .transition(.opacity)
            }
            if layer == .speak {
                speaking
                    .transition(.opacity)
            }
            if layer == .talk, model.roomTalk.isInLayer {
                VStack(alignment: .leading, spacing: 12) {
                    RoomAnswer(talk: model.roomTalk, showsQuestion: true, stop: { model.stopAsk() },
                               again: { model.askRoomAgain() })
                    WaitingAsks(line: model.askLine) { model.goOn() }
                }
                .padding(.horizontal, Theme.Spacing.gutter)
                .padding(.bottom, Theme.Spacing.xl)
                .transition(.opacity)
            }
            ForEach(Array(Self.modes.enumerated()), id: \.offset) { index, mode in
                ModeRow(word: mode.word, seed: mode.seed, color: SoulColor.of(index),
                        rise: CGFloat(Self.modes.count - index) * Self.rowHeight - Self.rowHeight / 2 + Self.soulLift
                            - Self.rowHeight / 2,
                        delay: Double(Self.modes.count - 1 - index) * 0.04,
                        isActive: mode.word == "Write",
                        isFolded: layer != .modes)
                {
                    if mode.word == "Write" {
                        withTesseraAnimation(reduceMotion: reduceMotion) { layer = .write }
                        focused = true
                    } else if mode.word == "Speak" {
                        speak(hold: false)
                    } else {
                        // Speak and Show are words until their layers ship.
                        close()
                        say("\(mode.word) comes next")
                    }
                }
            }
            Color.clear.frame(height: Self.soulLift - Self.rowHeight / 2 + 32)
        }
        .tesseraAnimation(value: layer)
    }

    /// Listening, then the voice ghost drying (speak.md).
    private var speaking: some View {
        SpeakLayer(listener: listener, ghost: voiceGhost, refusal: refusal, drying: drying,
                   act: { act(on: $0) }, editGhost: editVoiceGhost)
    }

    // MARK: Actions

    private func open() {
        if model.launchNote != nil {
            TesseraSchema.clearLaunchNote()
        }
        model.launchNote = nil
        withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) { model.isCommandExpanded = true }
    }

    /// Runs on every open, including when another screen opens Tess with a draft ("log bench ").
    private func opened() {
        // What he could still take back comes back when she closes.
        carryReply()
        reply = nil
        setAsk = nil
        liftAsk = nil
        model.soul.handle(.tessOpened)
        if !reduceMotion {
            withAnimation(.easeOut(duration: 0.13)) { swell = true }
            withAnimation(.easeInOut(duration: 0.13).delay(0.13)) { swell = false }
        }
        if !model.commandDraft.isEmpty {
            layer = .write
            focused = true
        }
    }

    private func close() {
        cancelDrying()
        withTesseraAnimation(.spring(response: 0.42, dampingFraction: 0.9), reduceMotion: reduceMotion) {
            model.isCommandExpanded = false
        }
    }

    /// Return: the text dims to a ghost and a cobalt line dries under it for 2 s (touching cancels), then it commits.
    /// Core's shared guard (anything that starts like a Claude key, in any case).
    static func looksLikeClaudeKey(_ text: String) -> Bool {
        TesseraCore.looksLikeClaudeKey(text)
    }

    private func refuseKey() {
        ghost = nil
        dryTask?.cancel()
        close()
        say(claudeKeyLine)
    }

    private func dry() {
        let text = model.commandDraft
        guard !Self.looksLikeClaudeKey(text) else {
            model.commandDraft = ""
            refuseKey()
            return
        }
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty, !isBusy, ghost == nil else { return }
        ghost = text
        drying = 0
        model.soul.handle(.sent)
        withAnimation(reduceMotion ? .linear(duration: 0.01) : .linear(duration: 2)) { drying = 1 }
        dryTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(reduceMotion ? 0.6 : 2))
            guard !Task.isCancelled else { return }
            await commit(text)
        }
    }

    private func cancelDrying() {
        guard ghost != nil, !isBusy else { return }
        dryTask?.cancel()
        dryTask = nil
        ghost = nil
        drying = 0
        model.soul.handle(.dryCancelled)
        focused = true
    }

    /// A question the phone answers by itself: his best or PR of a lift, or a secret word (kept on the phone). Anything
    /// else he asks, with or without a question mark, is Tess's to answer.
    static func answersOnThePhone(_ text: String) -> Bool {
        let lowered = text.lowercased()
        return lowered.contains("best") || lowered.contains(/\bprs?\b/) || SecretWords.mentions(text)
    }
}

// MARK: - Sending what he said, to Tess or to a room (sheet 407)

extension BottomChrome {
    /// The same grammar path as before: questions about records are answered here; everything else is a capture
    /// through Tess's engine (grammar first, the on-device model when Apple Intelligence is available).
    private func commit(_ text: String) async {
        // Belt and braces: nothing that looks like a key reaches an interpreter or the log.
        guard !Self.looksLikeClaudeKey(text) else {
            refuseKey()
            return
        }
        isBusy = true
        // Only what the phone can answer itself stays here (his best lift, a PR, a secret word). Any other question
        // goes
        // to Tess, who answers it through the Door; the old catch-all filed it as a task, which is why she seemed
        // silent.
        // What he says to a room is that room's to answer, his best lift included; a secret word still stays here.
        let site = SecretWords.mentions(text) ? nil : model.roomSite(for: text)
        asks += 1
        if site == nil {
            model.restRoomTalk()
        }
        let waits = model.askLine?.isBusy == true
        if waits {
            // His words go to where they wait: her surface makes room for the one being answered.
            letGo()
        }
        let isQuestion = site == nil && Self.answersOnThePhone(text)
        let answer = isQuestion ? CommandInterpreter(model: model).run(text) : await model.asked(text) {
            if let site, !isSpeaking(besides: text) {
                showTalk(site)
            }
        }.line
        asks -= 1
        // A doubtful set count waits for a tap on one of its two answers (Core's set guard).
        let asked = isQuestion ? nil : model.pendingSetAsk
        let lift = isQuestion ? nil : model.pendingDatedLift
        // The set he may have said. An empty answer says nothing about it, so it stays up.
        let heard = isQuestion ? nil : model.pendingHeardSet
        // He has said more since: only this answer's line is shown, and the surface stays as he has it.
        if !waits, asks == 0, !isSpeaking(besides: text) {
            ghost = nil
            drying = 0
            // When the engine says to keep them (Claude unreachable, a walled phrase offline, Core's `keepsWords`), his
            // words stay in the Ask for the retry, and Tess's line says why. A question answered here never keeps them.
            let keeps = AskCopy.keepsDraft(isQuestion ? false : model.lastKeepsWords)
            model.commandDraft = keeps ? model.commandDraft : ""
            withTesseraAnimation(.spring(response: 0.42, dampingFraction: 0.9), reduceMotion: reduceMotion) {
                // A room answering away from its own page stays up until he closes it.
                if !model.roomTalk.isInLayer {
                    model.isCommandExpanded = false
                }
                // At rest the soul is small: `.done` would multiply its dabs into mud, so it brightens instead.
                model.soul.handle(.committed)
            }
        }
        isBusy = asks > 0
        if site != nil, answer.isEmpty || model.roomTalk.answered {
            return
        }
        if let heard, answer.isEmpty || answer == heard.line {
            withTesseraAnimation(reduceMotion: reduceMotion) { heardAsk = heard }
            return
        }
        heardAsk = nil
        if let asked {
            withTesseraAnimation(reduceMotion: reduceMotion) { setAsk = asked }
        } else if let lift {
            withTesseraAnimation(reduceMotion: reduceMotion) { liftAsk = lift }
        } else if !answer.isEmpty { // Empty: the room he is in took it and answers there.
            say(answer, capture: isQuestion ? nil : model.pendingCapture?.id)
        }
    }

    /// He is saying something else by now, or it is still drying.
    private func isSpeaking(besides text: String) -> Bool {
        listener.state != .idle || voiceGhost.map { $0.clean != text } ?? false
    }

    /// His words are on their way to the waiting place: her surface closes, unless a room is answering in it.
    private func letGo() {
        ghost = nil
        voiceGhost = nil
        drying = 0
        focused = false
        model.commandDraft = ""
        withTesseraAnimation(.spring(response: 0.42, dampingFraction: 0.9), reduceMotion: reduceMotion) {
            if model.roomTalk.isInLayer {
                layer = .talk
            } else {
                model.isCommandExpanded = false
            }
        }
    }

    /// What he said is on its way to a room: in the room her surface goes at once, for its own title answers; anywhere
    /// else the answer comes up in her surface.
    private func showTalk(_ site: RoomTalk.Site) {
        ghost = nil
        voiceGhost = nil
        drying = 0
        focused = false
        model.commandDraft = ""
        withTesseraAnimation(.spring(response: 0.42, dampingFraction: 0.9), reduceMotion: reduceMotion) {
            if site == .layer {
                model.isCommandExpanded = true
                layer = .talk
            } else {
                model.isCommandExpanded = false
            }
        }
    }

    /// The room said "I'm here" to someone who spoke to it: it hears him now, with no finger down.
    private func listenAgain() {
        guard listener.state == .idle, !model.isCommandExpanded, !isBusy else { return }
        speak(hold: true, byItself: true)
    }
}

// MARK: - Speak and the asks (same file, so they reach the view's private state)

extension BottomChrome {
    private var writing: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            ZStack(alignment: .bottomLeading) {
                // The field grows upward with what he writes, up to five lines, so nothing hides behind the bar
                // or needs a scroll (Kaushik on the #1123 clip); past five it scrolls inside itself.
                TextField("Ask", text: $model.commandDraft,
                          prompt: Text("Write anything").foregroundStyle(Theme.Colors.inkSecondary),
                          axis: .vertical)
                    .lineLimit(1 ... AskDraft.maxLines(at: typeSize))
                    // His typing sits one step under her voice: Field 18 (calm-capture.md addendum). The face and size
                    // of the field role, at the font's own line height: a growing field sizes its lines from the font,
                    // so a set line height left the top line cut once it scrolled (Design on #1170).
                    .font(Theme.Typography.font(Theme.concept.scale.field))
                    .tracking(Theme.concept.scale.field.tracking * Theme.concept.scale.field.size)
                    // The drying ghost reads in inkSecondary (calm-capture.md).
                    .foregroundStyle(ghost == nil ? Theme.Colors.ink : Theme.Colors.inkSecondary)
                    .tint(Theme.Colors.tess)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .submitLabel(.send)
                    .onSubmit(dry)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(ghost != nil).saysAsk(.draft)
                    .padding(.bottom, 6)
                    .onKeyPress(.escape) {
                        close()
                        return .handled
                    }
                    // A new text size measures the one-line height again (Design on #1143).
                    .onChange(of: typeSize) { _, _ in fieldBase = nil }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        fieldBase = fieldBase ?? height
                        fieldGrowth = max(0, height - (fieldBase ?? height))
                    }
                    .onChange(of: model.commandDraft) { old, draft in
                        // A grown field takes Return as a newline. Only Return's own trailing newline sends; a
                        // pasted line break becomes a space and nothing sends (Design on #1143).
                        if draft.contains("\n") {
                            let read = AskDraft.read(old: old, new: draft)
                            model.commandDraft = read.text
                            if read.send {
                                dry()
                            }
                            return
                        }
                        // A Claude key never stays in Ask: not on screen, not as a ghost, not as a task. Cleared the
                        // moment it lands, before any interpreter can see it.
                        if Self.looksLikeClaudeKey(draft) {
                            model.commandDraft = ""
                            refuseKey()
                            return
                        }
                        if !isBusy {
                            model.soul.handle(.draft(isEmpty: draft.isEmpty))
                        }
                    }
                // While the ghost dries only the dry line shows (Design B2 on #264).
                if ghost == nil {
                    CaptureWritingLine(color: Theme.Colors.tess, reduceMotion: reduceMotion)
                }
                if ghost != nil {
                    // One dry line for every drying ghost: 2.5 pt cobalt, draining right to left (speak.md 10).
                    Rectangle()
                        .fill(Theme.Colors.tess)
                        .frame(height: 2.5)
                        .scaleEffect(x: 1 - drying, anchor: .leading)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { cancelDrying() }
        }
        .padding(.horizontal, Theme.Spacing.gutter)
        .padding(.bottom, Theme.Spacing.xl)
    }

    private var line: String? {
        slot?.text
    }

    /// What UNDO under the line would take back: the capture its reply reported, or a Home line's own op.
    private enum SlotUndo {
        case capture(AskSlot.CaptureUndo)
        case note(TessVoice.Note)
    }

    /// The one source for the Ask slot (Kitchen hunt 26, ruled): the line shown and the UNDO under it always come
    /// from the same place, so UNDO can't take back something other than what the line says.
    private var slot: (text: String, undo: SlotUndo?)? {
        if let reply {
            let undo = AskSlot.captureUndo(reply: replyCapture, pending: model.pendingCapture?.id,
                                           last: model.lastCapture?.id)
            return (reply, undo.map(SlotUndo.capture))
        }
        if let note = voice.note {
            return (note.text, note.canUndo ? .note(note) : nil)
        }
        return model.launchNote.map { ($0, nil) }
    }

    /// An ask can't wait off screen (tess-motion.md §14 `askLeft`): leaving with one open lets it go, or the router
    /// would keep refusing the lens. Emitted here because the ask's onChange won't run once the view is gone.
    private func askLeft() {
        guard isAsking else { return }
        setAsk = nil
        liftAsk = nil
        heardAsk = nil
        model.soul.handle(.askAnswered)
    }

    /// Taps are read off the press itself: a separate tap gesture never fired beside the touch-down drag, so the
    /// soul didn't open on a real tap. One tap opens or closes after the double-tap window; two go Home.
    private func soulTapped() {
        if let first = pendingTap {
            first.cancel()
            pendingTap = nil
            onSoulDoubleTap()
            return
        }
        pendingTap = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled else { return }
            pendingTap = nil
            toggle()
        }
    }

    private func toggle() {
        if model.isCommandExpanded {
            close()
        } else {
            open()
        }
    }

    /// Touching the drying ghost stops it, and the sentence opens in the Write line to edit.
    private func editVoiceGhost() {
        guard let voiceGhost else { return }
        dryTask?.cancel()
        drying = 0
        model.commandDraft = voiceGhost.clean
        self.voiceGhost = nil
        withTesseraAnimation(reduceMotion: reduceMotion) { layer = .write }
        focused = true
    }

    /// Tap Speak, or hold the soul: ask once, then listen at once.
    /// Held in a room that can be talked to, its title does the listening; `byItself` ends on a pause, not a release.
    private func speak(hold: Bool, byItself: Bool = false) {
        refusal = nil
        voiceGhost = nil
        // A room still at an earlier ask keeps its title for that: then his words come up where they always do.
        if hold, !model.roomTalk.isBusy, let room = model.expertHere() {
            model.closeRoomTalk()
            model.roomTalk.isStill = reduceMotion
            model.roomTalk.listen(in: room.title)
        }
        if !hold {
            withTesseraAnimation(reduceMotion: reduceMotion) { layer = .speak }
        }
        model.soul.handle(.speak(hold: hold))
        listener.onFinish = { heard in finishListening(heard, hold: hold) }
        #if DEBUG
            // `-speakScript`: words play in as if heard (the simulator has no mic to record).
            if LaunchFlags.has("-speakScript") {
                listener.playScript(["um", "oat", "milk", "and", "eggs", "for", "groceries"])
                return
            }
        #endif
        listener.lexicon = model.spokenNames()
        Task { @MainActor in
            if let refused = await listener.start(hold: hold && !byItself) {
                holdListening = false
                model.roomTalk.close()
                if hold {
                    // From a hold the line shows beside the soul; the layer doesn't open. She goes back to rest
                    // first: the line's 4 s never settles her while she's listening.
                    model.soul.handle(.heardNothing)
                    say("\(refused.line) \(refused.action) still works")
                } else {
                    withTesseraAnimation(reduceMotion: reduceMotion) { refusal = refused }
                }
                return
            }
            // A start cancelled during the prompt isn't listening: no hint for it (QA on #1011).
            guard listener.state == .listening else { return }
            // After the first Allow, the hold hint shows by the soul until the first hold that listens.
            if hold {
                holdHint = 2
            } else if holdHint == 0 {
                holdHint = 1
            }
        }
    }

    private func finishListening(_ heard: String?, hold: Bool) {
        holdListening = false
        let toRoom = model.roomTalk.phase == .listening
        guard let heard else {
            model.roomTalk.close()
            // Nothing came in the first 5 s (a cancel says nothing at all).
            if listener.endedInSilence {
                close()
                say("Didn't hear anything")
            } else if !hold {
                close()
            }
            model.soul.handle(.heardNothing)
            return
        }
        if SpokenPhrase.isUndo(heard) {
            model.roomTalk.close()
            close()
            if canUndo {
                undo()
            } else if let waiting = voice.waiting?.note {
                voice.undo(waiting, in: model, reduceMotion: reduceMotion)
            } else {
                say("Nothing to undo")
            }
            return
        }
        // Spoken numbers become digits only for a set in a workout; elsewhere the words keep their case ("Call Mum
        // at seven.") (QA S3).
        let tidy = SpokenPhrase.clean(heard)
        let clean = model.session != nil ? TessSpoken.numbers(tidy) : tidy
        // Said to the room's own title: his words are already on the page, so nothing dries. They go.
        if toRoom {
            model.soul.handle(.heard)
            dryTask = Task { @MainActor in await commit(clean) }
            return
        }
        if !model.isCommandExpanded {
            withTesseraAnimation(reduceMotion: reduceMotion) { model.isCommandExpanded = true }
        }
        layer = .speak
        withTesseraAnimation(reduceMotion: reduceMotion) { voiceGhost = (clean, heard) }
        model.soul.handle(.heard)
        drying = 0
        let seconds = reduceMotion ? 0.8 : 3.0
        withAnimation(.linear(duration: seconds)) { drying = 1 }
        dryTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, voiceGhost != nil else { return }
            // The ghost stays on screen until the commit closes the surface.
            await commit(clean)
            if voiceGhost?.clean == clean {
                voiceGhost = nil
            }
        }
    }

    private func act(on refusal: SpeechListener.Refusal) {
        switch refusal {
        case .micOff, .speechOff:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        case .noLanguage, .busy:
            self.refusal = nil
            withTesseraAnimation(reduceMotion: reduceMotion) { layer = .write }
            focused = true
        }
    }

    private func answerLift(_ choice: TessDatedLiftAsk.Choice) {
        let line = model.answer(choice)
        withTesseraAnimation(reduceMotion: reduceMotion) { liftAsk = nil }
        if !line.isEmpty {
            say(line, capture: model.pendingCapture?.id)
        }
    }

    private func answerAsk(_ choice: TessSetCountAsk.Choice) {
        let line = model.answer(choice)
        withTesseraAnimation(reduceMotion: reduceMotion) { setAsk = nil }
        // The engine may already have dropped the ask (a new phrase): then there's nothing to say (QA C2).
        if !line.isEmpty {
            say(line, capture: model.pendingCapture?.id)
        }
    }

    private func answerHeard(_ option: TessHeardSetAsk.Option) {
        heardAnswered(model.answer(option))
    }

    private func declineHeard() {
        guard let heardAsk else { return }
        heardAnswered(model.decline(heardAsk))
    }

    private func heardAnswered(_ line: String) {
        opens += 1
        withTesseraAnimation(reduceMotion: reduceMotion) { heardAsk = nil }
        // Answered or dropped by something said meanwhile: there is nothing to say.
        if !line.isEmpty {
            say(line, capture: model.pendingCapture?.id)
        }
    }

    #if DEBUG
        /// `-tessScript`: plays open → Write → type → Return so the flow can be recorded without touch automation.
        private func playScript() {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                open()
                try? await Task.sleep(for: .seconds(1.6))
                withTesseraAnimation(reduceMotion: reduceMotion) { layer = .write }
                focused = true
                try? await Task.sleep(for: .seconds(1.2))
                for character in "stretch at 21:30" {
                    model.commandDraft.append(character)
                    try? await Task.sleep(for: .milliseconds(90))
                }
                try? await Task.sleep(for: .seconds(0.8))
                dry()
            }
        }
    #endif

    /// Tess's line beside the soul, faded after 4 s.
    private func say(_ text: String, capture: UUID? = nil) {
        // A line with nothing to take back stands over one that has something, and never ends it.
        if AskSlot.captureUndo(reply: capture, pending: model.pendingCapture?.id, last: model.lastCapture?.id) == nil {
            carryReply()
        }
        replyCapture = capture
        withTesseraAnimation(reduceMotion: reduceMotion) { reply = text }
        // Her side of the line (back to rest after 4 s) is the router's timer.
        model.soul.handle(.lineShown)
        replyLeaves(at: .now + TessVoice.hold(undo: canUndo, holds: TessVoice.reading(text, undo: canUndo)))
    }

    private func replyLeaves(at end: ContinuousClock.Instant) {
        replyLeavesAt = end
        replyLeaving?.cancel()
        replyLeaving = Task { @MainActor in
            try? await Task.sleep(until: end, clock: .continuous)
            guard !Task.isCancelled else { return }
            withTesseraAnimation(reduceMotion: reduceMotion) { reply = nil }
        }
    }

    /// He touched a longer answer: it goes, and the room's action word is back.
    private func letLineGo() {
        if model.launchNote != nil {
            TesseraSchema.clearLaunchNote()
        }
        withTesseraAnimation(reduceMotion: reduceMotion) {
            if reply == nil {
                voice.letGo()
            }
            reply = nil
            model.launchNote = nil
        }
    }

    /// A long line he is rolling stays, and its time starts again when he stops.
    private func lineRolls(_ isRolling: Bool) {
        guard reply != nil else {
            voice.rolls(isRolling)
            return
        }
        if isRolling {
            replyLeaving?.cancel()
        } else {
            replyLeaves(at: max(replyLeavesAt, .now + TessVoice.stays))
        }
    }

    /// Her open surface or an answer of hers is over the line beside her, so its Undo is out of reach.
    private var coversNote: Bool {
        model.isCommandExpanded || (reply != nil && !canUndo)
    }

    /// UNDO only ever sits under the line whose record it reverts: a Home line ("Done. …", "Carried 2 tasks") shows
    /// it only when that line has its own op; a capture's line shows it for that capture.
    private var canUndo: Bool {
        slot?.undo != nil
    }

    /// He went Home with a capture's Undo still up: its line goes with him, for the rest of its time.
    private func carryReply() {
        guard let shown = slot, case .capture? = shown.undo, replyLeavesAt > .now else { return }
        voice.say(shown.text, taking: model.newestCapture, in: model,
                  holds: ContinuousClock.now.duration(to: replyLeavesAt))
    }

    /// Home's last action (done, moved) first, else the last capture.
    private func undo() {
        guard let shown = slot, let action = shown.undo else { return }
        switch action {
        case let .note(note):
            voice.undo(note, in: model, reduceMotion: reduceMotion)
        case .capture(.discard):
            // Still wet: the ghost goes and nothing is written.
            say(model.discardCapture() ? UndoCopy.takenBack(after: shown.text) : UndoCopy.stays)
        case .capture(.undo):
            // A capture's UNDO says what it took back too, thing first (Design on #995).
            say(model.undoLastCapture() ? UndoCopy.takenBack(after: shown.text) : UndoCopy.stays)
        }
        undos += 1
    }
}
