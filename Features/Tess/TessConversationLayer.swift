import SwiftUI
import TesseraCore
import TesseraTess

// Sheet 215 rev 5 to 16: Tess's own layer. A tap or a hold on her brings her into focus: Home sits under an 18 pt
// blur (saturation 1.15, a 52% page tint; with Reduce Transparency a 92% page colour), and she moves to the bottom
// middle. The layer is one running conversation: today's earlier turns above, smaller and quieter with their time
// markers, the newest exchange large (her line 23 pt, his 17), at most three plain replies, and a "Type to Tess"
// field. Her words arrive one at a time, never as letter flips. All text clears when it closes; the layer is masked
// in the app switcher.

/// The one sanctioned blur on Home: it is hers. Applied to Home's content while her layer is open.
struct TessBackdrop: ViewModifier {
    var open: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    static let blur: CGFloat = 18
    static let saturation = 1.15
    static let tint = 0.52
    static let tintReducedTransparency = 0.92
    /// How long Home takes to step back far enough to write over it.
    static let settles = Duration.seconds(0.3)
    /// How long her words take to leave, and the wait before Home comes back, a frame or two longer.
    static let wordsLeave = 0.18
    static let leaves = Duration.seconds(wordsLeave + 0.03)

    func body(content: Content) -> some View {
        content
            .blur(radius: open && !reduceTransparency ? Self.blur : 0)
            .saturation(open && !reduceTransparency ? Self.saturation : 1)
            .overlay {
                Theme.Colors.paper
                    .opacity(open ? (reduceTransparency ? Self.tintReducedTransparency : Self.tint) : 0)
                    .allowsHitTesting(false)
                    .ignoresSafeArea()
            }
            .allowsHitTesting(!open)
            .tesseraAnimation(Theme.Motion.house, value: open)
    }
}

extension View {
    func tessBackdrop(open: Bool) -> some View {
        modifier(TessBackdrop(open: open))
    }
}

/// Words wrapped left to right; a unit (a word or a door's whole name) is never broken across lines.
struct TessFlow: Layout {
    var spacing: CGFloat = 5
    var lineSpacing: CGFloat = 2

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        // Wrapped at the width it was sized for, never at its own: the widest line is exactly as wide as `bounds`, and
        // rounding there sent its last word down a line until the next one came.
        let placed = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        for (index, origin) in placed.origins.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                proposal: .unspecified
            )
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, origins: [CGPoint]) {
        arrange(width: width, sizes: subviews.map { $0.sizeThatFits(.unspecified) })
    }

    func arrange(width: CGFloat, sizes: [CGSize]) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, widest: CGFloat = 0
        for size in sizes {
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (CGSize(width: widest, height: y + lineHeight), origins)
    }
}

/// One line of hers: its words in Newsreader and ink, the doors at weight 500, arriving one at a time.
struct TessLineView: View {
    let line: TessLayerModel.Line
    var font: Font
    var color: Color
    var arriving: Bool
    var echoName: String?
    var onArrived: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()

    /// The units of the line: each door's name whole, the rest word by word. The line is shown with no closing stop
    /// (Kaushik, Oct 26; `ShownLine`), a time keeps its "am" or "pm", and the last two words travel together so a
    /// wrap never strands one word on its own line.
    private var units: [(text: String, isDoor: Bool)] {
        Self.keepTogether(rawUnits)
    }

    /// "9:35" + "pm" is one unit; the last two plain words are one unit when the line has more than three.
    static func keepTogether(_ units: [(text: String, isDoor: Bool)]) -> [(text: String, isDoor: Bool)] {
        var out: [(text: String, isDoor: Bool)] = []
        for unit in units {
            let bare = unit.text.lowercased().trimmingCharacters(in: .punctuationCharacters)
            if !unit.isDoor, ["am", "pm"].contains(bare), let last = out.last, !last.isDoor,
               last.text.contains(where: \.isNumber)
            {
                out[out.count - 1].text = last.text + "\u{00A0}" + unit.text
            } else {
                out.append(unit)
            }
        }
        if out.count > 3, let last = out.last, !last.isDoor, !out[out.count - 2].isDoor {
            let pair = out[out.count - 2].text + "\u{00A0}" + last.text
            out.removeLast(2)
            out.append((pair, false))
        }
        return out
    }

    private var rawUnits: [(text: String, isDoor: Bool)] {
        var result: [(String, Bool)] = []
        var rest = Substring(ShownLine.unstopped(line.text, between: ", "))
        while !rest.isEmpty {
            let hit = line.names.compactMap { name in rest.range(of: name).map { (name, $0) } }
                .min { $0.1.lowerBound < $1.1.lowerBound }
            let head = hit.map { rest[rest.startIndex ..< $0.1.lowerBound] } ?? rest
            result += head.split(separator: " ").map { (String($0), false) }
            if let hit {
                result.append((hit.0, true))
                rest = rest[hit.1.upperBound...]
            } else {
                rest = ""
            }
        }
        return result
    }

    var body: some View {
        let units = units
        LiveClock(LiveFeatures.tessConversation, minimumInterval: 1 / 60,
                  paused: !arriving || reduceMotion)
        { context in
            let elapsed = reduceMotion || !arriving ? .infinity : context.date.timeIntervalSince(start)
            TessFlow {
                ForEach(Array(units.enumerated()), id: \.offset) { index, unit in
                    let delay = delay(of: index, units: units)
                    Text(unit.text)
                        .font(unit.isDoor ? TessFont.line(TessFont.layerSize, weight: .medium) : font)
                        .foregroundStyle(unit.isDoor && echoName == unit.text ? Theme.Colors.ink : color)
                        .fixedSize()
                        .offset(y: TessWords.offset(elapsed: elapsed, delay: delay))
                        .opacity(TessWords.isShown(elapsed: elapsed, delay: delay) ? 1 : 0)
                }
            }
            .onChange(of: elapsed >= TessWords.total(line.text)) { _, done in
                if done, arriving {
                    onArrived()
                }
            }
        }
        // VoiceOver reads the whole line at once, and never re-announces the echo.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.text)
        .onAppear { start = Date() }
    }

    private func delay(of index: Int, units: [(text: String, isDoor: Bool)]) -> TimeInterval {
        var delay = 0.0
        for earlier in units.prefix(index) {
            delay += TessWords.perWord
            if let last = earlier.text.last, ".,?!:;".contains(last) {
                delay += TessWords.afterPunctuation
            }
        }
        return delay
    }
}

/// Cuts only what runs over the top. A room's name rises into the conversation from Home's dial, under it and to its
/// right, and is whole all the way.
private struct OpenBelow: Shape {
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX - 500, y: rect.minY, width: rect.width + 1000, height: rect.height + 1000))
    }
}

struct TessConversationLayer: View {
    @Bindable var model: TessLayerModel
    @Environment(AppModel.self) private var app
    /// Closes the layer (tap on Home, swipe down, tap her, Escape, "That's all").
    var close: () -> Void
    /// What she says to a reply that is not "That's all": from the host.
    var answer: (String) -> String? = { _ in nil }
    /// Called when he sends typed words: the host answers.
    var send: (String) -> Void = { _ in }
    /// He lets what was held go on.
    var goOn: () -> Void = {}
    /// He closed it: her words go, then the host takes the layer away and Home sharpens.
    var isLeaving = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var typing: Bool
    /// Set for one change when Shift-Return asks for a new line, so return on its own sends.
    @State private var newlineAllowed = false
    /// Home has stepped back under her blur. Nothing of hers is written before that, or it prints over Home's words.
    @State private var hasRoom = false

    var body: some View {
        ZStack(alignment: .bottom) {
            // A tap on the blurred Home closes the layer.
            Color.clear.contentShape(Rectangle()).onTapGesture { close() }
                .accessibilityHidden(true)
            if hasRoom {
                GeometryReader { proxy in
                    // Only the keyboard is left of the safe area here. Its height moves the sheet, not whether he is
                    // typing: the two don't change at the same moment, and the words sank onto her in between.
                    sheet.padding(.bottom, Self.foot(keyboard: proxy.safeAreaInsets.bottom))
                }
                .transition(.opacity)
                .opacity(isLeaving ? 0 : 1)
                .tesseraAnimation(.easeOut(duration: TessBackdrop.wordsLeave), value: isLeaving)
                .allowsHitTesting(!isLeaving)
            }
            // Masked in the app switcher: the layer's words never sit in a snapshot.
            if scenePhase != .active {
                Theme.Colors.paper.ignoresSafeArea().accessibilityHidden(true)
            }
        }
        // The container's edges only: the keyboard's safe area still lifts the sheet above the keyboard.
        .ignoresSafeArea(.container)
        .focusable()
        .onKeyPress(.escape) {
            close()
            return .handled
        }
        .task {
            try? await Task.sleep(for: TessBackdrop.settles)
            guard !Task.isCancelled else { return }
            withTesseraAnimation(.easeOut(duration: 0.16), reduceMotion: reduceMotion) { hasRoom = true }
        }
        // Her name is the layer's own: without a container of its own every word in it would read "Tess".
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityLabel("Tess")
    }

    /// What the sheet keeps free over the keyboard: 16 pt when that covers her, and never less than the 206 pt she
    /// needs from the foot of the screen.
    static func foot(keyboard: CGFloat) -> CGFloat {
        max(16, 206 - keyboard)
    }

    /// What she wrote, his words, the replies and the field.
    private var sheet: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(model.stateLine)
                .font(Theme.voice(size: 15))
                .foregroundStyle(Theme.Colors.inkTertiary)
                .frame(minHeight: 22, alignment: .leading)
                .accessibilityHidden(model.stateLine.isEmpty)
            conversation
                // The conversation keeps inside its own room: when the keyboard is up it gives way at its top
                // (older lines go first) instead of running over the state line. The 0 lets it: without it the frame is
                // never shorter than its words, and at the largest text the replies and the field ran down onto her.
                .frame(minHeight: 0, maxHeight: .infinity, alignment: .bottom)
                .clipShape(OpenBelow())
                .layoutPriority(-1)
            if !model.liveSpeech.isEmpty {
                Text(model.liveSpeech)
                    .font(Theme.voice(size: 28).weight(.light))
                    .foregroundStyle(Theme.Colors.ink)
                    .saysAsk(.live)
            }
            replies
            field
        }
        .padding(.horizontal, 28)
        .padding(.top, 76)
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .bottom)
        .pullGesture { down in
            if down {
                close()
            }
        }
    }

    private var conversation: some View {
        let lines = model.lines
        let markers = TessTimeMarker.markers(for: lines.map(\.date))
        return VStack(alignment: .leading, spacing: 12) {
            // Whether Claude is behind her: the key's presence only, never its text.
            Text(TessLayerModel.statusLine(keyPresent: app.claudeKeyPresent))
                .font(Theme.voice(size: 13))
                .foregroundStyle(Theme.Colors.inkSecondary)
                .lineLimit(1)
                .accessibilityIdentifier("tess.claudeStatus")
            ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                if let marker = markers[index] ?? (index == lines.count - 1 ? nil : nil) {
                    timeMarker(marker)
                }
                lineView(line, newest: index >= lines.count - 2 && index >= max(lines.count - 2, 0))
            }
            if let marker = model.openingMarker {
                timeMarker(marker)
            }
            if app.roomTalk.isInLayer {
                RoomAnswer(talk: app.roomTalk, stop: { app.stopAsk() }, again: { app.askRoomAgain() })
            }
            WaitingAsks(line: app.askLine, goOn: goOn)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func timeMarker(_ text: String) -> some View {
        Text(text)
            .font(Font.custom("Outfit", size: 12, relativeTo: .caption).weight(.ultraLight))
            .tracking(0.72)
            .foregroundStyle(Theme.Colors.inkSecondary)
            .padding(.top, 10)
            .accessibilityLabel(text)
    }

    @ViewBuilder
    private func lineView(_ line: TessLayerModel.Line, newest: Bool) -> some View {
        switch line.role {
        case .tess where line.speaker != nil:
            // A room said this one: its name over its words, upright, in its color.
            VStack(alignment: .leading, spacing: 0) {
                Text(line.speaker ?? "")
                    .font(Theme.voice(size: 17).weight(.bold))
                Text(ShownLine.unstopped(line.text, between: ", "))
                    .font(Theme.voice(size: 17))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(RoomTalk.color(line.speaker ?? ""))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("The \(line.speaker ?? ""). \(line.text)")
        case .tess:
            VStack(alignment: .leading, spacing: 4) {
                TessLineView(line: line, font: newest ? TessFont.newest : TessFont.inLayer,
                             color: newest ? Theme.Colors.ink : Theme.Colors.inkSecondary,
                             arriving: model.arriving == line.id,
                             echoName: model.echo?.line == line.id ? model.echo?.name : nil,
                             onArrived: { model.arrived(line.id) })
                // Who answered her newest reply (Kaushik, Oct 26): Claude, or this phone. One small ink 2 line once
                // her words have arrived.
                if newest, let source = line.answeredBy, model.arriving != line.id {
                    Text(source.line)
                        .font(Theme.voice(size: 13))
                        .foregroundStyle(Theme.Colors.inkSecondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("tess.answeredBy")
                        .transition(.opacity)
                }
            }
        case .user:
            Text(line.text)
                .font(Theme.voice(size: newest ? 17 : 16))
                .foregroundStyle(newest ? Theme.Colors.inkSecondary : Theme.Colors.inkTertiary)
        }
    }

    private var replies: some View {
        FlowReplies(replies: model.replies, picked: model.picked) { reply in
            Task {
                if await model.choose(reply, answer: answer) {
                    close()
                }
            }
        }
    }

    /// The field is multi-line (rev 19 F6) and return sends (Kaushik, Oct 26: "no way to send"): the keyboard shows
    /// Send, return sends, Shift-Return on a hardware keyboard adds a line. "Send" is the one action word beside it,
    /// in Tess's colour, a plain word with no shape around it. It is transient: it exists only while her layer is open.
    private var field: some View {
        let empty = model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(alignment: .lastTextBaseline, spacing: 12) {
            TextField("", text: $model.draft, prompt: Text("Type to Tess").foregroundStyle(Theme.Colors.inkTertiary),
                      axis: .vertical)
                .font(Theme.voice(size: 18))
                .foregroundStyle(Theme.Colors.ink)
                .tint(Theme.Colors.tess)
                .lineLimit(1 ... 4)
                .submitLabel(.send)
                .focused($typing)
                .onKeyPress(.return, phases: .down) { press in
                    if press.modifiers.contains(.shift) {
                        newlineAllowed = true
                        model.draft += "\n"
                        return .handled
                    }
                    submit()
                    return .handled
                }
                // The on-screen keyboard's return types a new line into a vertical field: it sends instead.
                .onChange(of: model.draft) { _, new in
                    guard new.hasSuffix("\n") else { return }
                    if newlineAllowed {
                        newlineAllowed = false
                        return
                    }
                    model.draft = String(new.dropLast())
                    submit()
                }
                .saysAsk(.field)
                .accessibilityLabel("Type to Tess")
                .accessibilityIdentifier("tess.field")
            Button("Send") { submit() }
                .buttonStyle(.plain)
                .font(Theme.voice(size: 18).weight(.semibold))
                .foregroundStyle(empty ? Theme.Colors.inkTertiary : Theme.Colors.tess)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .disabled(empty)
                .accessibilityLabel("Send")
                .accessibilityIdentifier("tess.send")
        }
        .padding(.bottom, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.Colors.hairline).frame(height: 1) }
    }

    private func submit() {
        let text = model.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        model.draft = ""
        send(text)
    }
}

/// At most three plain replies: ink words with no underline; the picked one flashes cobalt for 0.22 s.
private struct FlowReplies: View {
    let replies: [String]
    let picked: String?
    let choose: (String) -> Void
    private static let touch: CGFloat = 44

    var body: some View {
        TessFlow(spacing: 22, lineSpacing: 0) {
            ForEach(replies, id: \.self) { reply in
                Button { choose(reply) } label: {
                    Text(reply)
                        .font(Theme.voice(size: 17))
                        .foregroundStyle(picked == reply ? Theme.Colors.tess : Theme.Colors.ink)
                        .fixedSize()
                        .frame(minWidth: Self.touch, minHeight: Self.touch, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(minHeight: Self.touch, alignment: .leading)
        // The touch areas reach into the space around the words, so nothing moves for them.
        .padding(.vertical, (26 - Self.touch) / 2)
    }
}
