import SwiftUI
import TesseraCore
import TesseraTess

/// Where the question stands, and whether that is over the action word.
struct HeardPlace: Equatable {
    var frame: CGRect?
    var isLifted: Bool
}

/// "80 for 8?" beside Tess, when "848" was heard in a workout. Nothing is saved until he taps the set (or says yes),
/// so each one is a large word for a tired hand. "No" stands after them, lighter and just as easy to hit.
struct HeardSetWords: View {
    let ask: TessHeardSetAsk
    let answer: (TessHeardSetAsk.Option) -> Void
    let decline: () -> Void

    /// The word that saves nothing, here and among her replies on Home.
    static let noWord = "No"

    /// Each word's touch area: as tall as a one-line Undo beside her may be, so nothing rises over y 780.
    static let touch = CGSize(width: 64, height: 52)
    /// How long the question stays: as long as a "yes" still answers it.
    static let stays = Duration.seconds(60)

    var body: some View {
        let parts = Self.parts(of: ask.line, options: ask.options.map(\.words))
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                if !parts.lead.isEmpty {
                    quiet(parts.lead).padding(.trailing, Theme.Spacing.s)
                }
                words(parts.sets, isStacked: false)
            }
            VStack(alignment: .trailing, spacing: 0) {
                if !parts.lead.isEmpty {
                    quiet(parts.lead)
                }
                words(parts.sets, isStacked: false)
            }
            VStack(alignment: .trailing, spacing: 0) {
                if !parts.lead.isEmpty {
                    quiet(parts.lead)
                }
                words(parts.sets, isStacked: true)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ask.line)
    }

    @ViewBuilder
    private func words(_ sets: [String], isStacked: Bool) -> some View {
        let layout = isStacked ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 0))
        layout {
            ForEach(Array(ask.options.enumerated()), id: \.offset) { index, option in
                HStack(spacing: 0) {
                    if index > 0 {
                        quiet(isStacked ? "or " : ", or ")
                    }
                    Button { answer(option) } label: {
                        Text(sets[index])
                            .font(Theme.voice(size: 26).weight(.semibold))
                            .foregroundStyle(Theme.Colors.ink)
                            .frame(minWidth: Self.touch.width, minHeight: Self.touch.height)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.valueWash)
                    .accessibilityHint("Saves this set")
                    .accessibilityIdentifier("heardSet.\(index)")
                    if index == ask.options.count - 1 {
                        quiet("?")
                    }
                }
            }
            Button(action: decline) {
                quiet(Self.noWord)
                    .frame(minWidth: Self.touch.width, minHeight: Self.touch.height)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.valueWash)
            .accessibilityHint("Saves nothing")
            .accessibilityIdentifier("heardSet.no")
        }
    }

    private func quiet(_ text: String) -> some View {
        Text(text).font(Theme.voice).foregroundStyle(Theme.Colors.tess)
    }

    /// The question as she writes it, cut into what comes first ("Romanian Deadlift") and the sets he can touch, with
    /// their unit when it isn't his usual one.
    static func parts(of line: String, options: [String]) -> (lead: String, sets: [String]) {
        guard let first = options.first, let weight = first.components(separatedBy: " for ").first,
              let start = line.range(of: weight, options: .backwards, range: line.startIndex ..< firstEnd(of: line))
        else { return ("", options) }
        let sets = line[start.lowerBound...].dropLast().components(separatedBy: ", or ")
        return (line[..<start.lowerBound].trimmingCharacters(in: .whitespaces),
                sets.count == options.count ? sets : options)
    }

    /// Where the first set's weight ends at the latest: a lift's own name may hold a number too.
    private static func firstEnd(of line: String) -> String.Index {
        line.range(of: " for ")?.lowerBound ?? line.endIndex
    }

    /// How far over the foot of her touch box (`foot`) the question stands: at the largest text sizes, where it can't
    /// fit beside the action word, it goes over it, like an Undo that can't, and the word stays and works. Its sides
    /// don't move with it, so the answer holds once it has moved.
    static func lift(_ frame: CGRect?, verb: CGRect?, foot: CGFloat, isLargest: Bool) -> CGFloat? {
        guard isLargest, let frame, let verb, foot > 0, frame.minX < verb.maxX + FootWordsSpot.clear else { return nil }
        return max(0, foot - verb.minY + FootWordsSpot.clear / 2)
    }

    /// A short question stands beside the room's action word, which stays and works; a longer one moves it aside.
    static func movesActionWord(_ frame: CGRect, verb: CGRect?) -> Bool {
        guard frame.height <= FootWordsSpot.ceiling else { return true }
        return verb.map { frame.minX < $0.maxX + FootWordsSpot.clear } ?? false
    }
}

#if DEBUG
    /// `-talkWalk heardset|heardsettap|heardsetno|homeheardset`: what the microphone made of "eighty for eight", said
    /// for him in a
    /// demo workout, since a film can't speak.
    ///
    /// - heardset: in the Deck's bar; the question waits for a tap
    /// - heardsettap: the same, and the set is tapped after 4 s
    /// - heardsetno: the same, and "No" is tapped after 4 s
    /// - homeheardset: in Tess's layer on Home; the set is one of the replies under her line
    @MainActor @Observable
    final class HeardSetWalk {
        static let shared = HeardSetWalk()
        var says: String?
        var taps = 0
        var declines = 0

        /// A bench workout is under way, 80 kg for 8 so far, with its own screen put away.
        static func lift(_ model: AppModel) {
            guard let workoutClass = model.classDef(.workout), let root = model.classDef(.exercise),
                  let bench = ClassResolver.descendants(of: root).first(where: { $0.name == "Bench Press" })
            else { return }
            let workout = model.store.create(workoutClass, title: "Bench")
            guard let entry = try? model.engine.perform(AddExercise(workout: workout.id, exercise: bench.id), by: .user)
                .output.id else { return }
            _ = try? model.engine.perform(LogSet(entry: entry, weight: 80, reps: 8), by: .user)
            model.startWorkout(workout)
            model.isWorkoutPresented = false
        }

        func play(_ scene: String, stage: BridgeStage) async {
            guard !scene.hasPrefix("home") else { return stage.tessHeard("848") }
            says = "848"
            guard scene != "heardset" else { return }
            try? await Task.sleep(for: .seconds(4))
            if scene == "heardsetno" {
                declines += 1
            } else {
                taps += 1
            }
        }
    }
#endif
