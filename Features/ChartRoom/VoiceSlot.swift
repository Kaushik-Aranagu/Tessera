import SwiftUI
import TesseraCore

// The voice slot (sheets 395 to 398): one place, 354 x 84 at (24, 528), for an example to say, his own words while she
// reads them, and her line. It never moves, so nothing else in the room does either.

/// The examples the empty room offers, one at a time. They never use his things.
struct RoomExample: Equatable {
    let sentence: String
    let names: [Place: String]

    static let all: [RoomExample] = [
        RoomExample(sentence: "My coffee, how many cups and what kind",
                    names: [.title: "Coffee", .keystone: "Cups", .widget: "What you had last",
                            .dial: "A door for each kind"]),
        RoomExample(sentence: "Books I lend, who has them and since when",
                    names: [.title: "Lent books", .keystone: "Days out", .widget: "The last one you lent",
                            .dial: "A door for each person"]),
        RoomExample(sentence: "My swims, how far and how they felt",
                    names: [.title: "Swims", .keystone: "Yards", .widget: "Your last swim",
                            .dial: "A door for each month"]),
    ]
    static let every = 5.2

    static func at(_ index: Int) -> RoomExample {
        all[((index % all.count) + all.count) % all.count]
    }
}

struct VoiceSlot: View {
    let model: ChartRoomModel
    let accent: Color
    let example: RoomExample?
    let reduceMotion: Bool

    static let frame = CGRect(x: 24, y: 528, width: 354, height: 84)

    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let words = hisWords {
                Button { touch() } label: {
                    SaidWords(words: words, reading: model.isThinking, found: Set(model.flights.map(\.word)),
                              accent: accent, reduceMotion: reduceMotion)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.kept == nil ? "Stop. You said \(words)" : "You said \(words)")
                .accessibilityHint(model.kept == nil ? "" : "Opens your words to fix them")
                .accessibilityIdentifier("chart.heard")
            }
            if let note = model.note {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    TessLine(text: note.line, size: hisWords == nil ? 20 : 15, color: Theme.Colors.ink) {
                        app.soul.lineStarted()
                    }
                    if let button = note.button {
                        plain(button, id: "chart.offer") { model.takeOffer() }
                    }
                }
                .id(note.line)
            } else if hisWords == nil, let example {
                Button { model.tell(example.sentence) } label: {
                    Text("Try \u{201C}\(example.sentence)\u{201D}")
                        .font(.custom("Newsreader", size: 20, relativeTo: .body).italic())
                        .foregroundStyle(Theme.Colors.inkSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .id(example.sentence)
                .transition(.asymmetric(insertion: .offset(y: 6).combined(with: .opacity), removal: .opacity))
                .accessibilityLabel("Try saying \(example.sentence)")
                .accessibilityIdentifier("chart.example")
                plain("Type it instead", id: "chart.type") { model.type() }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(width: Self.frame.width, alignment: .topLeading)
        .tesseraAnimation(.easeOut(duration: 0.36), value: example)
    }

    private var hisWords: String? {
        if !model.heard.isEmpty {
            return model.heard
        }
        return model.kept == nil ? nil : model.retry
    }

    private func touch() {
        if model.kept == nil {
            model.touchWords()
        } else {
            model.type()
        }
    }

    private func plain(_ text: String, id: String, act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(text)
                .font(.custom("Figtree", size: 15, relativeTo: .callout).weight(.medium))
                .foregroundStyle(accent)
                .frame(minHeight: 28, alignment: .leading)
                // The words are 28 pt tall in the slot; a touch reaches 8 pt past them each way.
                .contentShape(Rectangle().inset(by: -8))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

/// The line he types (sheet 399): right above the keyboard, with Go as its return key. The keyboard going down any other
/// way keeps his words.
struct TypingLine: View {
    let model: ChartRoomModel
    let accent: Color

    static let top: CGFloat = 436

    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The line comes up once the details that had its place have left (0.26 s), so the two never share it.
    @State private var isUp = false

    var body: some View {
        TextField(label, text: line, prompt: prompt, axis: .vertical)
            .font(.custom("Newsreader", size: 20, relativeTo: .body).italic())
            .foregroundStyle(Theme.Colors.ink)
            .tint(accent)
            .lineLimit(1 ... 3)
            .submitLabel(.go)
            .focused($focused)
            .onSubmit { model.go() }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: VoiceSlot.frame.width, alignment: .topLeading)
            .opacity(isUp ? 1 : 0)
            .onAppear {
                focused = true
                withTesseraAnimation(.easeOut(duration: 0.16).delay(reduceMotion ? 0 : 0.26),
                                     reduceMotion: reduceMotion) { isUp = true }
            }
            .onChange(of: focused) { was, now in
                if was, !now {
                    model.putDown()
                }
            }
            .accessibilityIdentifier("chart.typing")
    }

    private var label: String {
        model.renaming.map { "A new name for \($0.name.lowercased())" } ?? "What to keep track of"
    }

    private var prompt: Text {
        Text(model.renaming == nil ? MadeRoomPages.sentence(model.sayObject) : label).foregroundStyle(Theme.Colors.inkTertiary)
    }

    /// A line that wraps takes Return as a new line, so Return's own line break is what sends.
    private var line: Binding<String> {
        Binding {
            model.typed ?? ""
        } set: { new in
            guard model.typed != nil else { return }
            let read = AskDraft.read(old: model.typed ?? "", new: new)
            model.typed = read.text
            if read.send {
                model.go()
            }
        }
    }
}

/// Where a word of his sits on screen, so it can leave from there.
struct SaidWordFrames: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { first, _ in first }
    }
}

/// What he said, in quotes. While she reads it a word at a time comes up to ink and back; the words that decided
/// something wear the room's color.
private struct SaidWords: View {
    let words: String
    let reading: Bool
    let found: Set<String>
    let accent: Color
    let reduceMotion: Bool

    /// Each word takes 620 ms, 110 ms after the one before, then a short rest.
    private static let step = 0.11
    private static let length = 0.62
    private static let rest = 0.5

    /// The end of a long sentence shows: two lines hold about sixteen words.
    private var units: [String] {
        let all = words.split(separator: " ").map(String.init)
        guard all.count > 14 else { return all }
        return Array(all.suffix(14))
    }

    static func key(_ word: String) -> String {
        word.lowercased().trimmingCharacters(in: CharacterSet.letters.union(.decimalDigits).inverted)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !reading || reduceMotion)) { context in
            let units = units
            let whole = Double(units.count) * Self.step + Self.length + Self.rest
            let time = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: whole)
            TessFlow(spacing: 5, lineSpacing: 0) {
                ForEach(Array(units.enumerated()), id: \.offset) { index, word in
                    let key = Self.key(word)
                    Text((index == 0 ? "\u{201C}" : "") + word + (index == units.count - 1 ? "\u{201D}" : ""))
                        .font(.custom("Newsreader", size: 20, relativeTo: .body).italic())
                        .foregroundStyle(found.contains(key) ? accent : color(index, time))
                        .fixedSize()
                        .anchorPreference(key: SaidWordFrames.self, value: .bounds) {
                            found.contains(key) ? [key: $0] : [:]
                        }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
    }

    private func color(_ index: Int, _ time: Double) -> Color {
        guard reading, !reduceMotion else { return Theme.Colors.inkSecondary }
        let at = (time - Double(index) * Self.step) / Self.length
        let lit = at > 0 && at < 1 ? sin(at * .pi) : 0
        return Theme.Colors.inkSecondary.mix(with: Theme.Colors.ink, by: lit)
    }
}

/// A word of his leaving his sentence for its place: 480 ms, then it is the part that was waiting there.
struct FlyingWord: View {
    let word: String
    let from: CGRect
    let to: CGRect
    let delay: Double
    let color: Color
    @State private var there = false
    @State private var gone = false

    var body: some View {
        Text(word)
            .font(.custom("Newsreader", size: 20, relativeTo: .body).italic())
            .foregroundStyle(color)
            .fixedSize()
            .scaleEffect(there ? 1.6 : 1, anchor: .topLeading)
            .opacity(gone ? 0 : 1)
            .offset(x: there ? to.minX : from.minX, y: there ? to.minY : from.minY)
            .task {
                withTesseraAnimation(.timingCurve(0.3, 0.7, 0.2, 1, duration: 0.48).delay(delay), reduceMotion: false) {
                    there = true
                }
                withTesseraAnimation(.easeOut(duration: 0.18).delay(delay + 0.36), reduceMotion: false) { gone = true }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
