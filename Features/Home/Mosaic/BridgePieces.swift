import SwiftUI
import TesseraCore

// Bridge's parts, each drawn at its own place's origin (sheet 283 v4). `BridgeRoomContent` positions them at the
// sheet's
// fixed points; the standing shell hands each to its place. All of them read one `BridgeStage`.

/// The departure board in its masthead place (140, 74, 238 x 104). Its rows ride 8 pt above the place and may run
/// 18 pt past it, as on the page.
struct BridgeBoard: View {
    @Bindable var stage: BridgeStage
    @Environment(AppModel.self) private var model

    var body: some View {
        // The board is only made once the first refresh has read Core's loaders: made any earlier, it would say "A
        // quiet day" and then flip to the real lines.
        ZStack(alignment: .topTrailing) {
            if stage.dayClauses != nil {
                MosaicSentence(
                    pickedClauses: stage.momentClause
                        .map { [$0] },
                    dayClauses: stage.dayClauses,
                    onDoor: { clause, frame in
                        stage.doorwayFrom(frame) {
                            DaySentence.open(clause, model: model, openLink: { stage.present($0) })
                        }
                    },
                    noticeList: stage.notices,
                    onRoom: { app, frame in
                        stage.doorwayFrom(frame) { stage.openRoomWord(app) }
                    },
                    onSky: { stage.playDusk() },
                    facts: stage.facts,
                    paused: !stage.active || stage.link != nil,
                    onAnnouncement: { stage.announce($0) }
                )
            }
        }
        .mosaicShield()
        .frame(width: BridgePlace.board.width, alignment: .topTrailing)
        .frame(maxHeight: BridgePlace.board.height + 18, alignment: .top)
        // Nothing draws past the board's place (Kaushik, Oct 26: every element keeps inside its boundary).
        .clipped()
        .offset(y: -8)
        // The board's rows are fixed 30 pt flaps: its type stops at xLarge so rows never overlap at AX5.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

/// The Settings word in its place (24, 74, 110 x 44), level with the board's date line.
struct BridgeSettingsWord: View {
    let stage: BridgeStage

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At accessibility sizes the word fills its place, and the knob would lie under the board.
        SettingsEntry(showsKnob: !typeSize.isAccessibilitySize) { stage.openSettings() }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .fixedSize()
            // From the left edge of its place, so larger type grows rightwards, never off the screen.
            .frame(width: BridgePlace.settings.width, height: BridgePlace.settings.height, alignment: .leading)
            .offset(x: -8)
    }
}

/// The mosaic's place in the keystone band: the 160 pt core centred in the 182 pt band. With the moods on, the core
/// only reserves its frame (the field behind draws the pixels) and owns the face swipe and tap.
struct BridgeMosaicCore: View {
    @Bindable var stage: BridgeStage

    var body: some View {
        MosaicSlot(coreTop: $stage.coreTop, facts: stage.facts, scene: $stage.scene, caption: $stage.caption,
                   faces: stage.faces)
            .frame(width: BridgePlace.keystone.width)
            .padding(.top, BridgePlace.coreTop - BridgePlace.keystone.minY)
    }
}

/// The line under the mosaic while it shows the evening: how to use it, or the hour he pulled to and what is still
/// ahead from there. Empty under every other face. VoiceOver hears it as the mosaic's own value.
struct BridgeCaption: View {
    let stage: BridgeStage

    /// How to pull the hours first. Once he knows that, how to say his time (sheet 429), and then the day's fact.
    private var hint: RoomHint? {
        if stage.freeStep != nil, !stage.faces.evening.isAway {
            return RoomHint("Swipe sideways for what comes first")
        }
        let hours = stage.faces.evening.hint
        guard let hours, hours.line(learned: HintStore.shared.learned) != hours.text else { return hours }
        return RoomHint("Slide up or down to say how long you have", .bridgeTime, fact: hours.fact)
    }

    var body: some View {
        ZStack(alignment: .leading) {
            if stage.layerOn, stage.moment == nil, stage.faces.current?.kind == .evening,
               let line = stage.faces.evening.line
            {
                HintLine(hint: hint ?? RoomHint(line), spoken: stage.faces.evening.spoken) { words in
                    FitLine(forms: FitLine.cuts(words), size: 15, color: Theme.Colors.inkSecondary)
                        .mosaicShield()
                }
            }
        }
        .frame(width: LandingPlace.caption.frame.width, height: LandingPlace.caption.frame.height, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: stage.faces.evening.isAway) { _, away in
            if away {
                // The hours above have their own thing to show under them.
                stage.forgetFree()
                HintStore.shared.hold()
            }
        }
        .onChange(of: stage.faces.evening.pulls) { HintStore.shared.lifted(.bridgeHours) }
    }
}

/// The one-thing box in the widget place (24, 412, 354 x 200), one thing at a time.
struct BridgeOneThing: View {
    @Bindable var stage: BridgeStage

    var body: some View {
        // While he looks at another hour it holds that hour's thing.
        // The time he said he has comes before both (sheet 429).
        let own = (stage.freeThing ?? stage.hourThing).map { [$0] }
        HomeOneThing(things: own ?? stage.things, index: own == nil ? $stage.thingIndex : .constant(0),
                     turn: { stage.turnThing($0) },
                     done: { stage.finishThing($0) }, open: { stage.openThing($0) }, slide: { stage.slideFree($0) },
                     slideEnded: { stage.slideFreeEnded() }, slideStep: { stage.stepFree($0) },
                     onSlot: { stage.signSlot = $0 })
            .frame(width: BridgePlace.widget.width, height: BridgePlace.widget.height)
            .mosaicShield()
    }
}

/// The apps dial in the doors place (24, 640, 354 x 120: the dial and its fact column).
struct BridgeApps: View {
    let stage: BridgeStage

    var body: some View {
        if HomeMosaic.appsListIsOn {
            AppsListSlot(onHold: { stage.wheelHeld = $0 }, onFront: { stage.front = $0 },
                         onRow: { stage.wheelRow = $0 }, startsAt: stage.wheelRow,
                         onGlance: { stage.playGlance($0) })
                // The dial's names fit their 40 pt places: its type stops at xLarge (bounds check, Oct 26).
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .frame(width: BridgePlace.doors.width, height: BridgePlace.doors.height, alignment: .top)
                .mosaicShield()
        }
    }
}

/// The mosaic itself: the screen's own pixels, edge to edge, behind every place (sheet 202).
struct BridgeField: View {
    @Bindable var stage: BridgeStage

    var body: some View {
        if stage.layerOn, let facts = stage.facts, let mood = stage.pick?.mood {
            HomeLayerHost(
                scroll: stage.scroll,
                // Bridge has no scroll and its places are measured in the page's own space, whose origin is the
                // screen's top (sheet 283 fixed places).
                scrollMinY: 0,
                facts: facts,
                scene: $stage.scene,
                controller: stage.controller,
                // The core sits where it does at rest, in whole tiles.
                coreTop: (stage.coreTop / 4).rounded() * 4,
                shield: stage.shield,
                mood: mood,
                moment: stage.moment,
                caption: $stage.caption,
                page: MosaicPage(rawValue: stage.pager.index) ?? .mood,
                pageDirection: stage.pageDirection,
                signSpec: stage.signSpec,
                scenery: stage.scenery,
                dusk: stage.dusk,
                faceModel: stage.faces
            )
        }
    }
}

/// Tess on her own layer above all of Bridge; touches pass through except on her. Her conversation opens over Home,
/// and she moves to the bottom middle (sheets 209 and 215).
struct BridgeTess: View {
    @Bindable var stage: BridgeStage
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let voice = Tessera.TessVoice.shared

    private var hasFoot: Bool {
        model.askFoot(in: BridgeRoomContent.room) != nil
    }

    /// Her line about what was just done, with its Undo; it waits under her open layer and her room.
    private var note: Tessera.TessVoice.Note? {
        stage.tessOpen || stage.roomOpen ? nil : voice.note
    }

    var body: some View {
        if stage.layerOn, HomeMosaic.appsListIsOn {
            ZStack {
                if stage.roomOpen {
                    TessRoom(entries: stage.roomEntries, watching: "Watching today", undo: { entry in
                        let outcome = TessRoomLog.undo(entry, engine: model.engine)
                        model.touch(naming: false)
                        return switch outcome {
                        case let .putBack(line): line
                        default: nil
                        }
                    }, close: { stage.roomOpen = false })
                        .transition(.identity)
                }
                if stage.tessOpen {
                    TessConversationLayer(model: stage.tessModel, close: { stage.closeTess() },
                                          answer: { stage.tessAnswer($0) }, send: { stage.tessHeard($0) },
                                          goOn: { stage.tessGoesOn() },
                                          isLeaving: stage.tessLeaving)
                        // Its words have left by the time it goes.
                        .transition(.identity)
                }
                // The room's name stays while the words around it leave, then goes to its place beside her: one word
                // all
                // the way.
                if stage.tessLeaving, !reduceMotion, model.roomTalk.isInLayer, let word = model.roomTalk.willFollow,
                   let place = model.roomTalk.layerFrame
                {
                    GeometryReader { proxy in
                        let origin = proxy.frame(in: .global).origin
                        RoomVoice(word: word, phase: model.roomTalk.phase, talk: model.roomTalk, size: 30,
                                  color: RoomTalk.color(word))
                            .offset(x: place.minX - origin.x, y: place.minY - origin.y)
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.identity)
                }
                // The room he was talking to rests beside her while the next thing he says still goes to it.
                if !stage.tessOpen, let word = model.roomTalk.followWord {
                    RoomFollowWord(word: word, talk: model.roomTalk) { model.backToTess() }
                        .padding(.trailing, 94)
                        .padding(.bottom, 24)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .ignoresSafeArea()
                        // It makes way for her line, and is back when that goes.
                        .opacity(note == nil ? 1 : 0)
                        .tesseraAnimation(.easeOut(duration: FootTurn.leaves), value: note == nil)
                        .allowsHitTesting(note == nil)
                        .accessibilityHidden(note != nil)
                        // It brings itself in from where the name stood.
                        .transition(.asymmetric(insertion: reduceMotion ? .opacity : .identity, removal: .opacity))
                }
                TessLayer(
                    // His own waiting words at the foot need the room her thoughts would take.
                    thoughts: model.roomTalk.followWord != nil || hasFoot || note != nil ? [] : TessThoughts.lines(
                        facts: stage.facts,
                        asksClaude: model.asksClaude
                    ),
                    onTap: { stage.tessTapped() },
                    // She sets off for her corner as soon as he closes her.
                    open: stage.tessOpen && !stage.tessLeaving,
                    holding: stage.tessHolding,
                    voice: stage.tessVoice,
                    heardAt: stage.tessHeardAt,
                    quiet: stage.tessModel.isQuiet(),
                    onHold: { stage.holdBegan() },
                    onHoldEnd: { stage.holdEnded(cancelled: $0) },
                    onDoubleTap: { stage.tessQuiet() },
                    onSwipeUp: { stage.openRoom() }
                )
                // Over her layer, so its Undo is never under her touch area.
                HomeTessLine(note: note)
            }
            .tesseraAnimation(value: model.roomTalk.followWord)
            .onChange(of: model.processNotes, initial: true) { voice.sayOvernight(in: model) }
            .onChange(of: stage.listener.heard) { _, words in
                stage.tessModel.liveSpeech = words
                stage.tessHeardAt = Date()
            }
            .onChange(of: stage.listener.level) { _, level in
                stage.tessVoice = stage.tessHolding ? level : 0
            }
        }
    }
}

/// What was just done, with Undo beside Tess on Home, in the same place and for the same time as in every room (Design,
/// Dec 29). It also shows what he did in a room just before he came back.
private struct HomeTessLine: View {
    let note: Tessera.TessVoice.Note?
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Her touch box as the rooms have it. Home draws her a little larger, and her line stands where it always does.
    @State private var soul = CGRect.zero
    @State private var undos = 0
    private let voice = Tessera.TessVoice.shared

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let note {
                FootWords(text: note.text, soul: soul, undo: note.canUndo ? { undo(note) } : nil, isHers: note.isHers,
                          dismiss: { withTesseraAnimation(reduceMotion: reduceMotion) { voice.letGo() } },
                          rolls: { voice.rolls($0) })
                    .transition(FootTurn.words(reduceMotion: reduceMotion))
            }
            Color.clear
                .frame(width: BottomChrome.soulHeight, height: BottomChrome.soulHeight)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { soul = $0 }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .bottomTrailing)
        .padding(.leading, Theme.Spacing.gutter)
        .padding(.trailing, 13)
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .tesseraAnimation(value: note)
        .tesseraFeedback(.undo, trigger: undos)
    }

    private func undo(_ note: Tessera.TessVoice.Note) {
        voice.undo(note, in: model, reduceMotion: reduceMotion)
        undos += 1
    }
}

/// Bridge's life: the minute refresh, the faces' clock, coming and going, the haptic beats, the shields, the
/// touch feed and the pull down for Settings. Put on whatever draws Bridge (the page, or the shell).
struct BridgeLife: ViewModifier {
    let stage: BridgeStage
    /// Whether Bridge is the screen showing (in the shell, false while a room holds the places).
    var showing = true
    /// The standing shell draws Tess itself in its rooms, so the app's own corner Tess stays away.
    var tessElsewhere = false

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// It lets go by itself when another gesture takes the finger over.
    @GestureState private var isTouched = false

    static func isLive(covered: Bool, showing: Bool, inShell: Bool) -> Bool {
        !covered && (showing || inShell)
    }

    func body(content: Content) -> some View {
        let _ = wire()
        content
            .onPreferenceChange(MosaicShieldKey.self) { stage.shield = $0 }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { stage.pageWidth = $0 }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { stage.scrollMinY = $0 }
            .onChange(of: scenePhase, initial: true) { old, phase in
                if old == phase {
                    stage.scenePhase = phase
                } else {
                    stage.phaseChanged(phase)
                }
            }
            .mosaicTouchFeed(stage.controller, enabled: stage.layerOn && showing)
            .simultaneousGesture(DragGesture(minimumDistance: 0).updating($isTouched) { _, touched, _ in
                touched = true
            }, including: showing ? .all : .subviews)
            // Only on Home: in the shell this wraps the rooms too, and their scrolling and rows stay as they are.
            .onChange(of: isTouched) { _, touched in stage.isTouched = touched }
            // Sheet 215: Home sits under her blur (hers alone) while her layer is open.
            .tessBackdrop(open: stage.tessOpen)
            // Live only when seen: her layer or a full-screen link hides Bridge. In the shell this wraps the rooms too,
            // so there a room showing stops nothing here: the shell mounts only the places that show.
            .liveScope(Self.isLive(covered: stage.tessOpen || stage.link != nil, showing: showing,
                                   inShell: tessElsewhere))
            .onChange(of: stage.layerOn && showing, initial: true) { _, on in
                model.homeTessLayerActive = tessElsewhere || (on && HomeMosaic.appsListIsOn)
            }
            .onDisappear { model.homeTessLayerActive = false }
            // Sheet 203: a pull down from the top 40 pt also opens Settings.
            .simultaneousGesture(
                DragGesture(minimumDistance: CGFloat(GestureTuning.dragStart)).onEnded { value in
                    if showing, value.startLocation.y < 40,
                       GestureTuning.pull(dx: Double(value.translation.width), dy: Double(value.translation.height),
                                          velocityY: Double(value.velocity.height)) > 0
                    {
                        stage.openSettings()
                    }
                }
            )
            .task(id: Int(AppClock.now.timeIntervalSince1970 / 60) &+ model.revision) {
                // Last time's words go up first. The read waits until the private words are judged, off this thread.
                _ = stage.showLastThing()
                await PrivateWarmUp.wait(for: model.store)
                guard !Task.isCancelled else { return }
                stage.refreshPick()
            }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(250))
                    stage.tickFaces()
                }
            }
            .task {
                // The board says when rain starts, so Home keeps the forecast fresh too. Only the Lookout may ask for
                // his location; here it is read when he has already said yes.
                while !Task.isCancelled {
                    await LiveWeather.shared.refresh(mayAsk: false)
                    try? await Task.sleep(for: .seconds(WeatherFetchRules.cacheLife))
                }
            }
            .task(id: stage.faces.faces.count > 1) {
                // The next face leans in once, so the swipe is found.
                guard stage.faces.faces.count > 1, !reduceMotion else { return }
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                stage.faces.peekOnce()
            }
            .onChange(of: showing, initial: true) { _, on in
                stage.onScreen = on
                if !on {
                    stage.endMoment()
                    stage.forgetFree()
                }
            }
            .onAppear { openLaunchLink() }
            .onDisappear {
                stage.onScreen = false
                stage.endMoment()
            }
            // A mood change cancels the moment, and the sentence turns back with it.
            .onChange(of: stage.pick?.mood) { _, _ in stage.endMoment() }
            .tesseraFeedback(.made, trigger: stage.softBeats)
            .tesseraFeedback(.selection, trigger: stage.tickBeats)
            .tesseraFeedback(.setLogged, trigger: stage.rigidBeats)
            .environment(\.openHomeLink) { stage.present($0) }
            .environment(\.playDoorway) { accent, reverse, navigate in
                model.doorway.play(from: stage.doorwayOrigin ?? stage.mosaicCentre, accent: accent, reverse: reverse,
                                   reduceMotion: reduceMotion, navigate: { BridgeStage.withoutAnimation(navigate) })
                stage.doorwayOrigin = nil
            }
    }

    @MainActor private static var openedLaunchLink = false

    /// `-openLink pantry|recipes|notes|...` opens that screen once per launch (simulator only, for UI tests): in the
    /// standing shell when it holds the room, else on its own page.
    private func openLaunchLink() {
        #if DEBUG
            guard !Self.openedLaunchLink, let value = LaunchFlags.value(after: "-openLink"),
                  let target = HomeLink.allCases.first(where: { value == "\($0)" }) else { return }
            Self.openedLaunchLink = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                if stage.openInShell?(target) != true {
                    stage.link = target
                }
            }
        #endif
    }

    private func wire() {
        if stage.model !== model {
            stage.model = model
        }
        stage.reduceMotion = reduceMotion
    }
}

/// The rooms Bridge opens on their own pages (the doorway, then a full-screen page), for any room the standing
/// shell does not hold yet.
struct BridgeDoors: ViewModifier {
    @Bindable var stage: BridgeStage

    func body(content: Content) -> some View {
        content
            // A room word for a room with a landing (Galley) opens its landing as a door, with Tess in the room's
            // colour.
            .fullScreenCover(item: $stage.roomDoor) { door in
                HomeV2DoorPage(door: door)
                    .overlay(alignment: .bottomTrailing) {
                        BottomChrome(onSoulDoubleTap: { stage.roomDoor = nil }, room: door.roomID)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    }
                    .overlay(alignment: .leading) { edge { stage.roomDoor = nil } }
                    .accessibilityAction(.escape) { stage.roomDoor = nil }
            }
            .fullScreenCover(item: $stage.link) { link in
                // Settings and Today have no Close word of their own; a room has Close at the top right.
                Group {
                    if link == .settings || link == .today {
                        link.destination
                    } else {
                        link.destination
                            .safeAreaInset(edge: .top, spacing: 0) {
                                HStack {
                                    Spacer()
                                    Button("Close") { stage.dismissLink() }
                                        .buttonStyle(InkLabelWordStyle())
                                }
                                .padding(.horizontal, Theme.Spacing.gutter - 8)
                            }
                            // Sheet 283: Tess bottom right on every room landing too; her double tap goes back.
                            .overlay(alignment: .bottomTrailing) {
                                if LandingSwitch.isOn {
                                    BottomChrome(onSoulDoubleTap: { stage.dismissLink() }, room: link.roomID)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                                }
                            }
                    }
                }
                // The edge swipe back runs the doorway in reverse, into the mosaic (no "‹ Home" word on a room).
                .overlay(alignment: .leading) { edge { stage.dismissLink() } }
            }
    }

    private func edge(_ back: @escaping () -> Void) -> some View {
        Color.clear
            .frame(width: 20)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 12).onEnded { value in
                if value.translation.width > 60, abs(value.translation.height) < value.translation.width {
                    back()
                }
            })
            .accessibilityHidden(true)
    }
}

extension BridgeStage {
    /// The Settings word, the pull down and the dial's Settings row: the shell holds Settings when it can.
    func openSettings() {
        if openInShell?(.settings) == true {
            return
        }
        link = .settings
    }
}
