import SwiftUI
import UIKit

// A room's voice is the weight of its own name (sheet 407). The word "Deck" is who is speaking: its letters swell with
// his voice while it listens, a slow pass runs through them while it thinks, they go heavy when it speaks and thin when
// it can't answer. Each letter keeps the box it has at 700, so nothing beside the word ever moves.

/// The weights, pure, so they are tested without a screen.
enum RoomVoiceWeights {
    static let rest = 700.0, off = 300.0
    /// Reduce Motion: one still weight for each state.
    static func still(_ phase: RoomTalk.Phase) -> Double {
        switch phase {
        case .listening, .speaking: 800
        case .thinking: 500
        case .cannot, .stopped: off
        case .rest, .said, .passed: rest
        }
    }

    /// Whether the letters keep moving in this state, or come to a weight and stop.
    static func moves(_ phase: RoomTalk.Phase) -> Bool {
        phase == .listening || phase == .thinking || phase == .speaking
    }

    /// Where letter `index` of `count` is heading, `time` seconds into the state.
    static func target(_ phase: RoomTalk.Phase, index: Int, count: Int, time: Double, level: Double,
                       sinceBeat: Double) -> Double
    {
        switch phase {
        case .listening:
            // The wave reaches each letter about 160 ms after the one before it.
            return 420 + 430 * min(max(level, 0), 1) * (0.5 + 0.5 * sin(time * 7 - Double(index) * 1.15))
        case .thinking:
            let pass = time.truncatingRemainder(dividingBy: 1.7) / 1.7 * Double(count + 3) - 1
            return 430 + 420 * max(0, 1 - abs(pass - Double(index)) / 1.3)
        case .speaking:
            return 720 + 180 * max(0, 1 - max(sinceBeat, 0) / 0.2)
        case .rest, .said, .passed, .cannot, .stopped:
            return still(phase)
        }
    }

    /// The share of the way to go in one frame of `seconds`: 0.24 at 60 Hz, the same speed at 120.
    static func share(_ seconds: Double) -> Double {
        1 - pow(1 - 0.24, min(max(seconds, 0), 0.1) * 60)
    }
}

/// The letters' weights between frames. Not observed: the clock redraws the word, nothing else reads it.
@MainActor
private final class LetterWeights {
    private var weights: [Double] = []
    private var last: Date?
    private(set) var settled = true

    func step(to now: Date, count: Int, moving: Bool, target: (Int) -> Double) -> [Double] {
        if weights.count != count {
            weights = Array(repeating: RoomVoiceWeights.rest, count: count)
        }
        let share = RoomVoiceWeights.share(last.map { now.timeIntervalSince($0) } ?? 1 / 60)
        last = now
        var far = false
        for index in weights.indices {
            let goal = target(index)
            weights[index] += (goal - weights[index]) * share
            if abs(goal - weights[index]) > 2 {
                far = true
            } else if !moving {
                weights[index] = goal
            }
        }
        settled = !far && !moving
        return weights
    }
}

/// Figtree at any weight on its own axis. Weights are taken to the nearest ten, so a word that moves all day makes at
/// most sixty fonts a size.
@MainActor
enum RoomVoiceFont {
    private static let weightAxis = 0x7767_6874 // 'wght'
    private static var made: [String: UIFont] = [:]

    static func font(size: CGFloat, weight: Double) -> UIFont {
        let step = Int((weight / 10).rounded()) * 10
        let key = "\(step)-\(size)"
        if let font = made[key] {
            return font
        }
        let descriptor = UIFontDescriptor(fontAttributes: [
            .family: "Figtree",
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [weightAxis: Double(step)],
        ])
        if made.count > 300 {
            made = [:]
        }
        let font = UIFont(descriptor: descriptor, size: size)
        made[key] = font
        return font
    }

    static func scaled(_ size: CGFloat, _ typeSize: DynamicTypeSize) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: WordFit.category(typeSize))
        return UIFontMetrics(forTextStyle: .body).scaledValue(for: size, compatibleWith: traits)
    }
}

/// The word itself: in the room's title, at the head of its answer in Tess's layer, and at rest beside Tess.
struct RoomVoice: View {
    let word: String
    let phase: RoomTalk.Phase
    /// His voice and the last word's moment, read on each frame only.
    let talk: RoomTalk
    let size: CGFloat
    let color: Color
    /// The width the same word has at rest where this one stands (the room's title may be drawn smaller than its size
    /// to fit its place); the letters take exactly that size. Nil draws at `size`.
    var fits: CGFloat?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var weights = LetterWeights()
    @State private var began = Date()
    @State private var settled = true

    /// Room for a letter that swells past its box, so the canvas never cuts it.
    private static let bleed: CGFloat = 6

    var body: some View {
        let points = Self.points(word, size: RoomVoiceFont.scaled(size, typeSize), fits: fits)
        let letters = word.map { String($0) }
        let boxes = letters.map { letter in
            (letter as NSString).size(withAttributes: [
                .font: RoomVoiceFont.font(size: points, weight: RoomVoiceWeights.rest),
            ]).width
        }
        let height = RoomVoiceFont.font(size: points, weight: RoomVoiceWeights.rest).lineHeight
        let width = boxes.reduce(0, +)
        Group {
            if reduceMotion {
                drawing(letters, boxes, points,
                        Array(repeating: RoomVoiceWeights.still(phase), count: letters.count))
            } else {
                LiveClock(minimumInterval: 1 / 60, paused: settled && !RoomVoiceWeights.moves(phase)) { context in
                    let now = context.date
                    drawing(letters, boxes, points, weights.step(
                        to: now, count: letters.count, moving: RoomVoiceWeights.moves(phase)
                    ) { index in
                        RoomVoiceWeights.target(phase, index: index, count: letters.count,
                                                time: now.timeIntervalSince(began), level: talk.level,
                                                sinceBeat: talk.beat.map { now.timeIntervalSince($0) } ?? 1)
                    })
                    .onChange(of: now) {
                        if weights.settled != settled {
                            settled = weights.settled
                        }
                    }
                }
            }
        }
        .frame(width: width + 2 * Self.bleed, height: height)
        .padding(.horizontal, -Self.bleed)
        .onChange(of: phase, initial: true) {
            began = Date()
            settled = false
        }
        .accessibilityElement()
        .accessibilityLabel(word)
    }

    static func width(_ word: String, points: CGFloat) -> CGFloat {
        let font = RoomVoiceFont.font(size: points, weight: RoomVoiceWeights.rest)
        return word.reduce(0) { $0 + (String($1) as NSString).size(withAttributes: [.font: font]).width }
    }

    /// `size`, taken down so the word is as wide as it is at rest.
    static func points(_ word: String, size: CGFloat, fits: CGFloat?) -> CGFloat {
        guard let fits, fits > 0 else { return size }
        let natural = width(word, points: size)
        guard natural > fits else { return size }
        return size * fits / natural
    }

    private func drawing(_ letters: [String], _ boxes: [CGFloat], _ points: CGFloat,
                         _ weights: [Double]) -> some View
    {
        Canvas { context, canvas in
            var left = Self.bleed
            for index in letters.indices {
                let font = RoomVoiceFont.font(size: points, weight: weights[index])
                context.draw(Text(letters[index]).font(Font(font as CTFont)).foregroundStyle(color),
                             at: CGPoint(x: left + boxes[index] / 2, y: canvas.height / 2), anchor: .center)
                left += boxes[index]
            }
        }
    }
}

extension RoomTalk {
    enum FootAction: String {
        case stop = "talk.stop", again = "talk.again", key = "talk.key", goOn = "talk.goOn"
    }

    /// The foot's action while it thinks for long or can't answer, in its own room; nil leaves the room's.
    var foot: SlotContent? {
        guard phase != .rest, site == .room else { return nil }
        let color = Self.color(title)
        func action(_ act: FootAction, _ verb: String, _ object: String) -> SlotContent {
            SlotContent(id: ContentID(act.rawValue), kind: .action,
                        payload: .action([ShellStep(id: act.rawValue, verb: verb, object: object)], accent: color))
        }
        switch (phase, slow) {
        case (.thinking, .reading): return action(.stop, "Stop", "the \(title) is reading it")
        case (.thinking, .still): return action(.stop, "Stop", "still reading")
        case (.cannot, _) where remedy == .key: return action(.key, "Add", "the key in Settings")
        case (.cannot, _), (.stopped, _): return action(.again, "Again", "with the same words")
        default: return nil
        }
    }

    /// The room's own color.
    static func color(_ title: String) -> Color {
        switch title {
        case "Deck": Theme.Colors.Accent.training
        default: Theme.Colors.ink
        }
    }
}
