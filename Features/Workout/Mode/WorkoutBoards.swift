import SwiftUI

extension View {
    /// Stands at its spot on the sheet, at this screen's height. Never wider or taller than the spot.
    func at(_ spot: CGRect, scale: CGFloat, alignment: Alignment = .leading) -> some View {
        frame(width: spot.width, height: spot.height * scale, alignment: alignment)
            .offset(x: spot.minX, y: spot.minY * scale)
    }
}

/// One line of chalk that shrinks to its spot and never wraps.
private struct ChalkLine: View {
    let text: String
    let size: CGFloat
    var style: Font.TextStyle = .callout
    var color = Chalk.white

    var body: some View {
        Text(text).font(Chalk.font(size, relativeTo: style)).foregroundStyle(color)
            .lineLimit(1).minimumScaleFactor(0.5)
    }
}

/// The board on a set (sheet 413): the number is what she hears, so what he says is written where the number is.
struct WorkoutSetBoard: View {
    let state: WorkoutModeState
    let scoreboard: WorkoutModeState.Scoreboard
    let model: WorkoutModeState.Board
    let scale: CGFloat
    /// "each side 25 + 5", "one in each hand".
    let load: String
    var isListening = false
    var soFar = WorkoutEar.SoFar()
    /// The line under the number, and whether it is hers or his.
    var line = ""
    var lineColor = Chalk.quiet
    /// The set has just landed: its tick is drawn, 0 to 1.
    var landing: Double?
    /// She asks something: only the number stays above it.
    var isAsked = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            ChalkLine(text: state.current.name, size: 31, style: .title2).at(WorkoutSpots.name, scale: scale)
            ChalkLine(text: scoreboard.header.lowercased(), size: 20, color: Chalk.quiet)
                .at(WorkoutSpots.place, scale: scale, alignment: .trailing)
            number.at(WorkoutSpots.number, scale: scale)
            ChalkLine(text: line, size: 28, style: .title3, color: lineColor)
                .truncationMode(.head)
                .at(WorkoutSpots.words, scale: scale)
                .accessibilityIdentifier("mode.words")
                .accessibilityHidden(line.isEmpty)
            if !isAsked {
                ChalkLine(text: load, size: 24).at(WorkoutSpots.plates, scale: scale)
                    .accessibilityHidden(true)
                sets.at(WorkoutSpots.sets, scale: scale)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("mode.chips")
                ChalkLine(text: scoreboard.info2, size: 22, color: Chalk.quiet)
                    .at(WorkoutSpots.lastTime, scale: scale).accessibilityIdentifier("mode.lastTime")
                ChalkLine(text: state.estimatedMax.map { "est. max \(PlateLoad.number($0.rounded()))" } ?? "",
                          size: 22, color: Chalk.quiet)
                    .at(WorkoutSpots.estimate, scale: scale).accessibilityIdentifier("mode.estimate")
            }
        }
    }

    /// The weight at arm's length, its unit and "× 8" beside it. While she listens, what he hasn't said yet is a ghost:
    /// it is about to be replaced.
    private var number: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(soFar.weight.map(PlateLoad.number) ?? scoreboard.main)
                .font(Chalk.numerals(176)).monospacedDigit()
                .foregroundStyle(Chalk.white.opacity(isListening && soFar.weight == nil ? 0.22 : 1))
                .contentTransition(.numericText())
                .tesseraAnimation(Theme.Motion.snappy, value: soFar.weight.map(PlateLoad.number) ?? scoreboard.main)
            Text(scoreboard.unit).font(Chalk.numerals(36)).foregroundStyle(Chalk.quiet)
            Text(soFar.reps.map { "× \($0)" } ?? scoreboard.multiplier)
                .font(Chalk.numerals(98)).monospacedDigit()
                .foregroundStyle(Chalk.blue.opacity(isListening && soFar.reps == nil ? 0.22 : 1))
                .contentTransition(.numericText())
                .tesseraAnimation(Theme.Motion.snappy, value: soFar.reps ?? 0)
        }
        .lineLimit(1).minimumScaleFactor(0.4)
        .tesseraAnimation(value: isListening)
        .accessibilityHidden(true)
    }

    private var sets: some View {
        let felt = state.current.sets.map { $0.done?.felt?.word.lowercased() }
        return HStack(spacing: 14) {
            ForEach(Array(zip(model.chips, felt)), id: \.0.id) { chip, felt in
                HStack(spacing: 4) {
                    if chip.state == .done {
                        DrawnTick(progress: 1)
                    } else if chip.state == .current, let landing {
                        DrawnTick(progress: landing)
                    }
                    Text(chip.text + (felt.map { " \($0)" } ?? ""))
                }
                .font(Chalk.font(chip.state == .current ? 28 : 22, relativeTo: .callout))
                .foregroundStyle(chip.state == .left ? Chalk.faint : chip.state == .current ? Chalk.blue : Chalk.white)
                .lineLimit(1).minimumScaleFactor(0.5)
            }
        }
    }
}

/// The board in a rest: the time, which never moves whatever is being said, and what comes after it.
struct WorkoutRestBoard: View {
    let state: WorkoutModeState
    let now: Date
    let scale: CGFloat
    /// The next set's plates.
    let load: String
    /// His words, or her line, where "How did it feel" was.
    var line: String?
    var lineColor = Chalk.white
    /// She asks something: her question takes the lower part.
    var isAsked = false
    var onFelt: (WorkoutModeState.Felt) -> Void = { _ in }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ChalkLine(text: "Rest", size: 22, color: Chalk.quiet).at(WorkoutSpots.restTitle, scale: scale)
            if state.unsaved == nil, let best = state.restNewBest {
                NewBestLine(best: best, unit: state.unit.symbol)
                    .at(WorkoutSpots.best, scale: scale, alignment: .trailing)
            }
            Text(Format.duration((state.restRemaining(at: now) ?? 0).rounded(.up)))
                .font(Chalk.numerals(184)).foregroundStyle(Chalk.white).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.4)
                .contentTransition(.numericText(countsDown: true))
                .tesseraAnimation(Theme.Motion.snappy, value: state.restRemaining(at: now)?.rounded(.up))
                .at(WorkoutSpots.time, scale: scale)
                .accessibilityHidden(true)
            strokes.at(WorkoutSpots.strokes, scale: scale)
            if !isAsked {
                next.at(WorkoutSpots.next, scale: scale).accessibilityIdentifier("mode.restNext")
                ChalkLine(text: load, size: 24, color: Chalk.quiet).at(WorkoutSpots.nextPlates, scale: scale)
                    .accessibilityIdentifier("mode.loadNext")
                lower
            }
        }
    }

    @ViewBuilder
    private var lower: some View {
        if let line {
            ChalkLine(text: line, size: 40, style: .title, color: lineColor)
                .truncationMode(.head)
                .at(WorkoutSpots.restWords, scale: scale)
                .accessibilityIdentifier("mode.words")
        } else if state.unsaved == nil {
            ChalkLine(text: "How did it feel", size: 34, style: .title2, color: Chalk.blue)
                .at(WorkoutSpots.felt, scale: scale)
                .accessibilityIdentifier("mode.howFelt")
            HStack(spacing: 0) {
                ForEach(WorkoutModeState.Felt.allCases, id: \.self) { felt in
                    Button { onFelt(felt) } label: {
                        ChalkLine(text: felt.word, size: 44, style: .largeTitle,
                                  color: felt == given ? Chalk.blue : Chalk.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity,
                                   alignment: felt == .easy ? .leading : felt == .right ? .center : .trailing)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("mode.felt.\(felt.rawValue)")
                    .accessibilityHint(hint(for: felt))
                }
            }
            .at(WorkoutSpots.feltWords, scale: scale)
        }
    }

    /// What he answered about the set this rest follows.
    private var given: WorkoutModeState.Felt? {
        guard case let .rest(_, _, lift) = state.phase else { return nil }
        return state.lifts[lift].sets.last { $0.done != nil }?.done?.felt
    }

    /// "Then bench press, 80 kg × 8"; once he changed it, the old number is struck and the new one written beside it.
    @ViewBuilder
    private var next: some View {
        if case let .rest(_, _, lift) = state.phase, let next = state.nextUp(after: lift) {
            let name = next.lift.name.lowercased()
            Group {
                if state.unsaved != nil {
                    ChalkLine(text: "Not saved yet, \(name)", size: 30, style: .title2)
                } else if let change = state.restNextChange {
                    FeltChangeLine(prefix: "Then \(name),", old: PlateLoad.number(change.old),
                                   new: PlateLoad.number(change.new),
                                   suffix: "\(state.unit.symbol) \u{00D7} \(next.set.reps)")
                } else if let was = state.nextWas, was.reps != next.set.reps {
                    FeltChangeLine(prefix: "Then \(name), \(WorkoutModeState.weightText(next.set.weight, state.unit))",
                                   old: "\u{00D7} \(was.reps)", new: "\u{00D7} \(next.set.reps)", suffix: "")
                } else {
                    ChalkLine(text: "Then \(name), " + (next.lift.warmUp.map { "\($0.minutes) min" }
                                  ??
                                  "\(WorkoutModeState.weightText(next.set.weight, state.unit)) \u{00D7} \(next.set.reps)"),
                    size: 30, style: .title2)
                }
            }
            .font(Chalk.font(30, relativeTo: .title2))
            .minimumScaleFactor(0.5)
        } else {
            ChalkLine(text: "Last set done", size: 30, style: .title2)
        }
    }

    /// The rest in chalk strokes, ten seconds each and at most fifteen, wiped one by one.
    private var strokes: some View {
        let total = max(state.restTotal, 1)
        let count = min(max(Int((total / 10).rounded(.up)), 6), 15)
        let shown = min(count, Int(((state.restRemaining(at: now) ?? 0) / total * Double(count)).rounded(.up)))
        return HStack(spacing: 7) {
            ForEach(0 ..< count, id: \.self) { index in
                Rectangle().fill(index < shown ? Chalk.white : Chalk.faint.opacity(0.4))
                    .frame(width: 3, height: 20)
                    .rotationEffect(.degrees(index.isMultiple(of: 3) ? 4 : -2))
            }
        }
        .accessibilityHidden(true)
    }

    private func hint(for felt: WorkoutModeState.Felt) -> String {
        let step = "\(PlateLoad.number(state.step)) \(state.unit.symbol)"
        return switch felt {
        case .easy: "Adds \(step) to the sets left"
        case .right: "Keeps the weight"
        case .hard: "Takes \(step) off the sets left"
        }
    }
}

/// "new best, est. 216 lb", top right in accent chalk. The clip widens over 720 ms (sheet 336); with Reduce Motion it
/// is simply there.
struct NewBestLine: View {
    let best: WorkoutModeState.NewBest
    let unit: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0.0

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("new best, est.").font(Chalk.font(20, relativeTo: .callout))
            Text(best.number).font(Chalk.font(28, relativeTo: .title3))
            Text(unit).font(Chalk.font(16, relativeTo: .caption))
        }
        .foregroundStyle(Chalk.blue)
        .lineLimit(1).minimumScaleFactor(0.5)
        .mask(alignment: .leading) {
            GeometryReader { proxy in
                Rectangle().frame(width: proxy.size.width * (reduceMotion ? 1 : shown))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("New best, estimated \(best.number) \(unit)")
        .accessibilityIdentifier("mode.newBest")
        .onAppear {
            guard !reduceMotion, shown == 0 else { return }
            withTesseraAnimation(.easeOut(duration: 0.72), reduceMotion: reduceMotion) { shown = 1 }
            BestBuzz.play()
        }
    }
}

/// What she asks, over the lower part of either board: "I heard 848, was it", then "80 for 8?" big enough to answer
/// from
/// the floor. Yes stands where Done is, No beside Tess.
struct WorkoutAskBoard: View {
    /// The quiet line over it, or his words while he answers.
    let lead: String
    var leadColor = Chalk.quiet
    /// One or two, the likelier first.
    let options: [String]
    let scale: CGFloat
    /// Two of them have no Yes: he touches the one it was.
    let hasYes: Bool
    let onPick: (Int) -> Void
    let onYes: () -> Void
    let onNo: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            ChalkLine(text: lead, size: 26, style: .title3, color: leadColor)
                .truncationMode(.head)
                .at(WorkoutSpots.lead, scale: scale)
                .accessibilityIdentifier("mode.ask")
            ForEach(Array(options.prefix(2).enumerated()), id: \.offset) { index, option in
                Button { onPick(index) } label: {
                    Text(options.count == 1 ? option + "?" : option)
                        .font(Chalk.numerals(104)).monospacedDigit().foregroundStyle(Chalk.white)
                        .lineLimit(1).minimumScaleFactor(0.35)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .at(options.count == 1 ? WorkoutSpots.one : index == 0 ? WorkoutSpots.first : WorkoutSpots.second,
                    scale: scale)
                .accessibilityIdentifier("mode.option.\(index)")
            }
            if hasYes {
                word("Yes", Chalk.blue, alignment: .leading, action: onYes)
                    .at(WorkoutSpots.yes, scale: scale).accessibilityIdentifier("mode.yes")
            }
            word("No", Chalk.white, alignment: .trailing, action: onNo)
                .at(WorkoutSpots.no, scale: scale).accessibilityIdentifier("mode.no")
        }
    }

    private func word(_ text: String, _ color: Color, alignment: Alignment, action: @escaping () -> Void)
        -> some View
    {
        Button(action: action) {
            Text(text).font(Chalk.numerals(66)).foregroundStyle(color)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
                .contentShape(Rectangle())
        }
    }
}

/// The board when it is over (sheet 349).
struct WorkoutDoneBoard: View {
    let state: WorkoutModeState
    let scoreboard: WorkoutModeState.Scoreboard
    let scale: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(scoreboard.main).font(Chalk.numerals(150)).foregroundStyle(Chalk.white)
                Text(scoreboard.unit).font(Chalk.numerals(48)).foregroundStyle(Chalk.blue)
            }
            .lineLimit(1).minimumScaleFactor(0.4)
            .at(WorkoutSpots.doneNumber, scale: scale)
            // Minutes and sets stay still; the total counts up.
            ChalkLine(text: state.finishHead(at: AppClock.now), size: 26, style: .title3)
                .at(WorkoutSpots.doneHead, scale: scale)
            CountUpRow(final: (state.volume / 5).rounded() * 5, unit: state.unit.symbol)
                .at(WorkoutSpots.doneTotal, scale: scale)
                .accessibilityIdentifier("mode.doneTotal")
            // The session's real new bests, from the ledger's best per lift; else steady work.
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(state.doneBestLines.prefix(3).enumerated()), id: \.offset) { _, best in
                    ChalkLine(text: best, size: 24, style: .title3, color: Chalk.blue)
                }
            }
            .at(WorkoutSpots.doneBests, scale: scale, alignment: .topLeading)
            .accessibilityIdentifier("mode.doneBests")
        }
    }
}
