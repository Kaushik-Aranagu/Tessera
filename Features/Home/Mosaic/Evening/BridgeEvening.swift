import Foundation
import Observation

/// The Bridge's centerpiece (sheet 407): the rest of the day in the mosaic, moved by his finger. It is the first of the
/// mosaic's faces, so everything the mosaic did before stays. To the right the hours pass; to the left, from now, the
/// other faces come as they always have. Let go, and it returns to now.
///
/// It belongs to the faces' model and is stepped by the mosaic's own clock. Nothing here is ever saved.
@MainActor
@Observable
final class BridgeEvening {
    private(set) var facts: EveningFacts?
    /// The hour he is looking at; 0 is now.
    private(set) var index = 0
    /// He is holding it, or it stands at another hour: the line under it speaks that hour.
    private(set) var isAway = false
    private(set) var cue = HapticCue()
    /// Goes up each time his finger moved the hours and let go: how the hint learns that he knows.
    private(set) var pulls = 0
    /// What he finished today, and the one whose star he touched, while its line shows (sheet 430).
    private(set) var done: [DoneSky.Thing] = []
    private(set) var named: String?

    @ObservationIgnored let sky = DoneSky()
    /// What hardly ever happens there (sheet 437).
    @ObservationIgnored let life = LakeLife()
    @ObservationIgnored private var isCalm = false
    @ObservationIgnored private var naming: Task<Void, Never>?
    @ObservationIgnored private(set) var art: EveningArt?
    @ObservationIgnored private(set) var hour = KeystoneSpring(0, stiffness: 60, damping: 15)
    @ObservationIgnored private var from: Double?
    @ObservationIgnored private var liftedAt: TimeInterval = -1
    @ObservationIgnored private var stepped: TimeInterval?
    @ObservationIgnored private var going: Task<Void, Never>?

    /// Hours for one point of finger.
    static let hoursPerPoint = 0.042
    /// How long the hour he pulled to stays once he lets go.
    static let stay = 2.6
    /// VoiceOver reads slower than an eye.
    static let spokenStay = 12.0
    /// How long a star's name stands under the picture.
    static let nameStay = 4.0

    // MARK: Facts

    /// This minute's facts. An hour he is looking at stays that hour.
    func show(_ next: EveningFacts?) {
        guard next != facts else { return }
        let was = facts.flatMap { $0.hours.indices.contains(index) ? $0.hours[index] : nil }
        facts = next
        art = next.map(EveningArt.init)
        art?.sky = sky
        art?.life = life
        guard let next else {
            goBack()
            return
        }
        if isAway, from == nil, index > 0 {
            index = next.hours.firstIndex { $0 == was } ?? 0
            hour.target = next.offset(index)
        } else {
            hour.target = min(hour.target, next.span)
        }
        art?.offset = hour.value
    }

    /// What stands under the mosaic: how to use it, or the hour he is looking at.
    var line: String? {
        facts.map { named ?? (isAway ? $0.caption(index) : $0.hint) }
    }

    /// What it says out of its own turn: the hour he pulled to, or the star he touched.
    var spoken: String? {
        isAway || named != nil ? line : nil
    }

    /// The words at rest (sheet 415); nil while it speaks an hour.
    var hint: RoomHint? {
        isAway ? nil : facts.map { RoomHint($0.hint, .bridgeHours, fact: $0.fact) }
    }

    /// The hour he pulled to has nothing after it; nil at rest.
    var free: EveningFacts.Free? {
        isAway && index > 0 ? facts?.free(at: facts?.offset(index) ?? 0) : nil
    }

    /// The one thing that hour is about; nil at rest.
    var thing: String? {
        isAway && index > 0 ? facts?.thing(at: facts?.offset(index) ?? 0) : nil
    }

    // MARK: What is done

    /// What he has finished today. A new one's light leaves the first window that is dark now.
    func finished(_ things: [DoneSky.Thing]) {
        guard things != done || !sky.hasStarted else { return }
        done = things
        if let named, !things.contains(where: { $0.line == named }) {
            self.named = nil
        }
        let window = EveningArt.window(min(facts?.ahead(at: 0) ?? 0, EveningArt.houses.count - 1))
        sky.show(things, window: .init(column: window.column, row: window.row))
    }

    /// A tap in the picture, in its own tiles. True when it was on a star, whose name then shows.
    func tapped(column: Double, row: Double) -> Bool {
        guard index == 0 else { return false }
        if surprises(column: column, row: row) {
            return true
        }
        guard let star = sky.star(at: column, row) else { return false }
        named = star.thing.line
        cue.play(.selection)
        naming?.cancel()
        naming = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.nameStay))
            guard !Task.isCancelled else { return }
            self?.named = nil
        }
        return true
    }

    // MARK: What hardly ever happens

    /// The turn of the year, while he looks at the town.
    func celebrate(_ now: Date) {
        life.celebrate(calm: isCalm)
        LakeDays.celebrated(now)
    }

    /// A tap in the water brings a fish; one in the sky, during the fireworks, one of his own. Nothing jumps with
    /// Reduce Motion, so there the tap does what it does anywhere else.
    private func surprises(column: Double, row: Double) -> Bool {
        guard !isCalm else { return false }
        // All the water he can see, from the shore down.
        if row >= Double(EveningArt.horizon) {
            life.splash(at: column, isLarge: LakeDays.isLarge(AppClock.now, roll: .random(in: 0 ..< 1)))
        } else if life.isCelebrating {
            life.launch(at: column)
        } else {
            return false
        }
        cue.play(.selection)
        return true
    }

    // MARK: Finger

    /// Whether a drag is the hours' to take: forward from now, and both ways once it is away from now.
    func takes(_ travel: CGFloat) -> Bool {
        facts != nil && (travel > 0 || (isAway && index > 0))
    }

    func pull(_ travel: CGFloat) {
        guard let facts else { return }
        going?.cancel()
        named = nil
        let start = from ?? min(max(hour.value, 0), facts.span)
        from = start
        isAway = true
        hour.target = min(max(start + Double(travel) * Self.hoursPerPoint, 0), facts.span)
        look(ticking: true)
    }

    func release(at uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard let facts, from != nil else { return }
        from = nil
        liftedAt = uptime
        if index > 0 {
            pulls += 1
        }
        // It rests on a whole hour, the one its line names.
        hour.target = facts.offset(index)
        goBack(after: Self.stay)
    }

    /// A lift that ends a pull also reads as a tap to the system; this says which it was.
    func isPulling(at uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        from != nil || uptime - liftedAt < 0.3
    }

    private func look(ticking: Bool) {
        guard let next = facts?.nearest(to: hour.target), next != index else { return }
        index = next
        if ticking {
            cue.play(.selection)
        }
    }

    // MARK: Without a finger

    /// One hour on or back, for VoiceOver.
    func turn(by hours: Int) {
        guard let facts else { return }
        let next = min(max(index + hours, 0), facts.hours.count - 1)
        guard next != index else { return }
        index = next
        isAway = next > 0
        hour.target = facts.offset(next)
        goBack(after: Self.spokenStay)
    }

    /// Shows a moment still ahead (sunset), then comes back. False when it is not ahead.
    @discardableResult
    func look(at date: Date, for seconds: Double) -> Bool {
        guard let facts, from == nil, date > facts.now, facts.offset(of: date) < facts.span else { return false }
        hour.target = facts.offset(of: date)
        look(ticking: false)
        isAway = true
        goBack(after: seconds)
        return true
    }

    /// Back to now.
    func goBack() {
        going?.cancel()
        guard from == nil else { return }
        hour.target = 0
        index = 0
        isAway = false
    }

    private func goBack(after seconds: Double) {
        going?.cancel()
        going = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.goBack()
        }
    }

    // MARK: Motion

    /// The mosaic's own clock moves it, once a frame.
    func step(to time: TimeInterval, calm: Bool) {
        let seconds = min(max(time - (stepped ?? time), 0), 0.1)
        stepped = time
        if calm {
            hour.settle()
        } else {
            hour.step(seconds)
            if hour.isResting(within: 0.004) {
                hour.settle()
            }
        }
        art?.offset = hour.value
        sky.step(seconds, calm: calm)
        isCalm = calm
        life.step(seconds, calm: calm)
    }

    /// It needs the display's own rate.
    var isMoving: Bool {
        from != nil || !hour.isResting(within: 0) || sky.isMoving || life.isMoving
    }
}
