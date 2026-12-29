import SwiftUI

// The Purse's body kind (sheet 284): a kind's newest spends, each a date, what it was and the amount, then one line.

struct LedgerBody: ItemBodyKind {
    static let name = "ledger"

    struct Row: Equatable, Sendable {
        /// The spend's object id: a tap opens its page.
        var id: String
        var date: String
        var what: String
        /// Whole, no symbol; empty for a walled row.
        var amount = ""
    }

    var rows: [Row]
    var line = ""

    static let rowHeight: CGFloat = 44
    static let dateWidth: CGFloat = 78
    static let amountWidth: CGFloat = 90
    static let aboutWidth: CGFloat = 36

    func render(in frame: CGRect, scale: CGFloat) -> ElementRender {
        var render = ElementRender()
        var top = frame.minY
        let height = Self.rowHeight * scale
        for (index, row) in rows.enumerated() {
            guard top + height <= frame.maxY else {
                render.summarised += rows.count - index
                break
            }
            render.runs.append(ElementRun(text: row.date, rect: CGRect(x: frame.minX, y: top, width: Self.dateWidth,
                                                                       height: height),
                                          size: 14 * scale, ink: .ink2))
            render.runs.append(ElementRun(text: row.what, rect: CGRect(x: frame.minX + Self.dateWidth, y: top,
                                                                       width: frame.width - Self.dateWidth
                                                                           - Self.amountWidth - Self.aboutWidth,
                                                                       height: height),
                                          size: 17 * scale, ink: .ink2, isTarget: true))
            if !row.amount.isEmpty {
                render.runs.append(ElementRun(text: "about",
                                              rect: CGRect(
                                                  x: frame.maxX - Self.amountWidth - Self.aboutWidth + 2,
                                                  y: top,
                                                  width: 34,
                                                  height: height
                                              ),
                                              size: 13 * scale, ink: .ink2))
                render.runs.append(ElementRun(text: row.amount,
                                              rect: CGRect(x: frame.maxX - Self.amountWidth, y: top,
                                                           width: Self.amountWidth, height: height),
                                              size: 20 * scale, ink: .ink))
            }
            render.targets.append(CGRect(x: frame.minX, y: top, width: frame.width, height: height))
            render.shown.append(row.what)
            top += height
        }
        if !line.isEmpty, top + 22 * scale <= frame.maxY {
            render.runs.append(ElementRun(text: line, rect: CGRect(x: frame.minX, y: top, width: frame.width,
                                                                   height: 22 * scale),
                                          size: 15 * scale, ink: .ink2))
        }
        return render
    }
}

struct LedgerBodyView: View {
    let data: LedgerBody
    let open: (String) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let scale = RankedLayout.typeScale(typeSize)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(data.rows, id: \.id) { row in
                    line(row, scale: scale).endsAboveTess()
                }
                if !data.line.isEmpty {
                    Text(data.line)
                        .font(.custom("Figtree", fixedSize: 15 * scale))
                        .foregroundStyle(Theme.Colors.inkSecondary)
                        .padding(.top, 6)
                        .endsAboveTess()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
    }

    private func line(_ row: LedgerBody.Row, scale: CGFloat) -> some View {
        Button {
            open(row.id)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(row.date)
                    .font(.custom("Figtree", fixedSize: 14 * scale))
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .frame(width: LedgerBody.dateWidth * max(scale, 1), alignment: .leading)
                Text(row.what)
                    .font(.custom("Figtree", fixedSize: 17 * scale))
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if !row.amount.isEmpty {
                    Text("about")
                        .font(.custom("Figtree", fixedSize: 13 * scale))
                        .foregroundStyle(Theme.Colors.inkSecondary)
                        .padding(.trailing, 3)
                }
                Text(row.amount)
                    .font(.custom("Outfit", fixedSize: 20 * scale).weight(.light))
                    .foregroundStyle(Theme.Colors.ink)
            }
            .frame(minHeight: LedgerBody.rowHeight * scale)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}
