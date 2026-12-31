import SwiftUI
import TesseraCore

/// Puts a centerpiece in the keystone slot: one canvas, one gesture, one clock. The room adds only its accessibility
/// elements over it.
struct KeystoneStage: View {
    let piece: any KeystonePiece
    let feature: LiveFeature
    let accent: Color
    /// How far it draws past the slot on each side. The slot keeps its frame and its touches.
    var bleed = EdgeInsets()
    /// False where the screen around it takes the touches, plays the haptics and writes the words, and drives the
    /// piece itself (the live workout).
    var standsAlone = true

    var body: some View {
        KeystoneStageBody(piece: piece, accent: accent, bleed: bleed, standsAlone: standsAlone)
            .liveRegion(feature)
            .keystoneBleed(bleed)
    }
}

private struct KeystoneStageBody: View {
    let piece: any KeystonePiece
    let accent: Color
    let bleed: EdgeInsets
    let standsAlone: Bool

    @Environment(\.isLive) private var live
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.roomLight) private var room
    @State private var clock = KeystoneClock()
    @State private var isDown = false
    @State private var began = Date.distantPast
    @GestureState private var touching = false
    @ScaledMetric(relativeTo: .callout) private var words: CGFloat = 1

    /// Less travel than this, and a short touch, is a tap.
    private static let still: CGFloat = 8
    private static let tapSeconds = 0.4
    /// The most the small words grow before they no longer fit under the piece.
    private static let largestWords: CGFloat = 1.3

    var body: some View {
        KeystoneCanvas(piece: piece, clock: clock, bleed: bleed,
                       look: KeystoneLook(dark: scheme == .dark, accent: accent,
                                          words: min(max(words, 0.9), Self.largestWords),
                                          reach: bleed.leading,
                                          room: Theme.Colors.half(of: room, isDark: scheme == .dark),
                                          hasWords: standsAlone))
            // The slot never grows, so its large number doesn't either; the small words use `look.words`.
            .dynamicTypeSize(.large)
            .accessibilityHidden(true)
            .contentShape(Rectangle())
            .gesture(touch)
            .allowsHitTesting(standsAlone)
            .tesseraFeedback(standsAlone ? piece.cue : HapticCue())
            .onAppear {
                clock.run(piece)
                piece.arrive()
                clock.follow(live: live, calm: calm)
            }
            .onChange(of: live) { _, now in
                clock.follow(live: now, calm: calm)
                if !now {
                    piece.flush()
                }
            }
            .onChange(of: calm) { _, now in clock.follow(live: live, calm: now) }
            .onChange(of: touching) { _, now in
                // The system took the touch away (a call, another gesture): the piece lets go too.
                if !now, isDown {
                    isDown = false
                    piece.up(tapped: false)
                    HintStore.shared.lifted(nil)
                    clock.wake()
                }
            }
            .onDisappear {
                piece.flush()
                clock.follow(live: false, calm: calm)
            }
    }

    private var calm: Bool {
        reduceMotion || ShellProbe.reduceMotion
    }

    private var touch: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                if !isDown {
                    isDown = true
                    began = value.time
                    HintStore.shared.hold()
                    piece.down(value.startLocation)
                }
                piece.move(value.location, at: value.time.timeIntervalSinceReferenceDate)
                clock.wake()
            }
            .onEnded { value in
                guard isDown else { return }
                isDown = false
                let went = hypot(value.translation.width, value.translation.height)
                let took = value.time.timeIntervalSince(began)
                piece.up(tapped: went < Self.still && took < Self.tapSeconds)
                HintStore.shared.lifted(piece.taught(value.translation, seconds: took))
                clock.wake()
            }
    }
}

/// The drawing alone: the only view a frame touches.
private struct KeystoneCanvas: View {
    let piece: any KeystonePiece
    let clock: KeystoneClock
    let bleed: EdgeInsets
    let look: KeystoneLook

    var body: some View {
        let frame = clock.frame
        let slot = LandingKeystone<EmptyView>.size
        Canvas { context, _ in
            _ = frame
            context.translateBy(x: bleed.leading, y: bleed.top)
            piece.draw(&context, look: look)
        }
        .frame(width: slot.width + bleed.leading + bleed.trailing, height: slot.height + bleed.top + bleed.bottom)
        .offset(x: -bleed.leading, y: -bleed.top)
        .frame(width: slot.width, height: slot.height, alignment: .topLeading)
    }
}
