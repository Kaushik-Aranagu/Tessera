import SwiftUI
import TesseraCore

/// Today (sheet 211): the title, one fact line, then the day in order at 40 pt a line, name left and time right
/// (Outfit 300). His things are in ink, the sun in ink 3. Core supplies the lines already masked, so a private item
/// reads by its shown label. Calendar text is drawn here and goes nowhere else.
struct TodayRoomView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var today: TodayFacts?
    /// The hour's light over the lake (sheet 443): Today is every room's, so it stands in the one that is there now.
    @State private var light: AppID?

    static let rowHeight: CGFloat = 40

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // No visible "‹ Home": the edge swipe goes back, and VoiceOver has a hidden Back to Home.
                Button("Back to Home") { dismiss() }
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                    .accessibilityLabel("Back to Home")
                Text("Today")
                    .font(Theme.voice(size: 34).weight(.semibold))
                    .foregroundStyle(Theme.Colors.ink)
                    .padding(.top, 44)
                    .accessibilityAddTraits(.isHeader)
                if let today {
                    Text(today.factLine)
                        .font(Theme.voice(size: 17))
                        .foregroundStyle(Theme.Colors.inkSecondary)
                        .padding(.top, 6)
                        .padding(.bottom, 20)
                    ForEach(Array(today.lines.enumerated()), id: \.offset) { _, line in
                        row(line)
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.gutter)
        }
        .scrollIndicators(.hidden)
        .background { ThemedBackground() }
        .environment(\.roomLight, light)
        .background { EdgeSwipeBack() }
        .simultaneousGesture(
            DragGesture(minimumDistance: 24, coordinateSpace: .global).onEnded { value in
                if value.startLocation.x < 28, value.translation.width > 80 {
                    dismiss()
                }
            }
        )
        .accessibilityAction(.escape) { dismiss() }
        .onAppear(perform: load)
    }

    /// The name, then each shorter form with a trailing word dropped (at least one word stays), none ending on a stop
    /// word.
    static func forms(of name: String) -> [String] {
        let words = name.split(separator: " ").map(String.init)
        guard words.count > 1 else { return [name] }
        let all = (1 ... words.count).reversed().map { count in
            count == words.count ? name : HomeBoard.trimTail(words.prefix(count).joined(separator: " "))
        }
        // A shorter form never ends on a stop word ("at", "to", "for", ...).
        return all.enumerated().filter { $0.offset == 0 || !HomeBoard.endsOnStopWord($0.element) }.map(\.element)
    }

    /// What a line is, for the row where its name will not fit.
    static func classWord(of line: TodayLine) -> String {
        if line.isCalendar {
            return "Event"
        }
        return switch line.kind {
        case .sunrise: "Sunrise"
        case .sunset: "Sunset"
        case .item(.training?): "Workout"
        case .item(.routines?): "Routine"
        case .item: "Task"
        }
    }

    private func row(_ line: TodayLine) -> some View {
        let sun = line.kind == .sunrise || line.kind == .sunset
        let tint = sun || line.isPast ? Theme.Colors.inkTertiary : Theme.Colors.ink
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            // Fixed layout: never an ellipsis, a smaller face, a wrap or a taller row. The longest form that fits one
            // line at 19 (words cut from the end); when not even one word fits, the line's class word.
            ViewThatFits(in: .horizontal) {
                ForEach(Self.forms(of: line.name), id: \.self) { form in
                    Text(form).font(Theme.voice(size: 19)).lineLimit(1).fixedSize()
                }
                Text(Self.classWord(of: line)).font(Theme.voice(size: 19)).lineLimit(1).fixedSize()
            }
            .foregroundStyle(tint)
            Spacer(minLength: 8)
            Text(HouseTime.clock(line.time))
                .font(Theme.numeral(19, weight: .light))
                .foregroundStyle(tint)
        }
        .frame(minHeight: Self.rowHeight)
        .accessibilityElement(children: .combine)
    }

    private func load() {
        let now = AppClock.now
        let facts = MosaicFacts.make(engine: model.engine, now: now)
        today = TodayFacts.make(engine: model.engine, facts: facts)
        light = Self.light(at: now, sunrise: facts.sunrise, sunset: facts.sunset)
    }

    /// Dawn is the Watch's light, the day the Deck's, late sun the Galley's, and dusk and night the Log's.
    static func light(at now: Date, sunrise: Date, sunset: Date) -> AppID {
        let hour = 3600.0
        return switch now {
        case ..<sunrise.addingTimeInterval(-hour): .notes
        case ..<sunrise.addingTimeInterval(1.5 * hour): .routines
        case ..<sunset.addingTimeInterval(-2.5 * hour): .training
        case ..<sunset.addingTimeInterval(0.25 * hour): .kitchen
        default: .notes
        }
    }
}
