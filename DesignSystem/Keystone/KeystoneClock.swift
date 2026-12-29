import Observation
import QuartzCore
import SwiftUI

/// The one clock behind a centerpiece. It runs only while something moves: a touch or a change wakes it, and the first
/// step that leaves nothing moving stops it, so a piece at rest is never drawn again. It also stops off screen,
/// covered and in the background (`liveRegion`), and under Reduce Motion it never runs: each change is drawn once.
@MainActor
@Observable
final class KeystoneClock {
    /// Goes up once for each drawing. The canvas reads it and nothing else, so a frame redraws only the canvas.
    private(set) var frame = 0

    @ObservationIgnored private weak var piece: (any KeystonePiece)?
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: CFTimeInterval?
    @ObservationIgnored private var pace = KeystoneMotion.still
    @ObservationIgnored private var calm = false
    @ObservationIgnored private var live = false

    /// A frame that comes later than this moves the piece only this far, so a stall never throws it.
    static let longest = 1.0 / 20

    var isRunning: Bool {
        link != nil
    }

    func run(_ piece: any KeystonePiece) {
        self.piece = piece
        piece.wake = { [weak self] in self?.wake() }
    }

    /// Whether he can see it, and whether it should keep still.
    func follow(live: Bool, calm: Bool) {
        self.live = live
        self.calm = calm
        if live {
            wake()
        } else {
            stop()
        }
    }

    func wake() {
        guard live, let piece else { return }
        if calm {
            stop()
            _ = piece.step(0, calm: true)
            frame &+= 1
            return
        }
        guard link == nil else { return }
        let link = CADisplayLink(target: Beat(self), selector: #selector(Beat.tick(_:)))
        self.link = link
        last = nil
        set(.moving)
        link.add(to: .main, forMode: .common)
    }

    private func stop() {
        link?.invalidate()
        link = nil
        last = nil
        pace = .still
    }

    fileprivate func tick(_ link: CADisplayLink) {
        guard let piece else { return stop() }
        let seconds = last.map { min(max(link.targetTimestamp - $0, 0), Self.longest) }
            ?? link.targetTimestamp - link.timestamp
        last = link.targetTimestamp
        let motion = piece.step(seconds, calm: false)
        frame &+= 1
        if motion == .still {
            stop()
        } else {
            set(motion)
        }
    }

    private func set(_ motion: KeystoneMotion) {
        guard motion != pace else { return }
        pace = motion
        link?.preferredFrameRateRange = motion == .ambient
            ? CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
            : CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
    }

    /// A display link keeps its target alive; this one holds the clock weakly, so a room that goes takes its clock
    /// along.
    @MainActor
    private final class Beat: NSObject {
        private weak var clock: KeystoneClock?

        init(_ clock: KeystoneClock) {
            self.clock = clock
        }

        @objc func tick(_ link: CADisplayLink) {
            guard let clock else { return link.invalidate() }
            clock.tick(link)
        }
    }
}
