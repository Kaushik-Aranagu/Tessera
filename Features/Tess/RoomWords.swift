import SwiftUI

/// A line's words as they come up, one at a time, each rising 3 pt over 240 ms (sheet 407).
struct RoomWords: View {
    let words: [String]
    let released: Int
    var font: Font
    let color: Color
    var lineHeight: CGFloat
    var gap: CGFloat = 5

    var body: some View {
        TessFlow(spacing: gap, lineSpacing: 0) {
            ForEach(Array(words.prefix(released).enumerated()), id: \.offset) { _, word in
                RisingWord(word: word)
                    .font(font)
                    .foregroundStyle(color)
                    .frame(height: lineHeight)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct RisingWord: View {
    let word: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var up = false

    var body: some View {
        Text(word)
            .fixedSize()
            .offset(y: up || reduceMotion ? 0 : TessWords.rise)
            .opacity(up || reduceMotion ? 1 : 0)
            .onAppear {
                withTesseraAnimation(RoomMotion.settle(0.24), reduceMotion: reduceMotion) { up = true }
            }
    }
}

/// Sheet 407's curves.
enum RoomMotion {
    /// How long the masthead's own words take to leave, and the room's words when they go: neither is ever written over
    /// the other, in either direction.
    static let mastheadLeaves = 0.18
    static let wordsLeave = 0.2

    /// The masthead stepping out for the room's words, or back once they are gone.
    static func masthead(away: Bool, reduceMotion: Bool) -> Animation {
        if away {
            return reduceMotion ? MotionPolicy.reducedMotionFade : .easeIn(duration: mastheadLeaves)
        }
        return (reduceMotion ? MotionPolicy.reducedMotionFade : settle(0.32)).delay(wordsLeave)
    }

    static func settle(_ seconds: Double) -> Animation {
        .timingCurve(0.2, 0.8, 0.2, 1, duration: seconds)
    }

    static func lift(_ seconds: Double) -> Animation {
        .timingCurve(0.25, 0.9, 0.3, 1, duration: seconds)
    }
}

/// The room's words in its own page: the masthead place (24, 106, 354 by 78), on the landing and on every door and item
/// page. His line is on top, the room's words under it; when they need more room the oldest line rolls out of the top.
/// It draws over the shell and touches nothing else on the page. A touch puts the words away.
struct RoomMasthead: View {
    let talk: RoomTalk
    let close: () -> Void

    static let place = CGRect(x: 24, y: 106, width: 354, height: 78)

    var body: some View {
        // The cap is set outside, so the line heights inside are measured at it too.
        MastheadLines(talk: talk, close: close).dynamicTypeSize(...DynamicTypeSize.xxLarge)
            // VoiceOver hears the whole answer once, wherever it shows.
            .onChange(of: talk.phase) { _, phase in
                if phase == .said || phase == .cannot {
                    AccessibilityNotification.Announcement("The \(talk.title). \(talk.shown)").post()
                } else if phase == .passed {
                    AccessibilityNotification.Announcement("The \(talk.title) asked Tess").post()
                }
            }
    }
}

private struct MastheadLines: View {
    let talk: RoomTalk
    let close: () -> Void

    private static let place = RoomMasthead.place

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.askMove) private var askMove
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .body) private var hisLine: CGFloat = 20
    @ScaledMetric(relativeTo: .body) private var itsLine: CGFloat = 26
    @State private var tall: CGFloat = 0
    /// How far he has rolled the words back down, and where that drag began.
    @State private var pulled: CGFloat = 0
    @State private var pullStart: CGFloat?

    var body: some View {
        GeometryReader { proxy in
            let scale = max(0.86, min(1.1, proxy.size.height / 874))
            if talk.shows(in: talk.title) {
                lines
                    // Nothing he said, or was told, sits in the app switcher's picture.
                    .opacity(scenePhase == .active ? 1 : 0)
                    .frame(
                        width: Self.place.width,
                        height: rolled.shown(at: rolled.rest - pulled),
                        alignment: .topLeading
                    )
                    .clipped()
                    .frame(height: Self.place.height, alignment: .top)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: close)
                    .gesture(roll, isEnabled: overflow > 0 && talk.phase != .listening)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(spoken)
                    .accessibilityHint("Puts the words away")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("roomTalk.words")
                    .offset(x: Self.place.minX + (proxy.size.width - 402) / 2, y: Self.place.minY * scale)
                    // The page's own words are out before the first of these is written in their place.
                    .transition(.asymmetric(insertion: .opacity
                            .animation(.easeOut(duration: 0.08).delay(RoomMotion.mastheadLeaves)),
                        removal: .offset(y: reduceMotion ? 0 : -6).combined(with: .opacity)))
            }
        }
        .ignoresSafeArea()
        .onChange(of: talk.words) { pulled = 0 }
        .tesseraAnimation(.easeOut(duration: RoomMotion.wordsLeave), value: talk.shows(in: talk.title))
    }

    private var rolled: MastheadRoll {
        // While he talks there is no line of his above the words, only "Listening" with Reduce Motion.
        let hasHead = talk.phase != .listening || reduceMotion
        return MastheadRoll(tall: tall, head: hasHead ? hisLine + 2 : 0, line: itsLine, room: Self.place.height)
    }

    /// What has rolled out of the top: whole lines only, his among them.
    private var overflow: CGFloat {
        rolled.rest
    }

    /// A long answer rolls back down under his finger, a whole line at a time, so every word can be read.
    private var roll: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                let start = pullStart ?? pulled
                pullStart = start
                pulled = min(max(start + value.translation.height, 0), overflow)
            }
            .onEnded { _ in
                pullStart = nil
                talk.keepReading()
                withTesseraAnimation(Theme.Motion.snappy, reduceMotion: reduceMotion) {
                    pulled = overflow - rolled.nearest(overflow - pulled)
                }
            }
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: 2) {
            if talk.phase == .listening {
                if reduceMotion {
                    Text("Listening")
                        .font(Theme.voice(size: 15))
                        .foregroundStyle(Theme.Colors.inkSecondary)
                        .frame(height: hisLine)
                }
                let words = talk.heard.split(separator: " ").map(String.init)
                RoomWords(words: words, released: words.count, font: Theme.voice(size: 21).weight(.light),
                          color: Theme.Colors.ink, lineHeight: itsLine)
                    .saysAsk(.masthead)
                    .transition(.identity)
            } else {
                Text(talk.question)
                    .font(Theme.voice(size: 15))
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .lineLimit(1)
                    .frame(height: hisLine)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { talk.questionFrame = $0 }
                    // His words shrink into the one small line.
                    .transition(.asymmetric(
                        insertion: reduceMotion ? .opacity
                            : .offset(y: 24).combined(with: .scale(scale: 1.4, anchor: .topLeading)),
                        removal: .identity
                    ))
                    // On its way up from the foot, where it waited.
                    .opacity(askMove?.hidesQuestion == true ? 0 : 1)
                RoomWords(words: talk.words, released: talk.released, font: Theme.voice(size: 21).weight(.medium),
                          color: talk.phase == .passed ? Theme.Colors.inkSecondary : RoomTalk.color(talk.title),
                          lineHeight: itsLine)
                    .tesseraAnimation(.easeOut(duration: 0.4), value: talk.phase == .passed)
            }
        }
        .frame(width: Self.place.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
        .offset(y: pulled - overflow)
        .tesseraAnimation(RoomMotion.settle(0.24), value: tall)
        .tesseraAnimation(RoomMotion.settle(0.3), value: talk.phase == .listening)
    }

    private var spoken: String {
        switch talk.phase {
        case .listening: talk.heard.isEmpty ? "The \(talk.title) is listening" : talk.heard
        case .thinking: "The \(talk.title) is reading it. You asked, \(talk.question)"
        default: "The \(talk.title). \(talk.shown)"
        }
    }
}

/// Which of the masthead's lines are out of its top, so that no line is ever cut through: his line goes as one, then
/// the room's own, one at a time. At larger text two of the room's lines fill the place, and half of his stood over
/// them.
struct MastheadRoll: Equatable {
    /// How tall all the lines are, his line (with the gap under it), one of the room's, and the place.
    let tall: CGFloat
    let head: CGFloat
    let line: CGFloat
    let room: CGFloat

    /// Every place it can stand, from the top down to where the newest line is in sight.
    var stops: [CGFloat] {
        guard tall > room + 0.5, line > 0 else { return [0] }
        var stops: [CGFloat] = head > 0 ? [0, head] : [0]
        while let last = stops.last, tall - last > room + 0.5 {
            stops.append(last + line)
        }
        return stops
    }

    var rest: CGFloat {
        stops.last ?? 0
    }

    func nearest(_ offset: CGFloat) -> CGFloat {
        stops.min { abs($0 - offset) < abs($1 - offset) } ?? 0
    }

    /// How much of the place to show with `offset` rolled out: whole lines at a stop, all of it under his finger.
    func shown(at offset: CGFloat) -> CGFloat {
        guard rest > 0, stops.contains(where: { abs($0 - offset) < 0.5 }) else { return room }
        let above = offset < head - 0.5 ? head : 0
        return above + ((room - above + 0.5) / line).rounded(.down) * line
    }
}

/// What the masthead held steps up and out while the room speaks, and comes back when its words go.
struct MastheadSteps: ViewModifier {
    let place: Place
    /// What the place holds now, and whether the shell is on its way to another page.
    let shown: ContentID?
    let changing: Bool
    @Environment(\.roomTalk) private var talk
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// What stepped out for the talk. If he leaves the room mid-talk it stays out until the next page's words arrive,
    /// or the old ones would come back over the ones leaving.
    @State private var steppedOut: ContentID?

    private var talking: Bool {
        [.switcher, .needs, .doorTitle].contains(place) && talk.map { $0.shows(in: $0.title) } == true
    }

    func body(content: Content) -> some View {
        let leaving = changing && steppedOut != nil && (shown == nil || shown == steppedOut)
        let away = talking || leaving
        content
            .offset(y: away && !reduceMotion ? -8 : 0)
            .opacity(away ? 0 : 1)
            .allowsHitTesting(!away)
            .accessibilityHidden(away)
            .animation(RoomMotion.masthead(away: away, reduceMotion: reduceMotion), value: away)
            .onChange(of: talking) { _, now in
                if now {
                    steppedOut = shown
                } else if !changing {
                    steppedOut = nil
                }
            }
            .onChange(of: shown) { _, now in
                if talking {
                    steppedOut = now
                }
            }
            .onChange(of: changing) { _, now in
                if !now, !talking {
                    steppedOut = nil
                }
            }
    }
}

extension EnvironmentValues {
    /// The talk with a room, for the shell's title and masthead.
    @Entry var roomTalk: RoomTalk?
}

/// A word that comes from where it was: "Deck" out of Home's dial, or from her layer down beside Tess. With nowhere to
/// come from it rises 70 pt into place.
struct WordLift: ViewModifier {
    let from: CGRect?
    let seconds: Double
    /// Where it stands once placed (global).
    var placed: (CGRect) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var home: CGRect?
    @State private var there = false

    private var source: (scale: CGFloat, move: CGSize)? {
        guard let from, let home else { return nil }
        return (from.height / max(home.height, 1),
                CGSize(width: from.minX - home.minX, height: from.minY - home.minY))
    }

    func body(content: Content) -> some View {
        let source = source
        content
            .scaleEffect(there ? 1 : source?.scale ?? 1, anchor: .topLeading)
            .offset(x: there ? 0 : source?.move.width ?? 0,
                    y: there ? 0 : source?.move.height ?? 70)
            .opacity(there || (source != nil && !reduceMotion) ? 1 : 0)
            // Measured on a still background, so the move never moves its own mark.
            .background {
                Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    let first = home == nil
                    home = frame
                    placed(frame)
                    guard first else { return }
                    if reduceMotion {
                        there = true
                    } else {
                        Task { @MainActor in
                            withTesseraAnimation(RoomMotion.lift(seconds), reduceMotion: false) { there = true }
                        }
                    }
                }
            }
    }
}

/// The room's answer in Tess's layer: its name lifts out of Home's dial and stands at the head of its words. When it
/// passes the question on, her line comes under its own.
struct RoomAnswer: View {
    let talk: RoomTalk
    /// The layer already shows his line on Home; the Ask surface doesn't.
    var showsQuestion = false
    let stop: () -> Void
    let again: () -> Void

    @ScaledMetric(relativeTo: .title3) private var itsLine: CGFloat = 29

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if showsQuestion {
                Text(talk.question)
                    .font(Theme.voice(size: 17))
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { talk.questionFrame = $0 }
            }
            RoomVoice(word: talk.title, phase: talk.phase, talk: talk, size: 30, color: RoomTalk.color(talk.title))
                .modifier(WordLift(from: talk.dialFrame, seconds: 0.46) { talk.layerFrame = $0 })
                .id(talk.title)
                .padding(.top, 8)
            RoomWords(words: talk.words, released: talk.released, font: Theme.voice(size: 22).weight(.medium),
                      color: talk.phase == .passed ? Theme.Colors.inkSecondary : RoomTalk.color(talk.title),
                      lineHeight: itsLine)
                .tesseraAnimation(.easeOut(duration: 0.4), value: talk.phase == .passed)
            if !talk.tessWords.isEmpty {
                RoomWords(words: talk.tessWords, released: talk.tessWords.count, font: TessFont.newest,
                          color: Theme.Colors.ink, lineHeight: itsLine)
                    .padding(.top, 6)
            }
            remedy
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(spoken)
    }

    @ViewBuilder
    private var remedy: some View {
        if talk.slow != .no {
            word("Stop", talk.slow == .still ? "still reading" : "the \(talk.title) is reading it", stop)
        } else if talk.phase == .cannot || talk.phase == .stopped {
            if talk.remedy == .key {
                word("Add the key in Settings", "", talk.openSettings)
            } else {
                word("Again", "with the same words", again)
            }
        }
    }

    private func word(_ verb: String, _ object: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verb).font(Theme.voice(size: 17).weight(.semibold)).foregroundStyle(RoomTalk.color(talk.title))
                Text(object).font(Theme.voice(size: 15)).foregroundStyle(Theme.Colors.inkSecondary)
            }
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .transition(.opacity)
    }

    private var spoken: String {
        let its = talk.shown.isEmpty ? "The \(talk.title)" : "The \(talk.title). \(talk.shown)"
        return talk.tessLine.isEmpty ? its : "\(its). Tess. \(talk.tessLine)"
    }
}

/// "Deck" at rest beside Tess for five minutes: the next thing he says goes there. A touch gives him back to Tess.
struct RoomFollowWord: View {
    let word: String
    let talk: RoomTalk
    let back: () -> Void

    var body: some View {
        Button(action: back) {
            RoomVoice(word: word, phase: .rest, talk: talk, size: 17, color: RoomTalk.color(word))
                .modifier(WordLift(from: talk.layerFrame, seconds: 0.52))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityLabel("The \(word) is still listening. Back to Tess")
        .accessibilityIdentifier("roomTalk.follow")
        .transition(.opacity)
    }
}

/// A copy of his question flies from the room to Tess and lands on her: across and down on their own curves, so it
/// bends. His own line stays where it was.
struct RoomPassFlight: View {
    let flight: RoomTalk.Flight
    let to: CGPoint

    @State private var gone = false
    @State private var isClear = false

    var body: some View {
        Text(flight.text)
            .font(Theme.voice(size: 15))
            .foregroundStyle(Theme.Colors.inkSecondary)
            .lineLimit(1)
            .frame(width: flight.from.width, alignment: .leading)
            .scaleEffect(gone ? 0.18 : 1, anchor: .leading)
            // It shows once it has left the line it copies.
            .opacity(isClear ? 1 : 0)
            .tesseraAnimation(.easeOut(duration: 0.06).delay(0.06), value: isClear)
            .opacity(gone ? 0 : 1)
            .tesseraAnimation(.easeIn(duration: RoomTalk.flightSeconds), value: gone)
            .offset(x: gone ? to.x - flight.from.width * 0.09 : flight.from.minX)
            .tesseraAnimation(.timingCurve(0.6, 0, 0.75, 0.6, duration: RoomTalk.flightSeconds), value: gone)
            .offset(y: gone ? to.y - 10 : flight.from.minY)
            .tesseraAnimation(.timingCurve(0.3, 0.1, 0.35, 1, duration: RoomTalk.flightSeconds), value: gone)
            .onAppear {
                gone = true
                isClear = true
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
