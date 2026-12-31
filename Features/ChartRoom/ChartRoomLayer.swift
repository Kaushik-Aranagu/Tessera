import SwiftUI

/// Everything the Chart room draws over the shell (sheet 357): the dashed outlines of the empty places with their
/// names, the drying line along the foot of each place a patch fills, what he said while Tess works, and the reach
/// line with Allow. The parts themselves are in the shell's own places (`DocumentRoom`); this layer holds no content of
/// its own and lets every touch through except Allow, a tap on a ghost and a tap that picks a place at rest.
struct ChartRoomLayer: View {
    let model: ChartRoomModel

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    /// The blank room's outlines unroll once as the room opens (sheet 366).
    @State private var unrolled = false
    /// Which example the empty room offers; one at a time (sheet 395).
    @State private var example = 0

    private var reduceMotion: Bool {
        systemReduceMotion || ShellProbe.reduceMotion
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = max(0.86, min(1.1, proxy.size.height / 874))
            let dx = (proxy.size.width - 402) / 2
            let reading = model.data.reading(model.document)
            let committed = PartResolver.resolve(model.document, reading: reading) { [data = model.data] in
                data.items($0)
            }
            let ghosts = model.ghostPlaces
            let accent = ChartRoomSummary.color(model.shown.color)
            // The empty room asks, and what it says is in his words; a room nobody listens to keeps the kit's names.
            let asks = model.listener != nil && model.isBlank && !model.isThinking && model.kept == nil
            let hasMade = !model.madeRooms.isEmpty
            ZStack(alignment: .topLeading) {
                ForEach(DocumentRoom.outlined, id: \.place) { entry in
                    let rect = frame(entry.place, scale: scale, dx: dx)
                    // Sheet 362: a ghost on a place brings its outline down too, so the dashed line never crosses a
                    // word.
                    let set = committed[entry.place] != nil || ghosts.contains(entry.place)
                        || (entry.place == .widget && model.reachLine != nil)
                        || (entry.place == .widget && model.typed != nil)
                        || (entry.place == .switcher && asks) || (entry.place == .dial && hasMade)
                    let step = OutlineSetting.frame(at: 1, y: 0, setting: set, reduceMotion: reduceMotion)
                    let rank = DocumentRoom.outlined.firstIndex { $0.place == entry.place } ?? 0
                    Outline(name: outlineName(entry, asks: asks), size: model.listener == nil ? 11 : 13,
                            showsName: !ghosts.contains(entry.place) && (unrolled || reduceMotion),
                            drawn: unrolled || reduceMotion ? 1 : 0,
                            nameDelay: OutlineUnroll.delay(rank: rank, reduceMotion: reduceMotion) + OutlineUnroll
                                .nameAfter,
                            hidden: set)
                        .animation(reduceMotion ? nil : OutlineUnroll.animation(rank: rank), value: unrolled)
                        .frame(width: rect.width - 4, height: rect.height - 4, alignment: .topLeading)
                        .scaleEffect(step.scale)
                        .opacity(step.opacity)
                        .offset(x: rect.minX + 2, y: rect.minY + 2 + step.offset)
                        // Reduce Motion: the outline is up or down at once, no fade.
                        .animation(
                            reduceMotion ? nil : OutlineSetting.animation(y: rect.minY / scale, reduceMotion: false),
                            value: set
                        )
                        .allowsHitTesting(false)
                        .accessibilityHidden(set)
                }
                if let pending = model.pending {
                    ForEach(Place.allCases.filter { ghosts.contains($0) && $0 != .actionWord }, id: \.self) { place in
                        let rect = frame(place, scale: scale, dx: dx)
                        DryingLine(reduceMotion: reduceMotion, reverse: model.unDrying, completing: model.completing)
                            .frame(width: rect.width - 4, height: 1)
                            .offset(x: rect.minX + 2, y: rect.maxY - 2)
                            .allowsHitTesting(false)
                    }
                    .id(pending.id)
                    if !pending.needsAllow {
                        ForEach(Place.allCases.filter { ghosts.contains($0) }, id: \.self) { place in
                            let rect = frame(place, scale: scale, dx: dx)
                            Color.clear
                                .frame(width: rect.width, height: rect.height)
                                .contentShape(Rectangle())
                                .onTapGesture { model.tapGhost() }
                                .offset(x: rect.minX, y: rect.minY)
                                .accessibilityHidden(true)
                        }
                    }
                }
                // A tap on a filled place picks it (sheet 360); the picked one wears a slate line 6 pt outside. A place
                // that turns keeps its own touches: a tap on a card picks the widget from the shell (`touched`), and
                // the Line is picked from the two lines beside its word, since a tap on the word turns it.
                if model.pending == nil {
                    ForEach(pickable(committed), id: \.self) { place in
                        let rect = frame(touchPlace(place), scale: scale, dx: dx)
                        Color.clear
                            .frame(width: rect.width, height: rect.height)
                            .contentShape(Rectangle())
                            .onTapGesture { model.pick(place) }
                            .onLongPressGesture(minimumDuration: place == .title ? 0.45 : 60) { model.openHistory() }
                            .offset(x: rect.minX, y: rect.minY)
                            .accessibilityHidden(true)
                    }
                }
                if let place = model.picked {
                    let rect = frame(place, scale: scale, dx: dx).insetBy(dx: -6, dy: -6)
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Theme.Colors.Accent.chart, lineWidth: 1.5)
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                if asks {
                    let rect = frame(.switcher, scale: scale, dx: dx)
                    FitLine(forms: ["What do you want to keep track of?"], size: 26, color: Theme.Colors.ink,
                            weight: .light)
                        .frame(width: rect.width, height: rect.height, alignment: .topLeading)
                        .padding(.top, 6)
                        .offset(x: rect.minX, y: rect.minY)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("chart.question")
                }
                if model.typed != nil {
                    // Anywhere above the keyboard, a touch or a pull down puts it away.
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { model.putDown() }
                        .gesture(DragGesture(minimumDistance: 16).onEnded { value in
                            if value.translation.height > 24 {
                                model.putDown()
                            }
                        })
                        .accessibilityLabel("Put the keyboard away")
                        .accessibilityAddTraits(.isButton)
                    TypingLine(model: model, accent: accent)
                        .offset(x: VoiceSlot.frame.minX + dx, y: TypingLine.top * scale)
                } else if usesVoiceSlot {
                    VoiceSlot(model: model, accent: accent, example: asks ? RoomExample.at(example) : nil,
                              reduceMotion: reduceMotion)
                        .offset(x: VoiceSlot.frame.minX + dx, y: VoiceSlot.frame.minY * scale)
                } else {
                    noteLine(scale: scale)
                }
                historyPanel(scale: scale)
                receiptLine(scale: scale)
                if model.isReplaying {
                    // A tap anywhere ends the replay and does nothing else.
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { model.skipReplay() }
                        .accessibilityLabel("Skip to the room as you left it")
                        .accessibilityAddTraits(.isButton)
                }
                if model.phase == .archiving, !reduceMotion {
                    // Sheet 371: sheet 366 backwards. The outlines come back up (doors first), then fold into their
                    // top-left corners, the title last.
                    ForEach(Array(DocumentRoom.outlined.enumerated()), id: \.offset) { rank, entry in
                        let rect = frame(entry.place, scale: scale, dx: dx)
                        FoldOutline(rank: rank, count: DocumentRoom.outlined.count)
                            .frame(width: rect.width - 4, height: rect.height - 4)
                            .offset(x: rect.minX + 2, y: rect.minY + 2)
                            .allowsHitTesting(false)
                    }
                }
                if let stopping = model.stopping {
                    ForEach(Place.allCases.filter { stopping.places.contains($0) }, id: \.self) { place in
                        let rect = frame(place, scale: scale, dx: dx)
                        StopLine(progress: stopping.progress)
                            .frame(width: rect.width - 4, height: 1)
                            .offset(x: rect.minX + 2, y: rect.maxY - 2)
                            .allowsHitTesting(false)
                    }
                }
                widgetNote(scale: scale, dx: dx)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .overlayPreferenceValue(SaidWordFrames.self) { anchors in
            if !reduceMotion, model.pending != nil {
                GeometryReader { proxy in
                    let scale = max(0.86, min(1.1, proxy.size.height / 874))
                    let dx = (proxy.size.width - 402) / 2
                    ForEach(Array(model.flights.enumerated()), id: \.offset) { index, flight in
                        if let anchor = anchors[flight.word], let place = Place(rawValue: flight.place) {
                            FlyingWord(word: flight.word, from: proxy[anchor], to: frame(place, scale: scale, dx: dx),
                                       delay: Double(index) * 0.12, color: ChartRoomSummary.color(model.shown.color))
                        }
                    }
                }
            }
        }
        .ignoresSafeArea()
        .tesseraFeedback(model.cue)
        .onAppear { unrolled = true }
        .task {
            // Reduce Motion: the first example stays.
            while !Task.isCancelled, !reduceMotion {
                try? await Task.sleep(for: .seconds(RoomExample.every))
                if model.isBlank {
                    example += 1
                }
            }
        }
    }

    /// The voice slot is the room's own place for words, unless a room laid out before it has its widget there.
    private var usesVoiceSlot: Bool {
        guard model.listener != nil else { return false }
        let widget = model.shown.parts(in: .widget)
        return widget.isEmpty || model.data.reading(model.shown) != nil
    }

    /// The filled places a tap on this layer picks.
    private func pickable(_ filled: [Place: [PartNode]]) -> [Place] {
        [Place.title, .switcher, .keystone, .caption, .widget].filter { place in
            filled[place] != nil && !(place == .widget && DocumentRoom.turns(.widget, in: model.nodes))
        }
    }

    /// Where that tap lands: the place itself, or the lines beside a word that turns.
    private func touchPlace(_ place: Place) -> Place {
        place == .switcher && DocumentRoom.turns(.switcher, in: model.nodes) ? .needs : place
    }

    private func outlineName(_ entry: (place: Place, name: String), asks: Bool) -> String {
        guard model.listener != nil else { return entry.name }
        let example = asks ? RoomExample.at(example).names[entry.place] : nil
        return example ?? DocumentRoom.plain[entry.place] ?? entry.name
    }

    /// A place's frame on screen; the Line runs the Needs' width too, and Doors is the dial and its summary together.
    private func frame(_ place: Place, scale: CGFloat, dx: CGFloat) -> CGRect {
        func rect(_ place: Place) -> CGRect {
            ShellLayout.screenRect(place, in: .landing, scale: scale, typeSize: typeSize)
        }
        var out = rect(place)
        if place == .switcher {
            out.size.width = 354
        }
        if place == .dial {
            out = out.union(rect(.doorSummary))
        }
        if place == .widget, usesVoiceSlot {
            // The voice slot sits below the details.
            out.size.height = 110 * scale
        }
        out.origin.x += dx
        return out
    }

    /// Tess's refusal line above the foot, with her offer as one plain button (sheet 361).
    @ViewBuilder
    private func noteLine(scale: CGFloat) -> some View {
        if let note = model.note {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                TessLine(text: note.line, size: 15) { app.soul.lineStarted() }
                if let button = note.button {
                    Button { model.takeOffer() } label: {
                        Text(button)
                            .font(.custom("Figtree", size: 15, relativeTo: .callout).weight(.bold))
                            .foregroundStyle(Theme.Colors.Accent.chart)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("chart.offer")
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: 354, alignment: .leading)
            .offset(x: 24, y: 730 * scale)
        }
    }

    /// Tess's receipt, with Undo for 10 s, through the shared `UndoLine` (sheet 382).
    @ViewBuilder
    private func receiptLine(scale: CGFloat) -> some View {
        if let receipt = model.receipt {
            UndoLine(id: receipt.id, canUndo: true, tint: Theme.Colors.Accent.chart, reduceMotion: reduceMotion) {
                FitLine(forms: FitLine.cuts(receipt.text), size: 15, color: Theme.Colors.inkSecondary, weight: .medium)
            } undo: {
                model.undoReceipt()
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: 354, alignment: .leading)
            .offset(x: 24, y: 738 * scale)
        }
    }

    /// Sheet 362: every sentence he said, newest first, each with its time. A tap previews the room as it was then.
    @ViewBuilder
    private func historyPanel(scale: CGFloat) -> some View {
        if model.historyOpen, model.previewing == nil {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if model.historyRows.isEmpty {
                        Text("Nothing said yet")
                            .font(.custom("Figtree", size: 20, relativeTo: .body).weight(.medium))
                            .foregroundStyle(Theme.Colors.inkSecondary)
                            .frame(height: 56, alignment: .leading)
                    }
                    Button {
                        model.closeHistory()
                        model.takeDown()
                    } label: {
                        Text("Take this room down")
                            .font(.custom("Figtree", size: 15, relativeTo: .callout).weight(.semibold))
                            .foregroundStyle(Theme.Colors.Accent.wine)
                            .frame(minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("chart.takeDown")
                    ForEach(model.historyRows) { row in
                        Button { model.preview(row) } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                FitLine(
                                    forms: FitLine.cuts(row.note),
                                    size: 20,
                                    color: Theme.Colors.ink,
                                    weight: .medium
                                )
                                Text(ChartRoomModel.clock(row.at))
                                    .font(.custom("Figtree", size: 13, relativeTo: .caption).weight(.regular))
                                    .foregroundStyle(Theme.Colors.inkSecondary)
                            }
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(row.note), \(ChartRoomModel.clock(row.at))")
                    }
                }
            }
            .scrollIndicators(.hidden)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .frame(width: 354, height: 560 * scale, alignment: .topLeading)
            .background { ThemedBackground() }
            .offset(x: 24, y: 130 * scale)
            .accessibilityIdentifier("chart.history")
        }
    }

    /// While Tess works, what he said, in quotes (Newsreader italic 20, ink 2); then the reach line with Allow.
    @ViewBuilder
    private func widgetNote(scale: CGFloat, dx: CGFloat) -> some View {
        let rect = frame(.widget, scale: scale, dx: dx)
        if let line = model.reachLine {
            VStack(alignment: .leading, spacing: 0) {
                FitLine(forms: FitLine.cuts(line), size: 16, color: Theme.Colors.Accent.wine, weight: .medium)
                    .frame(height: 24, alignment: .leading)
                Button { model.allow() } label: {
                    Text("Allow")
                        .font(.custom("Figtree", size: 16, relativeTo: .body).weight(.bold))
                        .foregroundStyle(Theme.Colors.Accent.wine)
                        .frame(minWidth: 88, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("chart.allow")
                .accessibilityHint("Lets this room \(line.replacingOccurrences(of: "This room can now ", with: ""))")
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: rect.width, alignment: .leading)
            .offset(x: rect.minX, y: rect.minY + 128 * scale)
        } else if !usesVoiceSlot, !model.heard.isEmpty {
            Button { model.touchWords() } label: {
                Text("\u{201C}\(PartText.shown(model.heard))\u{201D}")
                    .font(.custom("Newsreader", size: 20, relativeTo: .body).italic())
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .opacity(model.isReplaying ? 0.55 : 1)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: rect.width - 12, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .offset(x: rect.minX + 12, y: rect.minY + 28 * scale)
            .accessibilityLabel("Stop. You said \(PartText.shown(model.heard))")
            .accessibilityIdentifier("chart.heard")
        }
    }
}

/// One empty place: a dashed outline in ink 3 with its name at the top left (11 pt, ink 2). The outline never carries
/// a fill, and the name hides once a ghost fills the place so nothing overlaps.
private struct Outline: View {
    let name: String
    var size: CGFloat = 11
    let showsName: Bool
    var drawn: Double = 1
    var nameDelay: Double = 0
    /// A set place's outline is gone to the eye and to VoiceOver alike.
    var hidden = false

    var body: some View {
        UnrollShape()
            .trim(from: 0, to: drawn)
            .stroke(Theme.Colors.inkTertiary.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .overlay(alignment: .topLeading) {
                Text(name)
                    .font(.custom("Figtree", size: size, relativeTo: .caption2).weight(.medium))
                    .foregroundStyle(Theme.Colors.inkSecondary.opacity(0.7))
                    .lineLimit(1)
                    .padding(.leading, 8)
                    .padding(.top, 5)
                    .opacity(showsName ? 1 : 0)
                    .accessibilityHidden(true)
                    .offset(x: showsName ? 0 : -8)
                    .tesseraAnimation(.easeOut(duration: 0.4).delay(nameDelay), value: showsName)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(hidden ? "" : "\(name), empty")
            .accessibilityHidden(hidden)
    }
}

/// The 1 pt drying line in the room colour along the foot of a filled place: 2 s, linear, left to right. Reduce
/// Motion draws it whole (the 2 s wait still applies).
private struct DryingLine: View {
    let reduceMotion: Bool
    /// Undo un-dries (sheet 368): the line starts whole and runs back to 0, right to left, 600 ms, ease in.
    var reverse = false
    /// A new sentence arrived: the line runs to its end in 160 ms.
    var completing = false
    @State private var drawn = false

    private var scale: CGFloat {
        if reduceMotion {
            return 1
        }
        return reverse ? (drawn ? 0.001 : 1) : (drawn ? 1 : 0.001)
    }

    var body: some View {
        Rectangle()
            .fill(Theme.Colors.Accent.chart)
            .scaleEffect(x: scale, y: 1, anchor: reverse ? .trailing : .leading)
            .onAppear {
                guard !reduceMotion else { return }
                let run = reverse ? Animation.easeIn(duration: ChartRoomModel.unDrySeconds)
                    : Animation.linear(duration: PartGhost.drying)
                withTesseraAnimation(run, reduceMotion: false) { drawn = true }
            }
            .onChange(of: completing) { _, now in
                guard now, !reduceMotion, !reverse else { return }
                // From where it got to (SwiftUI starts from the presentation value) to the end.
                withTesseraAnimation(.linear(duration: ChartRoomModel.completeSeconds), reduceMotion: false) {
                    drawn = true
                }
            }
            .accessibilityHidden(true)
    }
}

/// Sheet 373: the drying line a stop turns back: it holds where it got to for 120 ms, then runs back to 0 at Undo's
/// pace
/// (ease in).
private struct StopLine: View {
    let progress: Double
    @State private var value: Double

    init(progress: Double) {
        self.progress = progress
        _value = State(initialValue: progress)
    }

    var body: some View {
        Rectangle()
            .fill(Theme.Colors.Accent.chart)
            .scaleEffect(x: max(0.001, value), y: 1, anchor: .leading)
            .task {
                try? await Task.sleep(for: .seconds(StopRun.hold))
                withTesseraAnimation(.easeIn(duration: StopRun.runBack(from: progress)), reduceMotion: false) {
                    value = 0
                }
            }
            .accessibilityHidden(true)
    }
}

/// One outline in the fold: it rises back into place at once, then runs from its whole round back into its top-left
/// corner, staggered so the last place folds first and the title last.
private struct FoldOutline: View {
    let rank: Int
    let count: Int
    @State private var up = false
    @State private var drawn = 1.0

    var body: some View {
        UnrollShape()
            .trim(from: 0, to: max(0.001, drawn))
            .stroke(Theme.Colors.inkTertiary.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .opacity(up ? 1 : 0)
            .offset(y: up ? 0 : OutlineSetting.drop)
            .task {
                withTesseraAnimation(.easeOut(duration: 0.35), reduceMotion: false) { up = true }
                try? await Task.sleep(for: .seconds(OutlineUnroll.foldDelay(
                    rank: rank,
                    count: count,
                    reduceMotion: false
                )))
                withTesseraAnimation(
                    .timingCurve(0.4, 0, 0.6, 1, duration: OutlineUnroll.seconds),
                    reduceMotion: false
                ) {
                    drawn = 0
                }
            }
            .accessibilityHidden(true)
    }
}
