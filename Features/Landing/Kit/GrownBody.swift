import SwiftUI
import TesseraCore

// The Watch's page for one routine: the hours it really happens, grown as grass. One blade is one day it was done,
// rooted at the time it was done, so his usual hour is a thick tuft and an odd day is a lone blade. The newest stand
// tallest. If it usually comes right after another routine, that one's short blades stand just before it. A finger
// parts the grass and names the day. Only days it was done are drawn, so a day off leaves no gap to see.

struct GrownBody: ItemBodyKind {
    static let name = "grown"

    struct Blade: Equatable, Sendable {
        /// Minutes after the day turns over.
        var minute: Int
        /// "Tuesday, 9:41 pm, right after Journal".
        var words: String
        var isToday = false
    }

    struct Fact: Equatable, Sendable {
        var label: String
        var words: String
        /// Says what it follows: slate, like that one's blades.
        var isBefore = false
    }

    /// An hour named under the ground.
    struct Hour: Equatable, Sendable {
        var minute: Int
        var word: String
        /// The middle of its word, once placed.
        var x: CGFloat = 0
    }

    /// Oldest first.
    var blades: [Blade]
    /// The routine it follows, on those days: minutes after the day turns over.
    var before: [Int] = []
    var facts: [Fact] = []
    /// The clock minute the day turns over at (240 for 4 am), for the hours under the grass.
    var dayStart = 240

    /// His usual hours, when known.
    var usual: Fact? {
        facts.first { $0.label == "Usually" }
    }

    static let hint = "Each blade is a day, the newest stand tallest"

    static let lineHeight: CGFloat = 24
    static let grassHeight: CGFloat = 108
    static let hoursHeight: CGFloat = 20
    static let factsGap: CGFloat = 8
    static let factHeight: CGFloat = 40
    static let labelWidth: CGFloat = 78

    // MARK: Where things stand

    /// The minutes the ground covers: every blade with a little room, never less than two hours.
    var ground: ClosedRange<Int> {
        let all = blades.map(\.minute) + before
        guard let low = all.min(), let high = all.max() else { return 0 ... 120 }
        let spare = max(0, 120 - (high - low + 30)) / 2
        return low - 15 - spare ... high + 15 + spare
    }

    func x(_ minute: Int, width: CGFloat) -> CGFloat {
        let ground = ground
        return width * CGFloat(minute - ground.lowerBound) / CGFloat(max(ground.upperBound - ground.lowerBound, 1))
    }

    /// The hours named under the ground, five at most.
    var hours: [Hour] {
        let ground = ground
        let length = ground.upperBound - ground.lowerBound
        let step = [30, 60, 120, 180, 240, 360].first { length / $0 <= 4 } ?? 360
        // Steps fall on the clock's own hours, whatever hour the day turns over at.
        let first = Int((Double(ground.lowerBound + dayStart) / Double(step)).rounded(.up)) * step - dayStart
        return stride(from: first, through: ground.upperBound, by: step).map {
            Hour(minute: $0, word: Self.hour($0 + dayStart))
        }
    }

    /// "9 pm", "9:30 pm".
    static func hour(_ clock: Int) -> String {
        HouseTime.clock(minuteOfDay: ((clock % 1440) + 1440) % 1440)
    }

    /// How far a blade's tip leans from its root, so blades from the same minute fan out.
    static func lean(_ index: Int) -> CGFloat {
        CGFloat((index * 37) % 29) - 14
    }

    /// 44 pt for the oldest up to 100 for the newest.
    func height(_ index: Int) -> CGFloat {
        44 + 56 * CGFloat(index + 1) / CGFloat(max(blades.count, 1))
    }

    /// The blade nearest the finger, by its tip and its root, so blades that share a minute can each be reached.
    func blade(at x: CGFloat, width: CGFloat) -> Int? {
        blades.indices.min { lhs, rhs in
            distance(lhs, x, width) < distance(rhs, x, width)
        }
    }

    private func distance(_ index: Int, _ x: CGFloat, _ width: CGFloat) -> CGFloat {
        abs(self.x(blades[index].minute, width: width) + Self.lean(index) * 0.6 - x)
    }

    /// Half the room an hour's word takes ("9:30 pm" at 14 pt is 55), and the least between two words' middles.
    static let hourHalf: CGFloat = 29
    static let hourApart: CGFloat = 62

    /// The hours that fit, each word centred on its place. One at an edge moves in to stay whole, and goes when that
    /// would bring it against the next.
    func placedHours(width: CGFloat) -> [Hour] {
        let edge = max(width - Self.hourHalf, Self.hourHalf)
        let all = hours.map { hour in
            var hour = hour
            hour.x = x(hour.minute, width: width)
            return hour
        }
        // Those already whole go down first, so one that moved never pushes them out.
        let whole = all.filter { Self.hourHalf ... edge ~= $0.x }
        var placed: [Hour] = []
        for var hour in whole + all.filter({ !whole.contains($0) }) {
            hour.x = min(max(hour.x, Self.hourHalf), edge)
            if placed.allSatisfy({ abs($0.x - hour.x) >= Self.hourApart }) {
                placed.append(hour)
            }
        }
        return placed.sorted { $0.minute < $1.minute }
    }

    func render(in frame: CGRect, scale: CGFloat) -> ElementRender {
        var render = ElementRender()
        render.runs.append(ElementRun(text: Self.hint, rect: CGRect(x: frame.minX, y: frame.minY, width: frame.width,
                                                                    height: Self.lineHeight * scale),
                                      size: 14 * scale, ink: .ink2))
        let ground = frame.minY + Self.lineHeight * scale + Self.grassHeight
        for hour in placedHours(width: frame.width) {
            render.runs.append(ElementRun(text: hour.word,
                                          rect: CGRect(x: frame.minX + hour.x - Self.hourHalf, y: ground,
                                                       width: Self.hourHalf * 2, height: Self.hoursHeight),
                                          size: 14, ink: .ink2))
        }
        var top = ground + Self.hoursHeight + Self.factsGap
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
        return render
    }
}

/// Some of the blades as one path, so a tuft is one fill. `grown` runs 0 to 1 as the grass comes up; `press` parts it
/// around the finger.
private struct Blades: Shape {
    struct Blade: Equatable {
        var x: CGFloat
        var height: CGFloat
        var lean: CGFloat
    }

    var blades: [Blade]
    var width: CGFloat
    var touch: CGFloat
    var grown: CGFloat
    var press: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(grown, press) }
        set {
            grown = newValue.first
            press = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for blade in blades {
            let away = blade.x - touch
            let push = 16 * press * exp(-(away * away) / 900) * (away < 0 ? -1 : 1)
            let height = blade.height * grown
            let root = CGPoint(x: blade.x, y: rect.maxY)
            let tip = CGPoint(x: blade.x + (blade.lean + push) * grown, y: rect.maxY - height)
            // The stem rises straight, then gives: the control sits over the root.
            let bend = CGPoint(x: blade.x, y: rect.maxY - height * 0.6)
            let half = width / 2
            path.move(to: CGPoint(x: root.x - half, y: root.y))
            path.addQuadCurve(to: tip, control: CGPoint(x: bend.x - half, y: bend.y))
            path.addQuadCurve(to: CGPoint(x: root.x + half, y: root.y), control: CGPoint(x: bend.x + half, y: bend.y))
            path.closeSubpath()
        }
        return path
    }
}

struct GrownBodyView: View {
    let data: GrownBody
    let accent: Color

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown: CGFloat = 0
    @State private var press: CGFloat = 0
    @State private var touch: CGFloat = 0
    @State private var picked: Int?
    @State private var isTouched = false
    @State private var cue = HapticCue()
    @State private var hints = HintStore.shared

    private static let old = Color(light: 0x86A968, dark: 0x3F7A50)
    private static let new = Color(light: 0x43754A, dark: 0x8DBE80)

    var body: some View {
        let scale = RankedLayout.typeScale(typeSize)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(pickedWords ?? restWords)
                    .font(.custom("Figtree", fixedSize: 14 * scale).weight(pickedWords == nil ? .regular : .semibold))
                    .foregroundStyle(pickedWords == nil ? Theme.Colors.inkSecondary : accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(height: GrownBody.lineHeight * scale, alignment: .leading)
                GeometryReader { proxy in
                    grass(width: proxy.size.width, left: proxy.frame(in: .global).minX)
                }
                .frame(height: GrownBody.grassHeight + GrownBody.hoursHeight)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("When it happens")
                .accessibilityValue(pickedWords
                    ?? data.facts.first.map { "\($0.label), \($0.words)" } ?? "")
                .accessibilityAdjustableAction { direction in
                    let last = data.blades.count - 1
                    guard last >= 0 else { return }
                    switch direction {
                    case .increment: picked = min((picked ?? last - 1) + 1, last)
                    case .decrement: picked = max((picked ?? last + 1) - 1, 0)
                    @unknown default: break
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(isKnown ? data.facts.filter { $0 != data.usual } : data.facts, id: \.label) { fact in
                        row(fact, scale: scale).endsAboveTess()
                    }
                }
                .padding(.top, GrownBody.factsGap)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .tesseraFeedback(cue)
        .onAppear {
            hints.refresh()
            withTesseraAnimation(.spring(duration: 0.7, bounce: 0.18), reduceMotion: reduceMotion) { grown = 1 }
        }
        // Another routine's page, or a day added: the blade he touched may be another day now.
        .onChange(of: data.blades) { picked = nil }
    }

    /// He knows the grass: its line says his usual hours instead, and that row goes.
    private var isKnown: Bool {
        data.usual != nil && hints.learned.contains(.grassDay)
    }

    private var restWords: String {
        guard isKnown, let usual = data.usual else { return GrownBody.hint }
        return "\(usual.label) \(usual.words.prefix(1).lowercased())\(usual.words.dropFirst())"
    }

    /// The touched day, while it is still there.
    private var pickedWords: String? {
        picked.flatMap { data.blades.indices.contains($0) ? data.blades[$0].words : nil }
    }

    private func grass(width: CGFloat, left: CGFloat) -> some View {
        let half = data.blades.count / 2
        let marked = picked.flatMap { data.blades.indices.contains($0) ? $0 : nil }
            ?? data.blades.firstIndex(where: \.isToday)
        return ZStack(alignment: .topLeading) {
            Group {
                blades(data.before.enumerated().map { index, minute in
                    .init(x: data.x(minute, width: width), height: 30, lean: GrownBody.lean(index + 5) * 0.4)
                }, width: 3)
                    .fill(Theme.Colors.RankInk.planned.opacity(0.55))
                blades(data.blades.indices.filter { $0 < half && $0 != marked }.map { blade($0, width) }, width: 4)
                    .fill(Self.old)
                blades(data.blades.indices.filter { $0 >= half && $0 != marked }.map { blade($0, width) }, width: 4.5)
                    .fill(Self.new)
                blades(marked.map { [blade($0, width)] } ?? [], width: 6)
                    .fill(accent)
            }
            .frame(width: width, height: GrownBody.grassHeight)
            ForEach(data.placedHours(width: width), id: \.minute) { hour in
                Text(hour.word)
                    .font(.custom("Figtree", fixedSize: 14))
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .fixedSize()
                    .position(x: hour.x, y: GrownBody.grassHeight + GrownBody.hoursHeight / 2 + 1)
            }
        }
        .fingerAlong { x in
            guard let x else {
                // An upright drag was the page's own scroll and never pressed the grass.
                hints.lifted(isTouched ? .grassDay : nil)
                isTouched = false
                withTesseraAnimation(.spring(duration: 0.6, bounce: 0.35), reduceMotion: reduceMotion) { press = 0 }
                return
            }
            hints.hold()
            isTouched = true
            touch = x - left
            let near = data.blade(at: touch, width: width)
            if near != picked {
                picked = near
                cue.play(.selection)
            }
            if press == 0, !reduceMotion {
                withTesseraAnimation(Theme.Motion.snappy, reduceMotion: reduceMotion) { press = 1 }
            }
        }
    }

    private func blade(_ index: Int, _ width: CGFloat) -> Blades.Blade {
        .init(x: data.x(data.blades[index].minute, width: width), height: data.height(index),
              lean: GrownBody.lean(index))
    }

    private func blades(_ blades: [Blades.Blade], width: CGFloat) -> Blades {
        Blades(blades: blades, width: width, touch: touch, grown: grown, press: press)
    }

    private func row(_ fact: GrownBody.Fact, scale: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(fact.label)
                .font(.custom("Figtree", fixedSize: 14 * scale))
                .foregroundStyle(Theme.Colors.inkSecondary)
                .frame(width: GrownBody.labelWidth * max(scale, 1), alignment: .leading)
            Text(fact.words)
                .font(.custom("Figtree", fixedSize: 17 * scale))
                .foregroundStyle(fact.isBefore ? Theme.Colors.RankInk.planned : Theme.Colors.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: GrownBody.factHeight * scale)
        .accessibilityElement(children: .combine)
    }
}
