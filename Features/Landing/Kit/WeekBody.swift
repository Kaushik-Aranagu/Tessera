import SwiftUI

// The Watch's body kind (sheet 284): this week, Monday first, then a few plain facts and one line. It counts what was
// done and never what was not.

struct WeekBody: ItemBodyKind {
    static let name = "week"

    struct Day: Equatable, Sendable {
        var name: String
        /// "tended", "rested", "today" or nothing for a day with no word.
        var word = ""
        var isToday = false
    }

    struct Fact: Equatable, Sendable {
        var label: String
        var words: String
    }

    var days: [Day]
    var facts: [Fact] = []
    var line = ""

    static let columnHeight: CGFloat = 44
    static let factHeight: CGFloat = 44
    static let labelWidth: CGFloat = 78
    static let factsGap: CGFloat = 14
    static let lineGap: CGFloat = 12

    func render(in frame: CGRect, scale: CGFloat) -> ElementRender {
        var render = ElementRender()
        let column = frame.width / CGFloat(max(days.count, 1))
        for (index, day) in days.enumerated() {
            let x = frame.minX + column * CGFloat(index)
            render.runs.append(ElementRun(text: day.name, rect: CGRect(x: x, y: frame.minY, width: column,
                                                                       height: 18 * scale),
                                          size: 13 * scale, ink: day.isToday ? .room : .ink2))
            if !day.word.isEmpty {
                render.runs.append(ElementRun(text: day.word, rect: CGRect(x: x, y: frame.minY + 18 * scale + 6,
                                                                           width: column, height: 16 * scale),
                                              size: 13 * scale, ink: day.isToday ? .room : .ink2))
            }
        }
        var top = frame.minY + Self.columnHeight * scale + Self.factsGap
        for fact in facts where top + Self.factHeight * scale <= frame.maxY {
            render.runs.append(ElementRun(text: fact.label, rect: CGRect(x: frame.minX, y: top,
                                                                         width: Self.labelWidth,
                                                                         height: Self.factHeight * scale),
                                          size: 14 * scale, ink: .ink2))
            render.runs.append(ElementRun(text: fact.words,
                                          rect: CGRect(x: frame.minX + Self.labelWidth, y: top,
                                                       width: frame.width - Self.labelWidth,
                                                       height: Self.factHeight * scale),
                                          size: 17 * scale, ink: .ink))
            render.shown.append(fact.words)
            top += Self.factHeight * scale
        }
        if !line.isEmpty, top + Self.lineGap + 22 * scale <= frame.maxY {
            render.runs.append(ElementRun(text: line, rect: CGRect(x: frame.minX, y: top + Self.lineGap,
                                                                   width: frame.width, height: 22 * scale),
                                          size: 15 * scale, ink: .ink2))
            render.shown.append(line)
        }
        return render
    }
}

struct WeekBodyView: View {
    let data: WeekBody
    let accent: Color

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let scale = RankedLayout.typeScale(typeSize)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(Array(data.days.enumerated()), id: \.offset) { _, day in
                        column(day, scale: scale)
                    }
                }
                .frame(minHeight: WeekBody.columnHeight * scale, alignment: .top)
                .endsAboveTess()
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(data.facts, id: \.label) { fact in
                        row(fact, scale: scale).endsAboveTess()
                    }
                }
                .padding(.top, WeekBody.factsGap)
                if !data.line.isEmpty {
                    Text(data.line)
                        .font(.custom("Figtree", fixedSize: 15 * scale))
                        .lineSpacing(4)
                        .foregroundStyle(Theme.Colors.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, WeekBody.lineGap)
                        .endsAboveTess()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
    }

    private func column(_ day: WeekBody.Day, scale: CGFloat) -> some View {
        VStack(spacing: 6) {
            Text(day.name)
                .font(.custom("Figtree", fixedSize: 13 * scale).weight(.semibold))
                .foregroundStyle(day.isToday ? accent : Theme.Colors.inkSecondary)
            Text(day.word.isEmpty ? " " : day.word)
                .font(.custom("Figtree", fixedSize: 13 * scale).weight(day.isToday ? .semibold : .regular))
                .foregroundStyle(day.word == "tended" ? Theme.Colors.RankInk.done
                    : day.isToday ? accent : Theme.Colors.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.opacity)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func row(_ fact: WeekBody.Fact, scale: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(fact.label)
                .font(.custom("Figtree", fixedSize: 14 * scale))
                .foregroundStyle(Theme.Colors.inkSecondary)
                .frame(width: WeekBody.labelWidth * max(scale, 1), alignment: .leading)
            Text(fact.words)
                .font(.custom("Figtree", fixedSize: 17 * scale))
                .foregroundStyle(Theme.Colors.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: WeekBody.factHeight * scale)
        .accessibilityElement(children: .combine)
    }
}
