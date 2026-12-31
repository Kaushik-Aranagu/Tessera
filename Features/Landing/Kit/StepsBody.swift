import SwiftUI

// The Galley's body kind (sheet 284): a recipe's numbered steps. The step he is on is in ink with its number in the
// room colour; a tap moves it. Recipe steps keep their full stops, like any document.

struct StepsBody: ItemBodyKind {
    static let name = "steps"

    var steps: [String]
    var empty = "No steps yet"

    static let numberSize: CGFloat = 24
    static let numberWidth: CGFloat = 22
    static let numberGap: CGFloat = 14
    static let textSize: CGFloat = 17
    static let lineHeight: CGFloat = 24
    static let pad: CGFloat = 9

    /// The rows the first screen of the body shows; the rest are a scroll away, so none is lost.
    func render(in frame: CGRect, scale: CGFloat) -> ElementRender {
        var render = ElementRender()
        let textWidth = frame.width - Self.numberWidth - Self.numberGap
        var top = frame.minY
        for (index, step) in steps.enumerated() {
            let wide = DoorText.width(step, size: Self.textSize * scale, bold: false)
            let lines = max(1, Int((wide / max(textWidth, 1)).rounded(.up)))
            let height = CGFloat(lines) * Self.lineHeight * scale + Self.pad * 2
            guard top + height <= frame.maxY else {
                render.summarised += steps.count - index
                break
            }
            render.runs.append(ElementRun(text: "\(index + 1)", rect: CGRect(x: frame.minX, y: top + Self.pad,
                                                                             width: Self.numberWidth,
                                                                             height: Self.lineHeight * scale),
                                          size: Self.numberSize * scale, ink: index == 0 ? .room : .ink2,
                                          isUnit: true))
            render.runs.append(ElementRun(text: step, rect: CGRect(x: frame.minX + Self.numberWidth + Self.numberGap,
                                                                   y: top + Self.pad, width: textWidth,
                                                                   height: height - Self.pad * 2),
                                          size: Self.textSize * scale, ink: index == 0 ? .ink : .ink2,
                                          isTarget: true))
            render.targets.append(CGRect(x: frame.minX, y: top, width: frame.width, height: height))
            render.shown.append(step)
            top += height
        }
        return render
    }
}

struct StepsBodyView: View {
    let data: StepsBody
    let accent: Color

    @State private var current = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let scale = RankedLayout.typeScale(typeSize)
        ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if data.steps.isEmpty {
                        Text(data.empty)
                            .font(.custom("Figtree", size: 17).weight(.medium))
                            .foregroundStyle(Theme.Colors.inkSecondary)
                    }
                    ForEach(Array(data.steps.enumerated()), id: \.offset) { index, step in
                        row(index, step, scale: scale)
                            .modifier(FadesAtEdges())
                            .endsAboveTess()
                            .id(index)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .sensoryFeedback(.selection, trigger: current)
            // A step he taps while it is half past the edge comes in whole.
            .onChange(of: current) { _, step in
                withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) { scroller.scrollTo(step) }
            }
        }
    }

    private func row(_ index: Int, _ step: String, scale: CGFloat) -> some View {
        let isCurrent = index == current
        return Button {
            current = index
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: StepsBody.numberGap) {
                Text("\(index + 1)")
                    .font(.custom("Outfit", fixedSize: StepsBody.numberSize * scale)
                        .weight(isCurrent ? .regular : .light))
                    .foregroundStyle(isCurrent ? accent : Theme.Colors.inkSecondary)
                    .frame(width: StepsBody.numberWidth * max(scale, 1), alignment: .leading)
                Text(step)
                    .font(.custom("Figtree", fixedSize: StepsBody.textSize * scale)
                        .weight(isCurrent ? .medium : .regular))
                    .lineSpacing(3)
                    .foregroundStyle(isCurrent ? Theme.Colors.ink : Theme.Colors.inkSecondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.vertical, StepsBody.pad)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Step \(index + 1), \(step)")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityIdentifier("shell.step.\(index + 1)")
    }
}

/// A step that runs past the edge fades out before it, so it reads as "there is more" and never as a line cut in half
/// above the action word (seen at the largest text size). Only the fade: no tilt or blur on words he is reading, and
/// it holds under Reduce Motion too, since nothing moves.
private struct FadesAtEdges: ViewModifier {
    @State private var stops: [EdgeRoll.FadeStop]?

    func body(content: Content) -> some View {
        let shown = stops ?? [.init(location: 0, opacity: 1), .init(location: 1, opacity: 1)]
        content
            .mask {
                LinearGradient(stops: shown.map { .init(color: .black.opacity($0.opacity), location: $0.location) },
                               startPoint: .top, endPoint: .bottom)
            }
            .onGeometryChange(for: [EdgeRoll.FadeStop]?.self) { proxy in
                // The scroll view's bounds come back in the step's own space, so the step runs from 0 to its height.
                guard let clip = proxy.bounds(of: .scrollView) else { return nil }
                return EdgeRoll.fade(childMin: 0, childMax: proxy.size.height, clipMin: clip.minY, clipMax: clip.maxY)
            } action: { stops = $0 }
    }
}
