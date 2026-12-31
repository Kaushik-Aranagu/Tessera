import SwiftUI
import TesseraCore

/// One card of the landing widget: Bridge's one-thing box (sheet 283), x 24-378, y 400-612. Header, Big line, Middle
/// line, Small line and an 80 pt glyph on the right. Rooms fill the text and supply the glyph.
struct WidgetItem: Identifiable, Equatable {
    let id: String
    /// 13 pt 600 caps, tracked .12 em, at y 429.
    var header: String
    /// A word at 38 pt 700, or (with `bigIsNumber`) an Outfit 56 number with its unit at half size.
    var big: String
    var bigIsNumber = false
    var unit: String?
    /// 20 pt 500.
    var middle = ""
    /// 15 pt 500 ink 2.
    var small = ""
    /// The Big line's color (a role color); nil is ink.
    var bigColor: Color?
    /// Hold the Big line to strike it (Done, Undo 10 s). Lookout and Purse have no strike.
    var strikeable = true
    /// The Big line's face (sheet 283 v3): Figtree 700 38, Deck's Barlow Condensed 600 at 50 in caps, or Galley's
    /// IBM Plex Sans Condensed 700 at 40 in caps (.04 em). Numbers stay Outfit.
    var face = BigFace.figtree
    /// The room's own short Middle and Small lines, shown at accessibility sizes (contract §8); nil keeps the cuts.
    var middleShort: String?
    var smallShort: String?
    /// A shorter true name for one too long for the line ("Tacos" for black bean tacos, never "Black bean").
    var bigShort: String?
    /// "about" before the number.
    var isAbout = false

    /// The Big line's forms, longest first: the whole name, the shorter one the room wrote, else the name without what
    /// follows "with", "for" or a comma. "and" never cuts: mac and cheese isn't mac.
    var bigForms: [String] {
        let whole = Self.opened(big)
        if let bigShort, !bigShort.isEmpty {
            return bigShort == big ? [whole] : [whole, Self.opened(bigShort)]
        }
        var forms = [whole]
        let words = whole.split(separator: " ").map(String.init)
        for count in stride(from: words.count - 1, to: 0, by: -1) {
            let next = words[count].lowercased()
            let ends = words[count - 1].last.map { ",:;".contains($0) } == true
            // "Look at the sky" isn't "Look": a place word needs a name of two words before it.
            guard ends || next.hasPrefix("(") || Self.joins.contains(next) || (count > 1 && Self.places.contains(next))
            else { continue }
            let kept = words.prefix(count).joined(separator: " ")
            forms.append(kept.trimmingCharacters(in: CharacterSet(charactersIn: ",:; ")))
        }
        return forms
    }

    /// The header's forms, longest first: whole, else what stands before its first comma ("For today").
    var headerForms: [String] {
        let short = header.prefix { $0 != "," }
        return short.count < header.count && !short.isEmpty ? [header, String(short)] : [header]
    }

    /// A line opens with a capital, whatever he typed ("family in India"). A name with its own capitals ("iPhone")
    /// keeps
    /// them.
    private static func opened(_ name: String) -> String {
        let first = name.prefix { $0 != " " }
        return first == first.lowercased() ? name.prefix(1).uppercased() + name.dropFirst() : name
    }

    private static let joins: Set<String> = ["with", "for"]
    private static let places: Set<String> = ["from", "in", "on", "at"]

    /// The Big line as VoiceOver says it: always the whole name.
    var spokenBig: String {
        [isAbout ? "about" : nil, big, unit].compactMap(\.self).joined(separator: " ")
    }

    enum BigFace { case figtree, deck, galley }
}

/// The widget section. Swipes across or up and down (past 50 / 44 pt) to the next item; hold the Big line 180 ms and
/// then 600 ms to strike it; tap opens. Reduce Motion: a plain swap.
struct LandingWidget<Glyph: View>: View {
    let items: [WidgetItem]
    @Binding var index: Int
    var open: (WidgetItem) -> Void
    var strike: (WidgetItem) -> Void = { _ in }
    @ViewBuilder let glyph: (WidgetItem) -> Glyph

    static var size: CGSize {
        LandingPlace.widget.frame.size
    }

    static var top: CGFloat {
        LandingPlace.widget.frame.minY
    }

    @Environment(\.roomLight) private var pageRoom
    @Environment(\.roomColorsWords) private var colorsWords
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag = CGSize.zero
    @State private var struck: Set<String> = []
    @State private var cue = HapticCue()
    @Environment(\.wordCarry) private var carry

    private var room: AppID? {
        colorsWords ? pageRoom : nil
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if items.indices.contains(index) {
                card(items[index])
                    .id(items[index].id)
                    .offset(x: lockedHorizontal ? drag.width * 0.9 : 0, y: lockedHorizontal ? 0 : drag.height * 0.9)
                    // Sheet 298: held back until it arrives (clear, then rising), never drawn and then hidden.
                    .transition(.asymmetric(insertion: .offset(y: reduceMotion ? 0 : 18).combined(with: .opacity),
                                            removal: .opacity))
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        // Sheet 298: the lines clip sideways only; a line rising in is never sliced by its own box or the place's.
        .sidewaysClip()
        .contentShape(Rectangle())
        // Before the tap and the hold on the lines, so a swipe that starts on the words turns too.
        .highPriorityGesture(swipe)
        .tesseraFeedback(cue)
        .accessibilityElement(children: .contain)
        .accessibilityAdjustableAction { direction in turn(direction == .increment ? 1 : -1) }
    }

    private var lockedHorizontal: Bool {
        abs(drag.width) > abs(drag.height)
    }

    /// Where the room wrote a shorter line, that is the only other one: a cut can say something else.
    static func forms(_ line: String, short: String?) -> [String] {
        let cuts = FitLine.cuts(line)
        return short.map { Array(cuts.prefix(1)) + [$0] } ?? cuts
    }

    private func card(_ item: WidgetItem) -> some View {
        let done = struck.contains(item.id)
        return ZStack(alignment: .topLeading) {
            header(item)
                .frame(width: Self.size.width, alignment: .leading)
                .offset(y: 17)
            bigLine(item, done: done).offset(y: 32)
            FitLine(
                forms: Self.forms(item.middle, short: item.middleShort),
                size: 20,
                color: Theme.Colors.ink,
                weight: .medium,
                short: item.middleShort
            )
            .frame(width: 262, alignment: .leading)
            .offset(y: 110)
            FitLine(
                forms: Self.forms(item.small, short: item.smallShort),
                size: 15,
                color: Theme.Colors.inkSecondary,
                weight: .medium,
                short: item.smallShort
            )
            .frame(width: 262, alignment: .leading)
            .offset(y: 142)
            glyph(item)
                .frame(width: 80, height: 80)
                .offset(x: 354 - 80, y: 32)
                .allowsHitTesting(false)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .onTapGesture {
            guard carry?.ownsTouch != true else { return }
            open(item)
        }
    }

    /// Whole when it fits, else its shorter form; the last one gets smaller before it would ever be cut.
    private func header(_ item: WidgetItem) -> some View {
        let forms = item.headerForms.map { form in
            Text(form.uppercased())
                .font(.custom("Figtree", size: 13, relativeTo: .caption).weight(.semibold))
                .tracking(13 * 0.12)
                .foregroundStyle(Theme.Colors.inkSecondary)
        }
        return ViewThatFits(in: .horizontal) {
            ForEach(forms.indices, id: \.self) { index in
                forms[index].fixedSize(horizontal: true, vertical: false)
            }
            forms[forms.count - 1].lineLimit(1).minimumScaleFactor(0.6)
        }
        .accessibilityLabel(item.header)
    }

    @ViewBuilder
    private func bigLine(_ item: WidgetItem, done: Bool) -> some View {
        let color = bigColor(item)
        Group {
            if item.bigIsNumber {
                number(item)
            } else {
                name(item)
            }
        }
        .foregroundStyle(done ? Theme.Colors.inkSecondary : color)
        .strikethrough(done, color: color)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(width: 262, height: 64, alignment: .leading)
        .opacity(carry?.isAway(item.id) == true ? WordCarry.ghost : 1)
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.78) {
            // A word he can carry finishes through its own hold.
            guard carry?.canHold(item.id) != true, carry?.ownsTouch != true else { return }
            finish(item)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.spokenBig)
        .accessibilityActions {
            if item.strikeable, !done {
                Button("Done") { strike(item) }
            }
        }
        // Hold still to finish it, or carry it to Tess (sheet 428). One that can't be finished stays in his hand.
        .carried(done ? nil : carriedWord(item), finish: item.strikeable ? { finish(item) } : nil)
    }

    /// In a room's light the big word wears the room's second color, so it never shares one with the room's name. An
    /// amount of money stays in the ink, and a word of the Log's wall keeps the color it has up there.
    private func bigColor(_ item: WidgetItem) -> Color {
        let own = item.bigColor ?? Theme.Colors.ink
        guard let room else { return own }
        if room == .money, item.bigIsNumber {
            return Theme.Colors.ink
        }
        if room == .notes, let color = item.bigColor, color != RoomLight.first(.notes) {
            return color
        }
        return Theme.Colors.big(room, isDark: scheme == .dark, else: own)
    }

    private func finish(_ item: WidgetItem) {
        guard item.strikeable, !struck.contains(item.id) else { return }
        withTesseraAnimation(Theme.Motion.firm, reduceMotion: reduceMotion) { _ = struck.insert(item.id) }
        cue.play(.done)
        strike(item)
    }

    /// The name as he holds it. A number is no thing to ask about.
    private func carriedWord(_ item: WidgetItem) -> WordCarry.Word? {
        guard !item.bigIsNumber, let name = item.bigForms.first else { return nil }
        return WordCarry.Word(id: item.id, text: name, size: 30, color: bigColor(item), item: item)
    }

    private func number(_ item: WidgetItem) -> some View {
        // "°" sits on its number; a word keeps a small gap.
        HStack(alignment: .firstTextBaseline, spacing: (item.unit?.count ?? 0) > 1 ? 6 : 2) {
            if item.isAbout {
                Text("about").font(.custom("Figtree", size: 16, relativeTo: .body))
                    .foregroundStyle(Theme.Colors.inkSecondary)
            }
            Text(item.big).font(.custom("Outfit", size: 56, relativeTo: .largeTitle).weight(.light))
            if let unit = item.unit {
                Text(unit).font(.custom("Figtree", size: 28, relativeTo: .title2).weight(.regular))
                    .foregroundStyle(Theme.Colors.inkSecondary)
            }
        }
    }

    /// One line, never wrapped: each form at full size, then a step smaller, before a shorter one is used. It stays
    /// larger than the line under it.
    private func name(_ item: WidgetItem) -> some View {
        let forms = item.bigForms
        // One flat list: ViewThatFits traps when two candidates share an ID, as a size inside each form's own loop did.
        let tries = forms.flatMap { form in [1, 0.85, 0.7].map { (form: form, scale: CGFloat($0)) } }
        return ViewThatFits(in: .horizontal) {
            ForEach(Array(tries.enumerated()), id: \.offset) { _, one in
                set(one.form, face: item.face, scale: one.scale).fixedSize(horizontal: true, vertical: false)
            }
            set(forms.last ?? item.big, face: item.face, scale: 0.7).minimumScaleFactor(0.6)
        }
    }

    private func set(_ name: String, face: WidgetItem.BigFace, scale: CGFloat) -> Text {
        switch face {
        case .figtree:
            Text(name).font(.custom("Figtree", size: 38 * scale, relativeTo: .largeTitle).weight(.bold))
        case .deck:
            Text(name.uppercased())
                .font(.custom("BarlowCondensed-SemiBold", size: 50 * scale, relativeTo: .largeTitle))
        case .galley:
            Text(name.uppercased())
                .font(.custom("IBMPlexSansCond-Bold", size: 40 * scale, relativeTo: .largeTitle))
                .tracking(40 * scale * 0.04)
        }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard carry?.ownsTouch != true else { return }
                drag = value.translation
            }
            .onEnded { value in
                guard carry?.ownsTouch != true else {
                    drag = .zero
                    return
                }
                let across = abs(value.translation.width) > abs(value.translation.height)
                let distance = across ? value.translation.width : value.translation.height
                let threshold: CGFloat = across ? 50 : 44
                if abs(distance) > threshold {
                    turn(distance < 0 ? 1 : -1)
                }
                withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) { drag = .zero }
            }
    }

    private func turn(_ delta: Int) {
        let next = index + delta
        guard items.indices.contains(next) else { return }
        withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) { index = next }
        cue.play(.pageTurn)
    }
}
