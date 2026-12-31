import SwiftUI

/// The standing shell (sheet 283 v5): the screen never slides. One persistent `PlaceHost` per place sits in a ZStack
/// at its v4 frame and is never torn down; going anywhere hands each place new content and the place changes it in
/// its own way. Layout changes merge places (Switcher + Needs into the Door title; Widget, Glyph, Dial and Door
/// summary into the Page) and back splits them. No NavigationStack push.
struct ShellView<Room: RoomContent>: View {
    let room: Room
    let navigator: ShellNavigator
    /// The room's color. Nothing behind the places is tinted with it.
    let accent: Color
    var act: (ShellIntent) -> Void

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The page behind the places; nil is the theme's page (Lookout draws its sky plate here).
    @Environment(\.shellBackdrop) private var backdrop
    @State private var shown: [Place: SlotContent] = [:]
    @State private var styles: [Place: PlaceStyle] = [:]
    @State private var layout: LayoutKind = .landing
    @State private var busy: Set<Place> = []
    @State private var appliedRoute: ShellRoute?
    @State private var driver: Task<Void, Never>?
    /// A route change is playing: a change of state waits for it (the change reads the latest content as it goes and
    /// catches up when it ends), so it never swaps a place's content out from under the route's own moves.
    @State private var changing = false
    /// The newest screen the room gave. A route change runs in a task that keeps the room it started with, so what
    /// arrives while it plays (a forecast, a save) is read from here, never from that old room.
    @State private var latest: Screen?
    /// The back edge's pull in points (sheet 283 v6): the screen never moves; content softens as it grows.
    @State private var pull: CGFloat = 0
    /// Sheet 302: one soft haptic as the pull crosses the commit point (once per pull).
    @State private var pullCue = HapticCue()
    @State private var pullArmed = false
    /// The words of a small line on their way to the page they opened (sheet 427).
    @State private var flight = WordFlight()
    /// Words that change now are rolling over to another unit (sheet 426).
    @State private var rolling = false

    private var reduceMotion: Bool {
        systemReduceMotion || ShellProbe.reduceMotion
    }

    private var target: Screen {
        var screen = room.screen(for: navigator.route, state: navigator.state)
        // A thing opened straight from the landing goes back there, so the word at the top right says so.
        if let home = ShellBack.home(navigator.stack, on: screen) {
            screen.slots[.navWord] = home
        }
        return screen
    }

    var body: some View {
        let next = target
        GeometryReader { proxy in
            let scale = max(0.86, min(1.1, proxy.size.height / 874))
            let dx = (proxy.size.width - 402) / 2
            ZStack(alignment: .topLeading) {
                ForEach(Place.allCases, id: \.self) { place in
                    let rect = ShellLayout.screenRect(place, in: layout, scale: scale, typeSize: typeSize)
                    PlaceHost(place: place, content: shown[place], style: styles[place] ?? .rest, size: rect.size,
                              reduceMotion: reduceMotion, navigator: navigator, act: act)
                        .offset(x: rect.minX + dx, y: rect.minY)
                        .modifier(MastheadSteps(
                            place: place,
                            shown: shown[place]?.id,
                            changing: navigator.change != nil
                        ))
                        .transformEnvironment(\.contentTransition) { transition in
                            if rolling {
                                transition = .numericText()
                            }
                        }
                        .modifier(TessLineRoom(place: place, rect: rect.offsetBy(dx: dx, dy: 0)))
                        .modifier(BackPull(place: place, amount: pullAmount, reduceMotion: reduceMotion))
                        // The picture lies over the widget: a swipe or a tap that starts on it is the widget's.
                        .allowsHitTesting(shown[place] != nil && isFree(place) && place != .glyph)
                        // Live only when seen: a place with no content (the dial or glyph merged away) draws nothing.
                        .liveScope(shown[place] != nil)
                        .zIndex(place == .glyph ? 1 : 0)
                }
                WordFlightView(flight: flight,
                               title: ShellLayout.screenRect(.doorTitle, in: .door, scale: scale, typeSize: typeSize)
                                   .offsetBy(dx: dx, dy: 0))
                    .zIndex(2)
                backEdge(height: proxy.size.height)
                if ShellProbe.enabled {
                    probe
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .environment(\.wordFlight, flight)
            // Bridge's mosaic measures its core and its shields in this space (its origin is the screen's top).
            .coordinateSpace(.named(BridgePlace.space))
        }
        .ignoresSafeArea()
        .background { (backdrop ?? AnyView(ThemedBackground())).ignoresSafeArea() }
        .onChange(of: next, initial: true) { _, screen in
            latest = screen
            apply(screen)
        }
        .onDisappear { driver?.cancel() }
    }

    /// A place takes touches once it has arrived. The word for back takes them as soon as it is there: he may have
    /// opened the wrong room, and has nothing to wait for.
    private func isFree(_ place: Place) -> Bool {
        !busy.contains(place) || (place == .navWord && navigator.change?.isBack == false)
    }

    /// How far the pull has gone, 0 to 1 (full at 120 pt).
    private var pullAmount: CGFloat {
        // Reduce Motion: no pull effect at all, so there is nothing to resist.
        reduceMotion ? 0 : min(max(ShellBack.resisted(pull), 0) / ShellBack.full, 1)
    }

    /// The back edge, x 0 to 24 (sheet 283 v6). The pull never drags the page: content blurs and fades with it and
    /// the nav word grows. Past 80 pt every place changes in place; a shorter pull settles back in 0.28 s.
    private func backEdge(height: CGFloat) -> some View {
        Color.clear
            .frame(width: 24, height: height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 6)
                .onChanged { value in
                    guard abs(value.translation.height) < 120 else { return }
                    pull = value.translation.width
                    // The commit is still the raw 80 pt of the finger; the haptic plays once as it crosses.
                    let past = ShellBack.commits(value.translation)
                    if past, !pullArmed {
                        pullCue.play(.bound)
                    }
                    pullArmed = past
                }
                .onEnded { value in
                    pullArmed = false
                    let commit = ShellBack.commits(value.translation)
                    withTesseraAnimation(.easeOut(duration: ShellBack.settle), reduceMotion: reduceMotion) { pull = 0 }
                    if commit {
                        act(.back)
                    }
                })
            .tesseraFeedback(pullCue)
            .accessibilityHidden(true)
    }

    /// The simulator's state probe for UI tests.
    private var probe: some View {
        let state = navigator.state
        let label = "route \(navigator.route), switcher \(state.switcherIndex), vertical \(state.switcherVerticalIndex), "
            + "widget \(state.widgetIndex), focus \(state.dialFocus), changing \(navigator.change == nil ? "no" : "yes")"
        return Text(label)
            .font(.system(size: 1))
            .opacity(0.02)
            .frame(width: 2, height: 2)
            .accessibilityIdentifier("shell.state")
            .accessibilityLabel(label)
    }

    // MARK: Changes

    private func apply(_ screen: Screen) {
        if appliedRoute != nil, navigator.route == appliedRoute, !changing, LookInk.shared.pass != nil {
            // Sheet 299: a change of look only recolours the page; nothing arrives again. The places take their new
            // content where they stand, with no move.
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                layout = screen.layout
                shown = screen.slots
            }
            return
        }
        if appliedRoute == nil {
            open(screen)
            endUnplayed()
        } else if navigator.route != appliedRoute {
            change(to: screen)
        } else {
            refresh(screen)
            endUnplayed()
        }
    }

    /// A route pushed before the first page was up (a slow launch) has no change to play. It ends here, or the shell
    /// would say it is changing for good.
    private func endUnplayed() {
        guard !changing, let id = navigator.change?.id else { return }
        navigator.finish(id)
    }

    /// The opening: places in order, 30 ms apart, each rising 10 pt from 95% (sheet 283).
    private func open(_ screen: Screen) {
        appliedRoute = navigator.route
        layout = screen.layout
        for place in Place.allCases {
            styles[place] = PlaceStyle(move: .enter, context: .opening)
        }
        driver = Task { @MainActor in
            await Task.yield()
            withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) { shown = screen.slots }
        }
    }

    /// A change of state inside the room (a swipe, a turn): each place that changed plays its move now, no waiting.
    private func refresh(_ screen: Screen) {
        let moves = PlaceMove.plan(from: Screen(layout: layout, slots: shown), to: screen)
        let changed = moves.filter { $0.value != .untouched && $0.value != .none }.map(\.key)
        let payloadOnly = moves.filter { $0.value == .untouched }.map(\.key).filter { shown[$0] != screen[$0] }
        // Same id: the payload refreshes in place with no move.
        if UnitTurnPage.isOn(), !reduceMotion, !changing {
            rollOver(payloadOnly, to: screen)
        } else {
            for place in payloadOnly {
                shown[place] = screen[place]
            }
        }
        guard !changed.isEmpty, !changing else { return }
        for place in changed {
            styles[place] = PlaceStyle(move: moves[place] ?? .move, context: .state)
        }
        Task { @MainActor in
            await Task.yield()
            withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) {
                for place in changed {
                    shown[place] = navigatorTarget[place]
                }
            }
        }
    }

    /// A unit was just turned (sheet 426): the words that change roll over one after another, from the top.
    private func rollOver(_ places: [Place], to screen: Screen) {
        let order = places.sorted {
            ShellLayout.frame($0, in: layout).minY < ShellLayout.frame($1, in: layout).minY
        }
        rolling = true
        for (index, place) in order.enumerated() {
            let motion = Animation.easeOut(duration: UnitTurnPage.seconds).delay(Double(index) * UnitTurnPage.step)
            withTesseraAnimation(motion, reduceMotion: false) { shown[place] = screen[place] }
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            rolling = false
        }
    }

    private var navigatorTarget: Screen {
        latest ?? target
    }

    /// A route change on one clock. A new route during a change cancels this one and starts from what is on screen
    /// now (SwiftUI retargets every animation from its presentation value); nothing queues.
    private func change(to screen: Screen) {
        driver?.cancel()
        let crossing = appliedRoute.map { $0.room != navigator.route.room } ?? false
        _ = appliedRoute.map {
            flight.follow(from: $0, to: navigator.route, screen: screen, reduceMotion: reduceMotion)
        }
        appliedRoute = navigator.route
        let changeID = navigator.change?.id
        let plan = ShellPlan(from: Screen(layout: layout, slots: shown), to: screen, crossing: crossing)
        for place in Place.allCases {
            styles[place] = plan.style(place)
        }
        // Places still entering from a change this one replaces are freed; this change's places wait for their entry.
        busy = plan.affected
        changing = true
        driver = Task { @MainActor in
            let clock = ContinuousClock()
            var start = clock.now
            await Task.yield()
            guard !Task.isCancelled else { return }
            if reduceMotion {
                guard let shownAt = await playReduced(plan, clock: clock) else { return }
                start = shownAt
            } else if crossing {
                guard let left = await playRoomChange(plan, clock: clock) else { return }
                start = left
            } else if plan.oldLayout == plan.newLayout {
                // Same layout: every place plays its own move; the delays live in each place's transition.
                withTesseraAnimation(Theme.Motion.house, reduceMotion: false) { shown = navigatorTarget.slots }
            } else {
                guard await playLayoutChange(plan, screen, clock: clock, start: start) else { return }
            }
            guard await releaseTouches(plan, clock: clock, start: start) else { return }
            changing = false
            if let changeID {
                navigator.finish(changeID)
            }
            // Catch up with any change of state that waited for the route's moves.
            refresh(navigatorTarget)
        }
    }

    /// Reduce Motion: every place cross-fades in 150 ms. When the places move too, the old words fade first, so they
    /// are never seen jumping to the new page's frames; what is the same on both pages (the keystone) stays. Returns
    /// when the new words began to show, nil when a newer
    /// change took over.
    private func playReduced(_ plan: ShellPlan, clock: ContinuousClock) async -> ContinuousClock.Instant? {
        if plan.oldLayout != plan.newLayout {
            withTesseraAnimation(reduceMotion: true) { shown = shown.filter { plan.stays($0.key) } }
            guard await leave(ShellTiming.reducedFade, clock: clock) != nil else { return nil }
            var jump = Transaction()
            jump.disablesAnimations = true
            withTransaction(jump) { layout = plan.newLayout }
        }
        withTesseraAnimation(reduceMotion: true) { shown = navigatorTarget.slots }
        return clock.now
    }

    /// Waits until what was just told to leave has been on its way for `seconds`. The first frame of a room can take
    /// a while to make, and nothing fades until it is up, so the wait starts there and not at the tap. Returns when
    /// it started, nil when a newer change took over.
    private func leave(_ seconds: Double, clock: ContinuousClock) async -> ContinuousClock.Instant? {
        try? await clock.sleep(for: .milliseconds(16))
        let start = clock.now
        try? await clock.sleep(until: start + .seconds(seconds))
        return Task.isCancelled ? nil : start
    }

    /// From one room to another (Bridge is a room too): the old room's words are gone before the new room's arrive, so
    /// two pages never show through each other. Only the keystone turns across the change, tile by tile in its own
    /// place. The places jump to their new frames while they are empty. Returns when the old words began to leave, nil
    /// when a newer change took over.
    private func playRoomChange(_ plan: ShellPlan, clock: ContinuousClock) async -> ContinuousClock.Instant? {
        withTesseraAnimation(.easeOut(duration: ShellTiming.contentOut), reduceMotion: false) {
            shown = plan.flip == nil ? [:] : [.keystone: navigatorTarget[.keystone]].compactMapValues(\.self)
        }
        guard let start = await leave(ShellTiming.roomArrive, clock: clock) else { return nil }
        var jump = Transaction()
        jump.disablesAnimations = true
        withTransaction(jump) { layout = plan.newLayout }
        withTesseraAnimation(Theme.Motion.house, reduceMotion: false) { shown = navigatorTarget.slots }
        return start
    }

    /// A merge or a split. False when a newer change took over.
    private func playLayoutChange(_ plan: ShellPlan, _ screen: Screen, clock: ContinuousClock,
                                  start: ContinuousClock.Instant) async -> Bool
    {
        let old = plan.oldLayout
        let new = plan.newLayout
        // 1. Content leaves the places that merge away (or the merged place that splits); places on both sides
        //    play their own move now. Nothing is drawn behind them: words leave and arrive on the bare page.
        withTesseraAnimation(.easeOut(duration: ShellTiming.contentOut), reduceMotion: false) {
            for place in Place.allCases {
                if ShellLayout.exists(place, in: new), ShellLayout.exists(place, in: old) {
                    shown[place] = screen[place]
                } else if !ShellLayout.exists(place, in: new) {
                    shown[place] = nil
                }
            }
        }
        try? await clock.sleep(until: start + .seconds(ShellTiming.travelStart))
        guard !Task.isCancelled else { return false }
        // 2. The places flow into the merged rect (or spread from it), empty.
        withTesseraAnimation(.timingCurve(0.3, 0.7, 0.2, 1, duration: ShellTiming.travel), reduceMotion: false) {
            layout = new
        }
        try? await clock
            .sleep(until: start + .seconds(plan.merging ? ShellTiming.mergeArrive : ShellTiming.splitArrive))
        guard !Task.isCancelled else { return false }
        // 3. Content arrives once the places have settled, so text is never stretched. Read the target again: a turn
        //    of state during the change wins.
        let latest = navigatorTarget
        withTesseraAnimation(Theme.Motion.house, reduceMotion: false) {
            for place in plan.arriving {
                shown[place] = latest[place]
            }
        }
        return true
    }

    /// Each place takes touches once its own entry has finished; then the change's clock runs out. False when a newer
    /// change took over.
    private func releaseTouches(_ plan: ShellPlan, clock: ContinuousClock,
                                start: ContinuousClock.Instant) async -> Bool
    {
        let whole = reduceMotion ? ShellTiming.reducedFade : ShellTiming.whole
        for (place, end) in plan.entryEnds {
            try? await clock.sleep(until: start + .seconds(min(end, whole)))
            guard !Task.isCancelled else { return false }
            busy.remove(place)
        }
        try? await clock.sleep(until: start + .seconds(whole))
        return !Task.isCancelled
    }
}

/// One route change worked out ahead: the layouts, each place's move, which places flow and which arrive.
struct ShellPlan {
    let oldLayout: LayoutKind
    let newLayout: LayoutKind
    let moves: [Place: PlaceMove]
    /// Going between Bridge and a room: the room's keystone flip (nil otherwise).
    let flip: KeystoneFlip?
    /// True when a room's keystone comes in from Bridge; false when it goes back to Bridge's mosaic.
    let flipIn: Bool
    /// The change goes from one room to another: everything leaves, then everything arrives.
    let crossing: Bool

    init(from old: Screen, to new: Screen, crossing: Bool = false) {
        self.crossing = crossing
        oldLayout = old.layout
        newLayout = new.layout
        let bridgeChange = (old.layout == .bridge) != (new.layout == .bridge)
        flipIn = old.layout == .bridge
        flip = bridgeChange ? (old.layout == .bridge ? new.flip : old.flip) : nil
        var moves = PlaceMove.plan(from: old, to: new)
        if bridgeChange {
            // Between Bridge and a room only the keystone flips; every other place changes whatever its kind.
            for (place, move) in moves where move == .collapseAndForm && place != .keystone && place != .glyph {
                moves[place] = .move
            }
        }
        self.moves = moves
    }

    var merging: Bool {
        newLayout == .door && oldLayout != .door
    }

    var splitting: Bool {
        oldLayout != newLayout && !merging
    }

    /// The places whose content changes (they wait for their entry before taking touches).
    var affected: Set<Place> {
        Set(moves.filter { $0.value != .untouched && $0.value != .none }.map(\.key))
    }

    /// The same thing in the same spot before and after: it has no reason to leave.
    func stays(_ place: Place) -> Bool {
        moves[place] == .untouched
            && ShellLayout.frame(place, in: oldLayout) == ShellLayout.frame(place, in: newLayout)
    }

    /// The places that exist only in the new layout: their content arrives after the places settle.
    var arriving: [Place] {
        Place.allCases.filter { ShellLayout.exists($0, in: newLayout) && !ShellLayout.exists($0, in: oldLayout) }
    }

    var entryEnds: [(Place, Double)] {
        affected.map { place in
            (place, crossing && place != .keystone ? ShellTiming.roomEntryEnd(place)
                : ShellTiming.entryEnd(place, move: moves[place] ?? .none, merging: merging, splitting: splitting))
        }.sorted { $0.1 < $1.1 }
    }

    func style(_ place: Place) -> PlaceStyle {
        var style = PlaceStyle(move: moves[place] ?? .none, context: .route)
        switch ShellLayout.travel(place, from: oldLayout, to: newLayout) {
        case .merge, .split, .form, .dissolve: style.context = .merge
        case .glide, .absent: break
        }
        if crossing {
            style.context = .merge
        }
        if place == .keystone, let flip, style.move != .untouched {
            style.flip = flip
            style.flipIn = flipIn
        }
        return style
    }
}

/// The back pull's numbers (sheet 283 v6).
enum ShellBack {
    /// The pull is full here: 2.4 pt blur, 60% opacity, the nav word at 1.18.
    static let full: CGFloat = 120
    /// Past this the places change in place.
    static let commit: CGFloat = 80
    static let settle = 0.28
    static let blur: CGFloat = 2.4
    static let fade = 0.4
    static let grow: CGFloat = 0.18

    /// Sheet 302: where the page starts to answer less, and the share it keeps (70%) up to the commit.
    static let resistFrom: CGFloat = 72
    static let resistKeeps: CGFloat = 0.7

    /// The finger's pull as the page shows it: the same up to 72 pt, 70% of the finger from 72 to 80 (so the
    /// loosening and the nav word's growth slow just before the commit), then following the finger again, 2.4 pt
    /// behind. It never moves the commit point, which stays the raw 80 pt.
    static func resisted(_ pull: CGFloat) -> CGFloat {
        guard pull > resistFrom else { return pull }
        return resistFrom + (min(pull, commit) - resistFrom) * resistKeeps + max(pull - commit, 0)
    }

    /// The nav word of a thing's page opened with no door between it and the landing: the room's own name. Nil keeps
    /// the page's own word.
    static func home(_ stack: [ShellRoute], on screen: Screen) -> SlotContent? {
        guard let top = stack.last, top.level == 2, stack.count > 1, stack[stack.count - 2].level == 0,
              stack[stack.count - 2].room == top.room, case let .title(name, _)? = screen[.title]?.payload
        else { return nil }
        return SlotContent(id: ContentID("shell.nav.\(top.room)"), kind: .text, payload: .navWord(name))
    }

    static func commits(_ translation: CGSize) -> Bool {
        translation.width > commit && abs(translation.height) < 120
    }
}

/// One place under the back pull: content softens; the nav word grows from its right edge instead.
private struct BackPull: ViewModifier {
    let place: Place
    let amount: CGFloat
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        if place == .navWord {
            content.scaleEffect(1 + ShellBack.grow * amount, anchor: .trailing)
        } else {
            content
                .blur(radius: reduceMotion ? 0 : ShellBack.blur * amount)
                .opacity(1 - ShellBack.fade * amount)
        }
    }
}
