import SwiftUI
import TesseraTess

/// What the screen asks of its host; the host writes to the engine (the state is only the screen's own bookkeeping).
struct WorkoutModeActions {
    var close: () -> Void = {}
    /// A set was logged: the lift's id, its weight and reps.
    var logged: (_ liftID: String, _ weight: Double, _ reps: Int) -> Void = { _, _, _ in }
    /// It is over: with its last set, or because he finished it.
    var finished: (_ withSet: Bool) -> Void = { _ in }
    /// The last logged set was taken back (Undo, 10 s).
    var undone: () -> Void = {}
    /// He said how the last logged set of a lift felt, or took that back (nil).
    var felt: (_ liftID: String, _ felt: WorkoutModeState.Felt?) -> Void = { _, _ in }
    /// Planned sets of a lift were left out, or, below zero, are to do again.
    var skipped: (_ liftID: String, _ sets: Int) -> Void = { _, _ in }
    /// The state changed (Live Activity, resume, the rest).
    var changed: (WorkoutModeState) -> Void = { _ in }
    /// The names he may say, asked for as he touches to talk.
    var names: () -> VoiceLexicon = { VoiceLexicon() }
}

/// Workout mode, the whole blackboard (sheets 327, 325 and 413): slate full bleed, everything in chalk, the Deck's bar
/// lying on it. Everything from the lift's name to the plates is one touch: he says the set there, and what is heard is
/// written where the number is.
///
/// The boards read only `WorkoutModeState`'s derived values and `WorkoutSpots`' places, so a revision of the look slots
/// in there without touching the words or the moves.
struct WorkoutModeScreen: View {
    @State var state: WorkoutModeState
    var actions = WorkoutModeActions()
    var ear = WorkoutEar.deaf
    /// The bar's own facts for each lift, by the lift's id.
    var barLifts: [String: DeckBarLift] = [:]
    /// Opened from the Deck: its bar comes down onto the slate.
    var comesFromDeck = false

    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openURL) private var openURL
    @State var talk = WorkoutTalk()
    @State var bar = DeckBar(rollsIn: false)
    @State var cue = HapticCue()
    @State var undoPoint: UndoPoint?
    /// The set that has just landed, still on its board: the engine has it already.
    @State var landing: WorkoutModeState?
    @State var landingTick = 0.0
    @State var landed: Task<Void, Never>?
    /// The slate has opened and the bar lies in its place.
    @State private var isOpen = false
    @State private var showsWords = false
    @State private var dragSteps = 0
    @State private var dragAxis: Axis?
    /// Sheet 338: the board as it was, wiped off by the eraser band.
    @State private var wipeImage: Image?
    @State private var wipeTime = 0.0
    @State private var wipeDirection = EraserBand.Direction.leftToRight
    @State private var size = CGSize.zero

    /// What Undo beside Tess takes back, one thing at a time.
    struct UndoPoint {
        enum Kind {
            case set, felt
            /// Something he said about the sets to come, and the sets it left out.
            case change(before: WorkoutModeState, skipped: [(lift: String, sets: Int)])
        }

        /// "80 × 8", over the word. After Undo it says what went.
        var line: String
        var kind: Kind?
        var until: Date
    }

    static let dragStep: CGFloat = 26
    /// A finger that slides less than this has touched, however wet it is.
    static let touchSlop: CGFloat = 14
    /// The set's board stays this long after it landed.
    static let landingStays = 0.5
    static let landingStaysStill = 0.9
    private static let opening = Animation.spring(Spring(duration: 0.76, bounce: 0.1))

    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.height / WorkoutSpots.screen.height
            ZStack(alignment: .topLeading) {
                WorkoutTalkFeed(talk: talk) { bar.lean($0) }
                slateBar(scale: scale)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    let now = AppClock.now
                    content(now: now, scale: scale)
                        .onChange(of: now.timeIntervalSinceReferenceDate.rounded()) { _, _ in tick(now) }
                }
                .opacity(showsWords ? 1 : 0)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .onAppear { size = proxy.size }
            .onChange(of: proxy.size) { _, new in size = new }
        }
        .ignoresSafeArea()
        .background { BlackboardSlate(dark: true).ignoresSafeArea() }
        .tesseraFeedback(cue)
        .gesture(swipe)
        .preferredColorScheme(.dark)
        .statusBarHidden(false)
        // The lines scale with Dynamic Type up to xxxLarge (AX sizes use that layout); the display numerals never
        // scale.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .onAppear(perform: open)
        .onDisappear { talk.drop() }
        .onChange(of: barKey) { _, _ in loadBar() }
        #if DEBUG
            .task { await WorkoutTalkWalk.playIfRequested(on: self) }
        #endif
    }

    // MARK: The bar

    private struct BarKey: Equatable {
        var lift: String
        var weight: Double?
    }

    /// The board that is drawn: the set that just landed stays up for a moment.
    var shown: WorkoutModeState {
        landing ?? state
    }

    private var barKey: BarKey {
        BarKey(lift: shown.current.id, weight: talk.soFar.weight ?? shown.currentSet?.weight)
    }

    private var hasBar: Bool {
        barLifts[shown.current.id].map { $0.kind != .body } ?? false
    }

    func loadBar() {
        guard !shown.isResting, let lift = barLifts[shown.current.id] else { return }
        bar.show(DeckBarFacts(lifts: [lift]), focus: nil)
        guard let weight = barKey.weight else { return }
        bar.put(weight, side: lift.kind == .bar ? plates(for: weight).perSide : [])
    }

    private func plates(for weight: Double) -> PlateLoad {
        GreedyPlateMath().load(target: weight, bar: state.inventory.bar, inventory: state.inventory)
    }

    @ViewBuilder
    private func slateBar(scale: CGFloat) -> some View {
        let isUp = hasBar && !shown.isResting && !shown.isDone && !isAsked
        DeckBarOnSlate(bar: bar, size: isOpen ? 0.7 : 1)
            .offset(y: isOpen ? WorkoutSpots.barTop * scale : DeckBarOnSlate.deckLine - DeckBarOnSlate.line)
            .opacity(isUp ? 1 : 0)
            .tesseraAnimation(value: isUp)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The slate opens behind the bar, the bar comes down from the Deck's place to its own, and the words come after.
    private func open() {
        loadBar()
        guard comesFromDeck, !reduceMotion, !isOpen else {
            isOpen = true
            showsWords = true
            return
        }
        withTesseraAnimation(Self.opening, reduceMotion: reduceMotion) { isOpen = true }
        withTesseraAnimation(.easeOut(duration: 0.3).delay(0.46), reduceMotion: reduceMotion) { showsWords = true }
    }

    // MARK: Layout

    private func content(now: Date, scale: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            top(now: now, scale: scale)
            touch(now: now, scale: scale)
            board(now: now, scale: scale)
            if let wipeImage {
                AnimatedEraserWipe(snapshot: wipeImage, time: wipeTime, direction: wipeDirection)
                    .frame(width: size.width, height: size.height)
            }
            if showsLifts {
                steps.at(WorkoutSpots.lifts, scale: scale, alignment: .topTrailing)
            }
            if isAsked {
                question(scale: scale)
            } else {
                foot(now: now, scale: scale)
            }
            WorkoutTess(isListening: talk.isListening) { touchedToTalk() }
                .at(WorkoutSpots.tess, scale: scale, alignment: .center)
            // What the sizes drop from the screen is still said: VoiceOver reads everything.
            Text(spoken(now: now))
                .font(.system(size: 1)).opacity(0.01)
                .frame(width: 2, height: 2)
                .accessibilityIdentifier("mode.spoken")
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    @ViewBuilder
    private func board(now: Date, scale: CGFloat) -> some View {
        let drawn = shown
        if drawn.isDone {
            WorkoutDoneBoard(state: drawn, scoreboard: drawn.scoreboard(at: now), scale: scale)
        } else if drawn.isResting {
            WorkoutRestBoard(state: drawn, now: now, scale: scale, load: load(of: drawn, now: now), line: restLine,
                             lineColor: talk.isListening ? Chalk.white : Chalk.quiet, isAsked: isAsked,
                             onFelt: { applyFelt($0) })
        } else {
            WorkoutSetBoard(state: drawn, scoreboard: drawn.scoreboard(at: now), model: drawn.board(at: now),
                            scale: scale, load: load(of: drawn, now: now), isListening: talk.isListening,
                            soFar: landing == nil ? talk.soFar : WorkoutEar.SoFar(), line: setLine,
                            lineColor: setLineColor, landing: landing == nil ? nil : landingTick, isAsked: isAsked)
        }
    }

    /// "Each side 25 + 5", or how the weight is held; the next set's in a rest.
    private func load(of drawn: WorkoutModeState, now _: Date) -> String {
        guard let target = drawn.saidTarget else { return "" }
        let lift = drawn.lifts[target.lift]
        guard !lift.isWarmUp else { return "" }
        let weight = drawn.isResting ? lift.sets[target.set].weight : barKey.weight ?? lift.sets[target.set].weight
        let line = switch barLifts[lift.id]?.kind ?? (lift.equipment == .barbell ? .bar : .stack) {
        case .bar: plates(for: weight).line
        case .dumbbell: "one in each hand"
        case .stack: "pin to \(PlateLoad.number(weight))"
        case .body: ""
        }
        return line.prefix(1).uppercased() + line.dropFirst()
    }

    /// The line under the number.
    private var setLine: String {
        if landing != nil {
            return "Logged"
        }
        if talk.isListening {
            return talk.words.isEmpty ? talk.waiting : talk.words
        }
        if let line = talk.note ?? state.unsavedNote {
            return line
        }
        return talk.showsHint && !state.current.isWarmUp ? WorkoutTalk.hint : ""
    }

    private var setLineColor: Color {
        if landing != nil || talk.isListening && talk.words.isEmpty {
            return Chalk.blue
        }
        return talk.isListening ? Chalk.white : Chalk.quiet
    }

    /// What stands under "Then" in a rest; nil leaves "How did it feel" there.
    private var restLine: String? {
        talk.isListening ? (talk.words.isEmpty ? talk.waiting : talk.words) : talk.note
    }

    /// The lifts list shows at default type and not in a rest, a question or Done; it is the first thing larger type
    /// drops.
    private var showsLifts: Bool {
        !shown.isResting && !shown.isDone && !isAsked && typeSize <= .large
    }

    /// Everything the screen may drop, as one line for VoiceOver.
    private func spoken(now: Date) -> String {
        let board = state.scoreboard(at: now)
        let lifts = state.lifts.map { "\($0.name), \($0.isSkipped ? "skipped" : "\($0.setsLeft) sets left")" }
            .joined(separator: ". ")
        return [board.header, board.info1, board.info2, lifts].filter { !$0.isEmpty }.joined(separator: ". ")
    }

    @ViewBuilder
    private func top(now: Date, scale: CGFloat) -> some View {
        let band = state.band(at: now)
        Button(action: actions.close) {
            Text(state.title).font(Chalk.font(24, relativeTo: .title2)).foregroundStyle(Chalk.blue)
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("\(state.title), back")
        .accessibilityIdentifier("mode.title")
        .at(WorkoutSpots.title, scale: scale)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(band.doneAbout.lowercased()).font(Chalk.font(16)).foregroundStyle(Chalk.quiet)
                .accessibilityIdentifier("mode.doneAbout")
            Text(band.clock).font(Chalk.font(20)).monospacedDigit().foregroundStyle(Chalk.white)
                .accessibilityIdentifier("mode.clock")
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .at(WorkoutSpots.clock, scale: scale, alignment: .trailing)
        if !state.isDone {
            HoldToFinishWords { finish(now) }
                .accessibilityIdentifier("mode.hold")
                .at(WorkoutSpots.hold, scale: scale, alignment: .trailing)
        }
    }

    /// The word he presses, and Undo beside Tess with what it takes back over it.
    @ViewBuilder
    private func foot(now: Date, scale: CGFloat) -> some View {
        Button { verb(now) } label: {
            Text(verbWord).font(Chalk.font(46, relativeTo: .largeTitle)).foregroundStyle(Chalk.blue)
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .accessibilityHint(talk.isListening ? "" : "Or swipe up")
        .accessibilityIdentifier("mode.verb")
        .at(WorkoutSpots.verb, scale: scale)
        if talk.isListening {
            Text("listening").font(Chalk.font(17)).foregroundStyle(Chalk.quiet)
                .lineLimit(1).minimumScaleFactor(0.6)
                .at(WorkoutSpots.verbNote, scale: scale, alignment: .topLeading)
                .accessibilityHidden(true)
        }
        if let undoPoint, now < undoPoint.until {
            ZStack(alignment: .topTrailing) {
                if undoPoint.kind != nil {
                    // The line over the word is part of the touch.
                    Button { takeBack(now) } label: {
                        Text("Undo").font(Chalk.font(32, relativeTo: .title2)).foregroundStyle(Chalk.blue)
                            .lineLimit(1).minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("mode.undo")
                    .accessibilityHint("Takes it back")
                }
                Text(undoPoint.line).font(Chalk.font(22, relativeTo: .callout)).foregroundStyle(Chalk.quiet)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("mode.receipt")
            }
            .at(WorkoutSpots.undo, scale: scale, alignment: .topTrailing)
        }
    }

    private var verbWord: String {
        if talk.isListening {
            return "Stop"
        }
        if state.isDone {
            return "Close"
        }
        return shown.isResting ? "Start now" : "Done"
    }

    // MARK: What she asks

    var isAsked: Bool {
        landing == nil && !state.isDone && (talk.prompt != nil || state.question != nil)
    }

    private func question(scale: CGFloat) -> some View {
        let options: [String] = switch talk.prompt {
        case .finish: ["Finish now"]
        case let .skipWhich(picks): picks.map(\.name)
        case nil: state.question?.options.map(\.words) ?? []
        }
        let lead = switch talk.prompt {
        case .finish: state.setsLeft(skipping: 0) == 1 ? "1 set left" : "\(state.setsLeft(skipping: 0)) sets left"
        case .skipWhich: "Skip which one"
        case nil: state.question?.lead ?? ""
        }
        let isHeard = talk.isListening && !talk.words.isEmpty
        return WorkoutAskBoard(
            lead: isHeard ? talk.words : lead, leadColor: isHeard ? Chalk.white : Chalk.quiet, options: options,
            scale: scale, hasYes: options.count == 1, onPick: { pick($0) }, onYes: { pick(0) }, onNo: { declined() }
        )
    }

    // MARK: The lifts

    /// Four of the lifts down the right edge, the one he is on among them: tap one to jump.
    private var steps: some View {
        let all = Array(state.lifts.enumerated())
        let first = min(max(state.focus - 1, 0), max(all.count - 4, 0))
        return VStack(alignment: .trailing, spacing: 0) {
            ForEach(all[first ..< min(first + 4, all.count)], id: \.element.id) { index, lift in
                Button {
                    changeLift(to: index, direction: .forTap(from: state.focus, to: index))
                } label: {
                    HStack(spacing: 6) {
                        if lift.isComplete, !lift.isSkipped {
                            DrawnTick(progress: 1, color: Chalk.faint)
                        }
                        Text(lift.name).strikethrough(lift.isSkipped, color: Chalk.quiet)
                        if !lift.isComplete {
                            Text("\(lift.setsLeft)").foregroundStyle(Chalk.quiet)
                        }
                    }
                    .font(Chalk.font(index == state.focus ? 24 : 21, relativeTo: .callout))
                    .foregroundStyle(index == state.focus ? Chalk.blue : (lift.isComplete ? Chalk.faint : Chalk.white))
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .frame(height: WorkoutSpots.liftRow)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("\(lift.name), \(lift.isSkipped ? "skipped" : "\(lift.setsLeft) sets left")")
                .accessibilityIdentifier("mode.step.\(index)")
            }
        }
    }

    // MARK: Touch

    /// One touch from the lift's name to the plates (from "Rest" to the strokes in a rest). A knuckle is enough.
    private func touch(now: Date, scale: CGFloat) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(numberDrag)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(touchLabel(now: now))
            .accessibilityIdentifier("mode.ear")
            .accessibilityAction { touchedToTalk() }
            .accessibilityAdjustableAction { direction in
                changeWeight(by: direction == .increment ? 1 : -1)
            }
            .at(shown.isResting ? WorkoutSpots.restEar : WorkoutSpots.ear, scale: scale)
            .allowsHitTesting(!state.isDone && landing == nil && !isAsked)
            .accessibilityHidden(state.isDone)
    }

    /// "Bench press, 80 kilograms for 8, set 2 of 3. Say your set".
    private func touchLabel(now: Date) -> String {
        if talk.isListening {
            return "Listening"
        }
        if let left = state.restRemaining(at: now) {
            return "Rest, \(Int(left.rounded(.up))) seconds left. Say your next set"
        }
        let board = state.scoreboard(at: now)
        guard let set = state.currentSet, !state.current.isWarmUp else {
            return "\(state.current.name), \(board.main) \(board.unit)"
        }
        let unit = state.unit == .pounds ? "pounds" : "kilograms"
        return "\(state.current.name), \(PlateLoad.number(set.weight)) \(unit) for \(set.reps), "
            + "\(board.header.lowercased()). Say your set"
    }

    private var numberDrag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let dx = value.translation.width, dy = value.translation.height
                if dragAxis == nil, max(abs(dx), abs(dy)) >= Self.touchSlop {
                    dragAxis = abs(dx) > abs(dy) ? .horizontal : .vertical
                }
                guard dragAxis == .vertical, !state.isResting else { return }
                let steps = Int((-dy / Self.dragStep).rounded(.towardZero))
                changeWeight(by: steps - dragSteps)
                dragSteps = steps
            }
            .onEnded { value in
                let axis = dragAxis
                dragAxis = nil
                dragSteps = 0
                switch axis {
                case nil: touchedToTalk()
                case .horizontal: swiped(value.translation)
                case .vertical: if state.isResting {
                        swiped(value.translation)
                    }
                }
            }
    }

    private func changeWeight(by steps: Int) {
        guard steps != 0, !talk.isListening, state.drag(steps: steps) else { return }
        // What he said before no longer matches what stands there.
        if case .change = undoPoint?.kind {
            undoPoint = nil
        }
        cue.play(.selection)
        actions.changed(state)
    }

    /// Swipe up anywhere else does the verb; across turns to the next or previous lift.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 40).onEnded { swiped($0.translation) }
    }

    private func swiped(_ move: CGSize) {
        if abs(move.height) > abs(move.width), move.height < -80 {
            swipedUp()
        } else if abs(move.width) > abs(move.height), abs(move.width) > 70, !isAsked, landing == nil {
            changeLift(to: state.focus + (move.width < 0 ? 1 : -1), direction: .forSwipe(dx: move.width))
        }
    }

    /// Yes to one set. To two it does nothing, so he can't save the wrong one by habit, and finishing needs a touch.
    private func swipedUp() {
        guard isAsked else { return verb(AppClock.now) }
        if talk.prompt == nil, state.question?.options.count == 1 {
            pick(0)
        }
    }

    func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
        }
    }

    /// Wipes the board as it is now off with the eraser (460 ms), in `direction`, revealing what the state changes to
    /// behind it (called just before the change). Reduce Motion: nothing is made, the swap is plain.
    func wipeBoard(_ now: Date, direction: EraserBand.Direction) {
        guard !reduceMotion, size.width > 0, size.height > 0 else { return }
        wipeDirection = direction
        let layer = board(now: now, scale: size.height / WorkoutSpots.screen.height)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: layer)
        renderer.scale = displayScale
        guard let image = renderer.uiImage else { return }
        wipeImage = Image(uiImage: image)
        wipeTime = 0
        withTesseraAnimation(.linear(duration: EraserBand.duration), reduceMotion: reduceMotion) { wipeTime = 1 }
        Task {
            try? await Task.sleep(for: .seconds(EraserBand.duration + 0.05))
            wipeImage = nil
        }
    }

    private func tick(_ now: Date) {
        guard landing == nil, state.isResting else { return }
        // He is saying something: the rest is over when he has finished, so his words land where he said them.
        guard !talk.isListening, let left = state.restRemaining(at: now), left <= 0 else { return }
        wipeBoard(now, direction: .leftToRight)
        state.tick(at: now)
        cue.play(.timeUp)
        talk.quiet()
        loadBar()
        actions.changed(state)
    }
}

/// Tess in her corner of the slate. She only looks: up from her corner while she listens. A touch is the
/// same as touching the number.
struct WorkoutTess: View {
    let isListening: Bool
    let onTouch: () -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        Button(action: onTouch) {
            TessSoul(mode: isListening ? .listening : .idle, hostScale: 0.72, eyes: model.tessHasEyes,
                     gaze: isListening ? .atHim : .ahead)
                .scaleEffect(0.72)
                .frame(width: 46, height: 40)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .environment(\.onWorkoutGround, true)
        .accessibilityLabel("Tess")
        .accessibilityHint("Listens to your set")
        .accessibilityIdentifier("mode.tess")
    }
}
