import Foundation
import Observation
import SwiftUI
import TesseraCore

/// The Purse's centerpiece (sheet 407): the month's money as one line he can pull. Down tries a spend, up money
/// coming in, and it springs back; across reads any day. Nothing is ever saved from here.
@MainActor
@Observable
final class PurseString: KeystonePiece {
    private(set) var facts = PurseLineFacts()
    private(set) var cue = HapticCue()
    /// What he is trying: a spend when above zero, money in when below.
    private(set) var tried = 0.0
    /// The day under his finger.
    private(set) var reading: Int?

    @ObservationIgnored var wake: (@MainActor () -> Void)?
    /// How far the line is pulled, on its way back.
    @ObservationIgnored private(set) var pull = KeystoneSpring(0, stiffness: 150, damping: 11)
    @ObservationIgnored private(set) var wobble = KeystoneSpring(0, stiffness: 320, damping: 6)
    /// 0 to 1 as the line draws itself in.
    @ObservationIgnored private(set) var arrival = 0.0
    @ObservationIgnored private var start: CGPoint?
    @ObservationIgnored private var axis: ScrubFeel.Axis?
    @ObservationIgnored private var clearing: Task<Void, Never>?

    static let step = 10.0
    static let mostSpent = 600.0
    static let mostIn = 400.0
    static let width = 354.0
    static let arrivalSeconds = 1.05
    static let readFor = Duration.seconds(1.6)

    static func x(_ day: Double, in facts: PurseLineFacts) -> Double {
        (day - Double(facts.first)) / Double(max(facts.last - facts.first, 1)) * width
    }

    /// Where a bill's word starts: right after its day, inside the line's width, and never across today's upright mark
    /// (a bill due today or at the month's end): then it ends before the mark.
    static func wordStart(at day: Double, wide: Double, today: Double) -> Double {
        let left = min(day + 7, width - wide)
        let runsIntoToday = left < today + 5 && left + wide > today - 5
        return runsIntoToday ? max(today - 7 - wide, 0) : left
    }

    var line: String? {
        if abs(tried) >= Self.step {
            return tried > 0 ? "If you spend about \(Self.figure(tried)) today"
                : "If about \(Self.figure(-tried)) comes in today"
        }
        guard let reading, let bill = facts.bills.first(where: { $0.day == reading && !$0.name.isEmpty }) else {
            return nil
        }
        return "Includes \(bill.name.lowercased()) on \(facts.when(bill.day)), about \(Self.figure(bill.amount))"
    }

    static func figure(_ value: Double) -> String {
        PurseRoomContent.Facts.figure(abs(value))
    }

    /// The big number and the words under it.
    var said: (value: Double, words: String) {
        guard let reading else { return (facts.end - pull.value, "left on \(facts.date(facts.last))") }
        let words = reading == facts.today ? "still yours today"
            : reading == facts.last ? "left on \(facts.date(reading))"
            : reading < facts.today ? "on \(facts.date(reading))" : "by \(facts.date(reading))"
        return (value(at: Double(reading)), words)
    }

    /// The line's height in money at a day, with what he is trying taken off from today on.
    func value(at day: Double) -> Double {
        let from = Double(facts.today - 1)
        let share = day < from ? 0 : min(max(day - from, 0), 1)
        return facts.value(at: day) - share * share * (3 - 2 * share) * pull.value
    }

    func show(_ next: PurseLineFacts) {
        guard next != facts else { return }
        let moved = facts.hasLine && next.hasLine ? next.end - facts.end : 0
        facts = next
        // Money just logged, or taken back, shakes the line.
        if moved != 0 {
            wobble.speed += moved < 0 ? -90 : 60
        }
        wake?()
    }

    // MARK: Touch

    func down(_ point: CGPoint) {
        start = point
        axis = nil
        clearing?.cancel()
    }

    func move(_ point: CGPoint, at _: TimeInterval) {
        guard let start, facts.hasLine else { return }
        let across = point.x - start.x, down = point.y - start.y
        if axis == nil, hypot(across, down) > 8 {
            axis = abs(across) > abs(down) ? .horizontal : .vertical
        }
        switch axis {
        case .vertical:
            let next = min(max((down * 4.4 / Self.step).rounded() * Self.step, -Self.mostIn), Self.mostSpent)
            if next != tried {
                tried = next
                reading = nil
                cue.play(.selection)
            }
            pull.hold(at: next)
        case .horizontal:
            let share = min(max(point.x / Self.width, 0), 1)
            scrub(to: facts.first + Int((share * Double(facts.last - facts.first)).rounded()))
        case nil:
            break
        }
    }

    private func scrub(to day: Int) {
        guard day != reading else { return }
        reading = day
        cue.play(.selection)
    }

    func up(tapped: Bool) {
        if axis == .vertical {
            wobble.hold(at: pull.value * 0.03)
            wobble.target = 0
            pull.target = 0
        }
        if tapped, let start, facts.hasLine {
            let share = min(max(start.x / Self.width, 0), 1)
            scrub(to: facts.first + Int((share * Double(facts.last - facts.first)).rounded()))
        }
        start = nil
        axis = nil
        letGo()
    }

    func taught(_ travel: CGSize, seconds _: Double) -> HintGesture? {
        facts.hasLine ? HintGesture.way(travel, across: .purseRead, along: .purseSpend) : nil
    }

    /// The day and the try stay long enough to be read.
    private func letGo() {
        clearing?.cancel()
        clearing = Task { [weak self] in
            try? await Task.sleep(for: Self.readFor)
            guard !Task.isCancelled, let self else { return }
            reading = nil
            tried = 0
            wake?()
        }
    }

    /// Reads one day from outside a touch (VoiceOver), and lets it go again.
    func read(_ day: Int) {
        guard facts.hasLine else { return }
        scrub(to: min(max(day, facts.first), facts.last))
        letGo()
        wake?()
    }

    /// A bill's row: the line is read on the day it goes out. No tick, the row has its own.
    func point(_ id: String?) {
        guard let id, let day = facts.day(forRow: id), day != reading else { return }
        reading = day
        letGo()
        wake?()
    }

    func flush() {
        clearing?.cancel()
        reading = nil
        tried = 0
        pull.hold(at: 0)
        wobble.hold(at: 0)
    }

    // MARK: Motion

    func arrive() {
        arrival = 0
        flush()
        wake?()
    }

    func step(_ seconds: Double, calm: Bool) -> KeystoneMotion {
        if calm {
            arrival = 1
            if start == nil {
                pull.settle()
            }
            wobble.hold(at: 0)
            return .still
        }
        arrival = min(arrival + seconds / Self.arrivalSeconds, 1)
        pull.step(seconds)
        wobble.step(seconds)
        let moving = arrival < 1 || !pull.isResting(within: 0.5) || !wobble.isResting(within: 0.05)
        if !moving {
            pull.settle()
            wobble.settle()
        }
        return moving ? .moving : .still
    }
}
