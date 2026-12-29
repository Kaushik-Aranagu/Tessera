import SwiftUI

// The Log's body kinds (sheet 284): a list's checks and a plain note's words.

// MARK: - checks

/// A list: rows that share the body evenly, a green tick when done (a faint one when not), done words struck through.
struct ChecksBody: ItemBodyKind {
    static let name = "checks"

    struct Line: Identifiable, Equatable, Sendable {
        let id: UUID
        var text: String
        var done: Bool
    }

    var lines: [Line]
    var empty = "Nothing on it yet"

    static let tickSize: CGFloat = 18
    static let tickGap: CGFloat = 12
    static let textSize: CGFloat = 18
    static let rowMin: CGFloat = 44
    static let rowMax: CGFloat = 52

    func rowHeight(in height: CGFloat) -> CGFloat {
        // Only whole rows show: the ones that fit share the height, and the rest scroll in.
        let shown = max(1, min(lines.count, Int(height / Self.rowMin)))
        return min(Self.rowMax, max(Self.rowMin, height / CGFloat(shown)))
    }

    func render(in frame: CGRect, scale: CGFloat) -> ElementRender {
        var render = ElementRender()
        let height = rowHeight(in: frame.height)
        for (index, line) in lines.enumerated() {
            let top = frame.minY + CGFloat(index) * height
            guard top + height <= frame.maxY else {
                render.summarised += lines.count - index
                break
            }
            let x = frame.minX + Self.tickSize + Self.tickGap
            render.runs.append(ElementRun(text: line.text,
                                          rect: CGRect(x: x, y: top + 2, width: frame.maxX - x, height: height - 4),
                                          size: Self.textSize * scale, ink: line.done ? .ink2 : .ink, isTarget: true))
            render.targets.append(CGRect(x: frame.minX, y: top, width: frame.width, height: height))
            render.shown.append(line.text)
        }
        return render
    }
}

struct ChecksBodyView: View {
    let data: ChecksBody
    let open: (String) -> Void

    var body: some View {
        GeometryReader { proxy in
            let height = data.rowHeight(in: proxy.size.height)
            ScrollView {
                VStack(spacing: 0) {
                    if data.lines.isEmpty {
                        Text(data.empty)
                            .font(.custom("Figtree", size: 17).weight(.medium))
                            .foregroundStyle(Theme.Colors.inkSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(data.lines) { line in
                        CheckRow(line: line) { open("check:\(line.id.uuidString)") }
                            .frame(minHeight: height)
                            .endsAboveTess()
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

private struct CheckRow: View {
    let line: ChecksBody.Line
    let toggle: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let scale = RankedLayout.typeScale(typeSize)
        Button(action: toggle) {
            HStack(spacing: ChecksBody.tickGap) {
                ZStack {
                    CheckTick().stroke(Theme.Colors.inkTertiary, style: style)
                    CheckTick().trim(from: 0, to: line.done ? 1 : 0).stroke(Theme.Colors.RankInk.done, style: style)
                        .animation(pen(line.done ? 0.16 : 0.2), value: line.done)
                }
                .frame(width: ChecksBody.tickSize, height: ChecksBody.tickSize)
                Text(line.text)
                    .font(.custom("Figtree", fixedSize: ChecksBody.textSize * scale))
                    .foregroundStyle(line.done ? Theme.Colors.inkSecondary : Theme.Colors.ink)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    // The strike follows once the pen lifts (sheet 300).
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(Theme.Colors.inkSecondary)
                            .frame(height: 1)
                            .scaleEffect(x: line.done ? 1 : 0, anchor: .leading)
                            .animation(pen(0.16)?.delay(line.done ? 0.16 : 0), value: line.done)
                    }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: line.done)
        .accessibilityLabel(line.text)
        .accessibilityValue(line.done ? "Done" : "Not done")
        .accessibilityIdentifier("shell.check.\(line.id.uuidString)")
    }

    private var style: StrokeStyle {
        StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
    }

    private func pen(_ seconds: Double) -> Animation? {
        MotionPolicy.resolve(.timingCurve(0.3, 0, 0.3, 1, duration: seconds), reduceMotion: reduceMotion)
    }
}

private struct CheckTick: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.12, y: rect.minY + rect.height * 0.55))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.4, y: rect.minY + rect.height * 0.82))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.9, y: rect.minY + rect.height * 0.2))
        return path
    }
}

// MARK: - text

/// A plain note: its words as he wrote them, full stops and all.
struct TextBody: ItemBodyKind {
    static let name = "text"

    var text: String

    static let textSize: CGFloat = 18
    static let lineHeight: CGFloat = 28

    func render(in frame: CGRect, scale: CGFloat) -> ElementRender {
        var render = ElementRender()
        let height = Self.lineHeight * scale
        for (index, line) in text.split(separator: "\n").enumerated() {
            let top = frame.minY + CGFloat(index) * height
            guard top + height <= frame.maxY else { break }
            render.runs.append(ElementRun(text: String(line),
                                          rect: CGRect(x: frame.minX, y: top, width: frame.width, height: height),
                                          size: Self.textSize * scale))
            render.shown.append(String(line))
        }
        return render
    }
}

struct TextBodyView: View {
    let data: TextBody

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let scale = RankedLayout.typeScale(typeSize)
        ScrollView {
            Text(data.text)
                .font(.custom("Figtree", fixedSize: TextBody.textSize * scale))
                .lineSpacing(6)
                .foregroundStyle(Theme.Colors.ink)
                .linesEndAboveTess()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
    }
}
