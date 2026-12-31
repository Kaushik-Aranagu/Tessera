import SwiftUI
import TesseraCore
import TesseraTess

/// Bridge's state and behaviour, for the parts the standing shell draws place by place (sheet 283 v5): the departure
/// board, the mosaic, the one-thing box and the apps dial. One stage, one engine, one set of moods, moments and faces.
@MainActor
@Observable
final class BridgeStage {
    // MARK: Wiring (set by the host each body)

    @ObservationIgnored weak var model: AppModel?
    @ObservationIgnored var reduceMotion = false
    var scenePhase: ScenePhase = .active
    /// Asked first when a room is opened from Bridge: the standing shell takes the rooms it can hold (true). Nil or
    /// false falls back to the room's own full-screen page.
    @ObservationIgnored var openInShell: ((HomeLink) -> Bool)?
    @ObservationIgnored var openDoorInShell: ((HomeV2Door) -> Bool)?

    // MARK: Presentation

    var link: HomeLink?
    /// A room word that opens a room landing as a door (Galley, sheet 283), not a link page.
    var roomDoor: HomeV2Door?
    /// Where the doorway starts: the tapped word's centre (global), else the mosaic's.
    var doorwayOrigin: CGPoint?

    // MARK: The mosaic

    var caption = ""
    /// Sheet 200: Tess's pick (mood, its three lines) and the facts it read, refreshed each minute and on a change.
    var pick: MosaicPick?
    var facts: MosaicFacts?
    /// Sheet 201: the moment on the mosaic, its one sentence line, and the beat counters for the entrance haptic.
    var moment: MosaicMomentEvent?
    var momentClause: HomeSentence.Clause?
    @ObservationIgnored var momentTask: Task<Void, Never>?
    var softBeats = 0
    var tickBeats = 0
    var rigidBeats = 0
    var onScreen = false
    /// Sheet 202: A's full-screen layer, its scene, where the core frame sits and the text it must stay clear of.
    let controller = MosaicScreenController()
    var scene: MosaicScene = .day
    var coreTop: CGFloat = 0
    var scrollMinY: CGFloat = 0
    var insetTop: CGFloat = 0
    let scroll = HomeScrollOffset()
    /// The day's clauses with Core's loaders, read once per refresh and not on every body.
    var dayClauses: [HomeSentence.Clause]?
    /// Core's ranked notices for the board's lines two and three.
    var notices: [HomeNotice] = []
    /// Sheet 213: the things that take turns in the space under the mosaic.
    var things: [HomeThing] = []
    /// Sheet 407: every thing with a time from now to the next morning, for the evening's hours.
    var ahead: [HomeThing] = []
    /// Sheet 430: what he finished since 4 am, each to be a star in the mosaic's sky. An id new to this list has just
    /// been done, and one gone from it was taken back.
    private(set) var doneToday: [DoneThing] = []
    /// The 72 pt sign slot's global frame (from the thing space) and the sign the mosaic builds in it.
    var signSlot: CGRect = .zero
    /// Sheet 214: the scene Core's picker chose for now (nil: the mood stripes).
    var scenery: MosaicScenery?
    /// Home 236: the stack of faces, and the board's latest line it plays as Now.
    let faces = MosaicFaceModel()
    var announcement: MosaicNowReading?
    var gallery: [MosaicScenery] = []
    /// "Sunset" washes the mosaic to dusk for a few seconds.
    var dusk = false
    @ObservationIgnored var duskTask: Task<Void, Never>?
    var shield: [CGRect] = []
    /// Sheet 209: the mosaic's pages.
    var pager = MosaicPager(count: MosaicPage.count)
    var pageDirection = 1
    /// Sheet 213: the one-thing space's own page, and when Home was left.
    var thingIndex = 0
    var thingsLeftAt: Date?
    /// Sheet 429: how long he said he has, as a step of `FreeTime.steps`; nil while Home shows what comes first.
    /// Never kept: it is gone when he leaves Home.
    var freeStep: Int?
    /// What fits each step, read when he starts to slide.
    var free: [FreeTime] = []
    /// Set while the time itself is the big word.
    var freeSlide: HomeThing.Slide?
    @ObservationIgnored var slideFrom: Int?
    @ObservationIgnored var slideRests: Task<Void, Never>?
    var pageWidth: CGFloat = 0
    /// The apps wheel is held: the page does not scroll under the same finger.
    var wheelHeld = false
    /// A finger is anywhere on Home; and since when nothing has happened there (`tickRest`).
    @ObservationIgnored var isTouched = false {
        didSet {
            if isTouched, !oldValue {
                touches += 1
            }
            // The clock looks four times a second and misses a quick tap, so the finger itself starts the count again,
            // coming down and lifting.
            if isTouched != oldValue {
                restAgain()
            }
        }
    }

    /// Goes up with each finger that comes down on Home.
    @ObservationIgnored private(set) var touches = 0
    /// The row he left in the middle of the wheel. Home isn't drawn while a room is open, so the wheel asks for it when
    /// it comes back.
    @ObservationIgnored var wheelRow: String?
    /// What a tap on the wheel's middle row opens; nil when that is one of his things and not a room.
    @ObservationIgnored var front: HomeV2Door? {
        didSet {
            // The wheel is still turning to it.
            if front != oldValue {
                restAgain()
            }
        }
    }

    /// Home rests, for this many seconds. Set by the shell.
    @ObservationIgnored var rests: ((TimeInterval) -> Void)?
    @ObservationIgnored var restingSince: TimeInterval?
    /// The same with the mosaic still too: a glance ends it.
    @ObservationIgnored var stillSince: TimeInterval?

    // MARK: Tess (sheet 215)

    var tessOpen = false
    /// Her words are leaving; Home is still under her blur until they are gone.
    private(set) var tessLeaving = false
    let tessModel = TessLayerModel()
    let listener = SpeechListener()
    /// What he told her in the layer changed: its line and Undo stand beside her once the layer has closed.
    @ObservationIgnored private var changed: (line: String, records: [OpRecord], isHers: Bool, at: Date)?
    var tessHolding = false
    var tessVoice = 0.0
    var tessHeardAt: Date?
    var roomOpen = false
    var roomEntries: [RoomLogEntry] = []

    var layerOn: Bool {
        HomeMosaic.moodsIsOn && facts != nil && pick != nil
    }

    var active: Bool {
        scenePhase == .active
    }

    // MARK: The board's Now

    /// The board turned to a line: Now plays it. A line with no drawing (Notes, Money) leaves Now empty.
    func announce(_ notice: HomeNotice?) {
        guard let model else { return }
        let next = notice.flatMap(MosaicNowKind.of).map { MosaicNowReading(kind: $0.kind, opens: $0.opens) }
        guard next != announcement else { return }
        announcement = next
        if let facts {
            updateFaces(backdrop: model.settingsAreReal ? SettingsStore(engine: model.engine).read().backdrop
                : .tessPicks, read: facts, at: AppClock.now)
        }
    }

    private static let backShownKey = "homeMosaic.backShown"

    /// The last one thing, for the frames before the first pick is read; whether there was one.
    func showLastThing() -> Bool {
        guard let model, things.isEmpty,
              let last = HomeLastThing.load(isSample: model.isSample, now: AppClock.now) else { return false }
        things = [last]
        return true
    }

    /// Asks Core's picker what the day looks like now; "Welcome back" shows once per absence.
    func refreshPick() {
        guard let model else { return }
        let at = AppClock.now
        let routinesPart = RoutinesPartCache.part(model: model, now: at)
        let read = MosaicFacts.make(engine: model.engine, now: at)
        let away = DaysAway.shared.days(engine: model.engine, at: at)
        let picked = HomeThings.make(model: model, facts: read, routines: routinesPart, daysAway: away)
        (things, ahead) = (picked.ranked, picked.ahead)
        doneToday = DoneToday.things(engine: model.engine, now: at)
        if freeStep != nil {
            free = OneThings.freeTime(engine: model.engine, facts: read, plan: model.plan)
        }
        HomeLastThing.save(things.first, isSample: model.isSample, now: at)
        let backdrop = model.settingsAreReal ? SettingsStore(engine: model.engine).read().backdrop : .tessPicks
        scenery = facts.flatMap { MosaicScenePicker.pick(backdrop, facts: $0, place: nil, weather: nil) }
        updateFaces(backdrop: backdrop, read: read, at: at)
        faces.evening.finished(doneToday.map(DoneSky.Thing.init))
        thingIndex = min(thingIndex, max(things.count - 1, 0))
        var day = HomeSentence.inputs(
            engine: model.engine, plan: model.plan, moneyDue: .next(engine: model.engine, now: at),
            routines: routinesPart, now: at
        )
        RoutinesOnce.apply(&day, name: RoutinesOnce.trainingName(engine: model.engine, plan: model.plan, now: at),
                           part: routinesPart)
        dayClauses = HomeMosaic.firstThree(HomeSentence.compose(day))
        guard HomeMosaic.moodsIsOn else {
            pick = nil
            // The plain 199 mosaic still needs the day's facts.
            facts = read
            return
        }
        let now = AppClock.now
        let defaults = UserDefaults.standard
        var inputs = MosaicMoodInputs.make(engine: model.engine, facts: read, plan: model.plan,
                                           backShown: defaults.bool(forKey: Self.backShownKey),
                                           previous: pick.map { ($0.mood, $0.since) })
        inputs.daysAway = away
        // A second absence says "Welcome back" again: the flag clears once he has been about for a day or two.
        if inputs.daysAway < 3, defaults.bool(forKey: Self.backShownKey), !model.isSample {
            defaults.removeObject(forKey: Self.backShownKey)
        }
        let next = MosaicMoodPicker.pick(inputs)
        if next.mood == .back, !model.isSample {
            defaults.set(true, forKey: Self.backShownKey)
        }
        facts = read
        notices = RoutinesOnce.once(
            HomeNotices.ranked(engine: model.engine, facts: read, plan: model.plan,
                               moneyDue: .next(engine: model.engine, now: now), routines: routinesPart,
                               rain: Self.rainAhead(now: at), beside: picked.lead),
            name: RoutinesOnce.trainingName(engine: model.engine, plan: model.plan, now: now)
        )
        if next != pick {
            pick = next
        }
        playMoment(read)
    }

    // MARK: Moments

    /// Sheet 201: asks Core whether a moment is ready, and plays it. What has played and when stay in memory only.
    func playMoment(_ facts: MosaicFacts) {
        guard let model, HomeMosaic.momentsIsOn, moment == nil, onScreen, active else { return }
        let inputs = MosaicMomentInputs.make(engine: model.engine, facts: facts,
                                             quiet: MosaicMomentMapping.isQuiet(facts.now),
                                             last: MomentMemory.last, played: MomentMemory.played)
        guard let next = MosaicMomentSource.next(inputs) else { return }
        MomentMemory.played.insert(next.key)
        MomentMemory.last = (next.kind, facts.now)
        // A Done from a Next row already flew its tile and played its tap: only the sentence clause follows.
        if next.kind == .finished, let done = MomentMemory.handDoneAt,
           AppClock.now.timeIntervalSince(done) < MomentMemory.handWindow
        {
            momentClause = next.clause
            momentTask?.cancel()
            momentTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(3.2))
                guard !Task.isCancelled else { return }
                self.momentClause = nil
            }
            return
        }
        let played = MosaicMomentEvent(MosaicMomentMapping.moment(for: next))
        moment = played
        momentClause = next.clause
        switch MosaicMomentMapping.beat(next.kind) {
        case .soft: softBeats += 1
        case .tick: tickBeats += 1
        case .rigid: rigidBeats += 1
        }
        endLater(played)
    }

    /// Sheet 206: the apps list settled on an app, so the mosaic plays that app's glance.
    func playGlance(_ app: HomeApp) {
        guard layerOn, active else { return }
        if let moment, case .glance = moment.moment {} else if moment != nil {
            return
        }
        let played = MosaicMomentEvent(.glance(app: app))
        moment = played
        endLater(played)
    }

    private func endLater(_ played: MosaicMomentEvent) {
        momentTask?.cancel()
        momentTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(played.moment.duration))
            guard !Task.isCancelled, self.moment?.id == played.id else { return }
            self.endMoment()
        }
    }

    /// The moment is over (its time, a mood change, or leaving Home): the sentence turns back to the mood's lines.
    func endMoment() {
        momentTask?.cancel()
        momentTask = nil
        if moment != nil {
            moment = nil
        }
        if momentClause != nil {
            momentClause = nil
        }
    }

    /// "Sunset": the mosaic washes to dusk, holds for five seconds, and comes back.
    func playDusk() {
        guard layerOn, active else { return }
        // The evening shows the sunset itself.
        if faces.current?.kind == .evening, let facts, faces.evening.look(at: facts.sunset, for: 5) {
            return
        }
        dusk = true
        duskTask?.cancel()
        duskTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self.dusk = false
        }
    }

    // MARK: The one thing

    /// The hold finished a task: the op lands, the one Undo line speaks its shown label, and the next thing comes in.
    func finishThing(_ thing: HomeThing) -> Bool {
        guard let model, let id = thing.taskID,
              let record = try? model.engine.perform(SetTaskDone(task: id, done: true), by: .user).record
        else { return false }
        MomentMemory.handDoneAt = AppClock.now
        withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) { model.touch() }
        TessVoice.shared.say(thing.undoLine ?? "Done", undo: record)
        return true
    }

    /// Sheet 213: the sign for the thing now showing, in its accent. A task's accent is ink, so it does not wash.
    var signSpec: MosaicSignSpec? {
        guard let thing = freeThing ?? hourThing ?? (things.indices.contains(thingIndex) ? things[thingIndex] : nil)
        else { return nil }
        let alt: Color? = thing.accent == .birthday ? Color(light: 0xB0466A, dark: 0xE07A9A) : nil
        return MosaicSignSpec(kind: ThingSignKind(thing.kind), accent: thing.accentColor, alt: alt,
                              washes: thing.accent != .ink, slot: signSlot, token: thing.id)
    }

    /// A swipe on the space: the next thing (left) or the previous (right), wrapping; whether the page turned.
    func turnThing(_ dx: CGFloat) -> Bool {
        if freeStep != nil {
            // Back to what comes first.
            forgetFree()
            thingIndex = 0
            return true
        }
        if hourThing != nil {
            // Back to now, where the things take turns.
            faces.evening.goBack()
            return true
        }
        guard let step = OneThingSwipe.step(index: thingIndex, count: things.count, dx: dx) else { return false }
        thingIndex = step.entering
        return true
    }

    /// A tap goes to the thing's own target: its object, its app's room, Today, or the weather. A workout under way or
    /// set aside goes straight back to its set.
    func openThing(_ thing: HomeThing) {
        // "Rest" is all there is.
        guard freeThing == nil || free[freeStep ?? 0].first != nil, !pickUpWorkout(thing) else { return }
        switch thing.target {
        case let .object(id):
            model?.path.append(Route.object(id))
        case let .room(app):
            present(Self.link(for: app))
        case .madeRoom:
            // The view opens it with `openMadeRoom`; not wired yet.
            break
        case .today, .weather:
            present(.today)
        }
    }

    /// Whether the thing was a workout he is in or set aside, now open at its set.
    private func pickUpWorkout(_ thing: HomeThing) -> Bool {
        guard let model, thing.kind == .training else { return false }
        if let running = model.processes.running(), let subject = running.subject, thing.id == "going-\(subject.id)" {
            guard model.session?.workout.id == subject.id else { return false }
            model.isWorkoutPresented = true
            return true
        }
        guard let aside = model.processes.ledger(now: AppClock.now).first(where: { thing.id == "aside-\($0.id)" })
        else { return false }
        // Another workout running refuses this one; Tess has said so, and he stays here.
        model.resume(aside)
        return true
    }

    // MARK: Opening rooms

    /// The mosaic's centre in global points, where a doorway starts when no word was tapped.
    var mosaicCentre: CGPoint {
        let size = HomeMosaic.moodsMosaicSize
        return CGPoint(x: pageWidth - HomeMosaic.gutter - size.width / 2,
                       y: scrollMinY - scroll.value + coreTop + size.height / 2)
    }

    /// A word was tapped: the doorway starts from its centre.
    func doorwayFrom(_ frame: CGRect, _ open: () -> Void) {
        doorwayOrigin = CGPoint(x: frame.midX, y: frame.midY)
        open()
    }

    static func link(for app: AppID) -> HomeLink {
        switch HomeApp(appID: app) {
        case .kitchen: .recipes
        case .money: .money
        case .notes: .notes
        case .lists: .lists
        case .training: .training
        default: .review
        }
    }

    /// A room word on the board: Galley opens its landing as a door; the rest open their link.
    func openRoomWord(_ app: AppID) {
        if LandingSwitch.isOn, HomeApp(appID: app) == .kitchen {
            if openDoorInShell?(.app(.kitchen)) == true {
                return
            }
            roomDoor = .app(.kitchen)
        } else {
            present(Self.link(for: app))
        }
    }

    /// Opens a room: the standing shell takes it when it can (its places change in place); else the doorway plays
    /// from the tapped word, or the mosaic's centre, into the room's own page.
    func present(_ target: HomeLink) {
        if openInShell?(target) == true {
            doorwayOrigin = nil
            return
        }
        guard let model else { return }
        model.doorway.play(from: doorwayOrigin ?? mosaicCentre, accent: Self.doorwayAccent(target), reverse: false,
                           reduceMotion: reduceMotion, navigate: { Self.withoutAnimation { self.link = target } })
        doorwayOrigin = nil
    }

    /// "Close" or the edge: the doorway back into the mosaic.
    func dismissLink() {
        guard let model else { return }
        let accent = link.map(Self.doorwayAccent) ?? Theme.Colors.ink
        model.doorway.play(from: mosaicCentre, accent: accent, reverse: true, reduceMotion: reduceMotion,
                           navigate: { Self.withoutAnimation { self.link = nil } })
    }

    static func doorwayAccent(_ target: HomeLink) -> Color {
        switch target {
        case .training: HomeApp.training.accent
        case .recipes, .groceries, .pantry, .pasteRecipe: HomeApp.kitchen.accent
        case .money: HomeApp.money.accent
        case .notes: HomeApp.notes.accent
        case .lists: HomeApp.lists.accent
        case .review: HomeApp.routines.accent
        case .today, .settings: Theme.Colors.ink
        }
    }

    static func withoutAnimation(_ body: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, body)
    }

    // MARK: Tess

    /// Hold: her layer opens at once and she listens, on this phone only, until he lets go.
    func holdBegan() {
        guard layerOn, active else { return }
        if !tessOpen || tessLeaving {
            tessTapped()
        }
        tessHolding = true
        tessModel.stateLine = "Listening. Slide left to let it go"
        listener.onFinish = { [weak self] text in
            if let text {
                self?.tessSpoke(text)
            }
        }
        if let model {
            listener.lexicon = model.spokenNames()
        }
        Task {
            if let refusal = await listener.start(hold: true) {
                tessHolding = false
                tessModel.stateLine = refusal.line
            }
        }
    }

    func holdEnded(cancelled: Bool) {
        guard tessHolding else { return }
        tessHolding = false
        tessVoice = 0
        listener.stop(send: !cancelled)
        tessModel.liveSpeech = ""
        tessModel.stateLine = ""
    }

    func tessSpoke(_ text: String) {
        tessHeard(text)
    }

    /// Double tap: quiet for an hour (a tap wakes her).
    func tessQuiet() {
        if tessModel.isQuiet() {
            tessModel.wake()
        } else {
            tessModel.quietForAnHour()
        }
    }

    /// Swipe up: her room, from her corner.
    func openRoom() {
        guard let model else { return }
        roomEntries = TessRoomLog.today(engine: model.engine, now: AppClock.now)
        withTesseraAnimation(Theme.Motion.house, reduceMotion: false) { roomOpen = true }
    }

    /// A tap on her: opens her layer (closes it if it is open).
    func tessTapped() {
        guard let model, layerOn, active else { return }
        if tessLeaving {
            // Tapped again while she was closing: she opens afresh, with Home still stepped back.
            tessClosed()
        }
        if tessOpen {
            closeTess()
        } else {
            tessModel.open(engine: model.engine, classes: model.classes, facts: facts) { agent in
                agent == AgentSpec.training.name ? AgentSpec.training.title : agent
            }
            tessOpen = true
        }
    }

    /// Her words leave first, as they stand. Then Home sharpens, so the two are never read over each other.
    func closeTess() {
        guard tessOpen else {
            tessClosed()
            return
        }
        guard !tessLeaving else { return }
        tessLeaving = true
        Task {
            try? await Task.sleep(for: TessBackdrop.leaves)
            if tessLeaving {
                tessClosed()
            }
        }
    }

    private func tessClosed() {
        tessLeaving = false
        tessModel.close()
        tessOpen = false
        if model?.roomTalk.isInLayer == true {
            model?.closeRoomTalk()
        }
        sayChanged()
    }

    /// Undo can't be read under her open layer, so its 10 s start when that has gone.
    private func sayChanged() {
        guard let model, let made = changed, !tessOpen else { return }
        changed = nil
        guard Date().timeIntervalSince(made.at) < 60, made.records.contains(where: { $0.state != .undone }) else {
            return
        }
        if made.isHers {
            // An answer can be long; the line says only what was changed.
            model.sayChange(made.records, refused: [], by: .tess)
        } else {
            TessVoice.shared.say(made.line, taking: made.records, in: model)
        }
    }

    /// What she says to a reply he picked (the phone's own answers; nothing leaves the phone here).
    func tessAnswer(_ reply: String) -> String? {
        if let model, let option = model.pendingHeardSet?.options.first(where: { $0.words == reply }) {
            let asked = Date()
            let line = model.answer(option)
            keepChange(line, since: asked, isHers: false)
            tessModel.offer(["That's all"])
            return line.isEmpty ? nil : line
        }
        if let model, reply == HeardSetWords.noWord, let ask = model.pendingHeardSet {
            tessModel.offer(["That's all"])
            return model.decline(ask)
        }
        return switch reply {
        case "Show me": "Here it is"
        default: "Okay"
        }
    }

    /// Typed words: she answers on the phone, with one plain reply to end it. Said while she is still at an
    /// earlier one, they wait at the bottom of the conversation and take their place in it when their turn comes.
    func tessHeard(_ text: String) {
        hear(text) { await $0.asked(text, onTurn: $1) }
    }

    /// "Go on" at Home's foot: Tess's layer opens, since her answer comes there, and what was held is done.
    func goesOn() {
        if !tessOpen || tessLeaving {
            tessTapped()
        }
        tessGoesOn()
    }

    /// "Go on" or "Again" in the layer: what was held, in order.
    func tessGoesOn() {
        for ask in model?.tessLive?.run.line.takeOffer() ?? [] {
            hear(ask.text) { await $0.asked(ask, onTurn: $1) }
        }
    }

    private func hear(_ text: String,
                      by ask: @escaping @MainActor (AppModel, @escaping @MainActor () -> Void) async -> AppModel.Asked)
    {
        guard let model else { return }
        let talk = model.roomTalk
        let asked = Date()
        tessModel.draft = ""
        Task {
            let answer = await ask(model) { [weak self] in
                // The room's last answer joins the lines above, and what he says now goes under it.
                if !talk.isBusy {
                    self?.tessModel.keep(talk)
                    talk.close()
                }
                self?.tessModel.hear(text, at: asked, stored: false)
            }
            guard !answer.isQuiet else { return }
            keepChange(answer.line, since: asked, isHers: answer.toRoom || answer.source == .claude)
            if answer.toRoom {
                // The room said its own (or he stopped it, or closed the layer): its words are on screen already.
                guard !talk.isInLayer, !answer.line.isEmpty else {
                    if tessOpen, talk.isInLayer {
                        tessModel.offer(["That's all"])
                    }
                    return
                }
            }
            if model.lastKeepsWords, tessModel.draft.isEmpty {
                // Nobody could read it and it isn't kept as a note: his words are back in the box to say again.
                tessModel.draft = text
            }
            tessModel.answer(answer.line.isEmpty ? "Got it" : answer.line, to: text, at: asked, saved: answer.saved,
                             by: TessLayerModel.AnswerSource(answer.source, keyPresent: model.claudeKeyPresent,
                                                             failure: answer.failure))
            offerReplies(after: answer.line)
        }
    }

    /// "80 for 8?" is answered by a tap on the set, for as long as a "yes" would do. Otherwise there is only the end.
    private func offerReplies(after line: String) {
        guard let ask = model?.pendingHeardSet, ask.line == line else {
            tessModel.offer(["That's all"])
            return
        }
        let words = ask.options.prefix(2).map(\.words) + [HeardSetWords.noWord]
        tessModel.offer(words)
        Task {
            try? await Task.sleep(for: HeardSetWords.stays)
            if tessModel.replies == words {
                tessModel.offer(["That's all"])
            }
        }
    }

    /// What was changed by something he said at `asked`, if anything was.
    private func keepChange(_ line: String, since asked: Date, isHers: Bool) {
        guard let records = model?.newestCapture.filter({ $0.createdAt >= asked }), !records.isEmpty else { return }
        changed = (line, records, isHers, Date())
        sayChanged()
    }

    // MARK: Coming and going

    func phaseChanged(_ phase: ScenePhase) {
        scenePhase = phase
        if phase == .active {
            // After two minutes or more away the space is back on its first thing.
            if let left = thingsLeftAt, Date().timeIntervalSince(left) >= MosaicPager.awaySeconds {
                thingIndex = 0
                faces.goHome()
            }
            thingsLeftAt = nil
            pager.returned(at: Date())
        } else if phase == .background {
            thingsLeftAt = Date()
            forgetFree()
            pager.leave(at: Date())
        }
    }

    /// The faces turn on the line clock, a few times a second to keep time, never under a touch.
    func tickFaces() {
        let now = AppClock.now
        if active, link == nil, moment == nil, !tessOpen, onScreen, model?.session == nil, LakeDays.isNewYear(now) {
            // The year turns over the town.
            faces.goHome()
            if faces.current?.kind == .evening {
                faces.evening.goBack()
                faces.evening.celebrate(now)
            }
        }
        faces.tick(now: now, environment: .init(
            reduceMotion: reduceMotion, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
            quiet: MosaicMomentMapping.isQuiet(now), turnsByItself: HomeMosaic.facesTurnByThemselves,
            paused: !active || link != nil || moment != nil || tessOpen || !onScreen || faces.evening.isAway
                || faces.evening.life.isMoving
        ))
        tickRest()
    }
}
