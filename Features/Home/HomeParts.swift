import SwiftUI
import TesseraCore

/// The day stroke's colours, morning to evening, per look (themes.md, theme-contrast-fixes.md B3/B7). Dark looks
/// use the look's own `daySpectrum`. Light looks (Porcelain, Celadon) darken the sky and amber stops to reach 3:1 on
/// white; those two values are for this stroke only and never become text colours. Plein keeps its own stroke.
enum HomeStroke {
    /// Line widths, behind one place while Design tunes them (ink-line.md).
    static let day: CGFloat = 6
    static let now: CGFloat = 7.5
    static let session: CGFloat = 4
    static let carriage = CGSize(width: 40, height: 2)
    static let underAmount: CGFloat = 2

    static var gradient: Gradient {
        let look = ThemeStore.shared.paintLook
        if look.field == .plein {
            return Gradient(colors: [Color(hex: 0x9EC3D6), Color(hex: 0x8FB58A), Color(hex: 0x7A5C8E),
                                     Color(hex: 0xE0A35C), Color(hex: 0xC8452F)])
        }
        guard !look.isDark else { return Gradient(colors: Theme.Colors.daySpectrum) }
        return Gradient(colors: [Color(hex: 0x509BD5), Theme.Colors.health, Theme.Colors.context,
                                 Color(hex: 0xC58700), Theme.Colors.live])
    }
}

/// His four areas, each with the live line `AreaLines` reads for it.
enum HomeArea: CaseIterable {
    case review, today, training, kitchen

    var title: String {
        switch self {
        case .review: "Review"
        case .today: "Today"
        case .training: "Training"
        case .kitchen: "Kitchen"
        }
    }
}

/// Space the pages keep free of Tess.
enum HomeRoom {
    /// Kept free at the bottom of a page, on top of the 56 pt RootView keeps for her.
    static let dockClearance: CGFloat = 48
}

// MARK: - Entry points

/// The screens Home reaches that are not objects: Notes, Review, Groceries, Pantry and Recipes.
enum HomeLink: Hashable, CaseIterable, Identifiable {
    case groceries, lists, pantry, recipes, pasteRecipe, notes, review, money, settings, training, today

    var id: Self {
        self
    }

    var title: String {
        switch self {
        case .groceries: "Groceries"
        case .lists: "Lists"
        case .pantry: "Pantry"
        case .recipes: "Recipes"
        case .pasteRecipe: "Paste a recipe"
        case .notes: "Notes"
        case .review: "The week"
        case .money: "Money"
        case .settings: "Settings"
        case .training: "Training"
        case .today: "Today"
        }
    }

    @MainActor @ViewBuilder
    var destination: some View {
        switch self {
        case .groceries: GroceriesView()
        case .lists: ListsView()
        case .pantry: PantryView()
        // The class page of Recipe (sheet 87); a row opens its recipe.
        case .recipes: RecipesShelfView()
        case .pasteRecipe: PasteRecipeView()
        case .notes: NotesView()
        case .review: ReviewView()
        case .money: MoneyLandingView()
        // The landing while Settings › Review › Landing pages is On; else the full page as it was.
        case .training: if LandingSwitch.isOn {
                TrainingRoomView()
            } else {
                ScrollView { TrainingPage().padding(.horizontal, Theme.Spacing.gutter) }
            }
        case .today: TodayRoomView()
        // Settings as its own page from Home's top row, with Close above it (Kaushik, Oct 22: he couldn't find it).
        case .settings: NavigationStack { SettingsPage(cameFrom: "Home") }.environment(\.animateEntrance, true)
        }
    }
}

extension EnvironmentValues {
    @Entry var openHomeLink: (HomeLink) -> Void = { _ in }
}

// MARK: - Sibling rail

/// Each page's hero travels at 70% of the page while paging (30% parallax). Reduce Motion: none.
private struct SiblingParallax: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.inHomeDeck) private var inDeck

    func body(content: Content) -> some View {
        // In the lens deck the pages are drawn outside the pager: no parallax.
        let amount: CGFloat = reduceMotion || inDeck ? 0 : 0.3
        // The phase is −1 … 1 as the hero's page slides out to either side, and exactly 0 at rest.
        content.scrollTransition(.interactive, axis: .horizontal) { effect, phase in
            effect.offset(x: -phase.value * amount * 390)
        }
    }
}

extension View {
    /// Apply to a sibling page's hero.
    func siblingParallax() -> some View {
        modifier(SiblingParallax())
    }
}

// MARK: - Data

/// Pure-ish helpers behind Home, kept out of the views so they can be tested.
@MainActor
enum HomeData {
    /// Upcoming items after the hero: not done, not the current task, and not already over.
    static func upcoming(_ schedule: [ScheduleItem], excluding current: ScheduleItem?, now: Date) -> [ScheduleItem] {
        schedule.filter { item in
            item.id != current?.id && !item.isDone && item.end > now && (item.isWorkout || item.start >= now)
        }
    }

    /// Yesterday, today and tomorrow, each holding the schedule items that start on that day. His day runs to
    /// 04:00 (B2): at 01:00 the today lane is still the day that's ending.
    static func lanes(_ model: AppModel, now: Date, calendar: Calendar = .current) -> [DayLane] {
        let tesseraDay = TesseraDay(calendar: calendar)
        return (-1 ... 1).compactMap { offset in
            let day = tesseraDay.day(offset, after: now)
            let items = model.schedule(around: offset == 0 ? now : day)
                .filter { tesseraDay.day(of: $0.start) == day }
            let workouts = model.ledger.finishedWorkouts(onDay: day).compactMap { summary -> ClosedRange<Date>? in
                guard let end = summary.endedAt else { return nil }
                return min(summary.startedAt ?? end, end) ... end
            }
            return DayLane(offset: offset, date: day, items: items, workouts: workouts)
        }
    }

    /// When each workout finished (or, for one still running, when it started), skipping planned ones.
    static func trainingDates(_ model: AppModel) -> [(workout: ObjectRecord, date: Date)] {
        model.objects(of: .workout).compactMap { workout in
            if case let .date(date)? = model.store.value("endedAt", of: workout) {
                return (workout, date)
            }
            if model.session?.workout.id == workout.id,
               case let .date(date)? = model.store.value("startedAt", of: workout)
            {
                return (workout, date)
            }
            return nil
        }
    }
}

// MARK: - Spoken time

/// Times and counts in words for the italic context lines: "twenty to four", "this evening at six".
enum SpokenTime {
    static func number(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .spellOut
        formatter.locale = Locale(identifier: "en")
        return formatter.string(from: value as NSNumber) ?? "\(value)"
    }

    /// "four", "quarter past three", "twenty to four", "seventeen minutes past three".
    static func clock(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = parts.hour ?? 0, minute = parts.minute ?? 0
        func name(_ hour: Int) -> String {
            switch hour % 24 {
            case 0: "midnight"
            case 12: "noon"
            default: number((hour + 11) % 12 + 1)
            }
        }
        switch minute {
        case 0: return name(hour)
        case 15: return "quarter past \(name(hour))"
        case 30: return "half past \(name(hour))"
        case 45: return "quarter to \(name(hour + 1))"
        case let minute where minute < 30:
            return "\(number(minute))\(minute % 5 == 0 ? "" : " minutes") past \(name(hour))"
        default:
            let left = 60 - minute
            return "\(number(left))\(left % 5 == 0 ? "" : " minutes") to \(name(hour + 1))"
        }
    }

    /// "morning", "afternoon", "evening", "night".
    static func partOfDay(_ date: Date, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: date) {
        case 5 ..< 12: "morning"
        case 12 ..< 17: "afternoon"
        case 17 ..< 22: "evening"
        default: "night"
        }
    }

    /// "this evening, six", "tomorrow, half past seven", "Friday, nine".
    static func when(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let atTime = ", \(clock(date, calendar: calendar))"
        // His day runs to 04:00 (B3): at 01:00 "this afternoon" means the coming afternoon only if it's still his day.
        let tesseraDay = TesseraDay(calendar: calendar)
        if tesseraDay.isSameDay(date, now) {
            let part = partOfDay(date, calendar: calendar)
            return part == "night" ? "tonight\(atTime)" : "this \(part)\(atTime)"
        }
        if tesseraDay.isSameDay(date, tesseraDay.adding(days: 1, to: now)) {
            return "tomorrow\(atTime)"
        }
        return "\(date.formatted(.dateTime.weekday(.wide)))\(atTime)"
    }
}

extension EnvironmentValues {
    /// True for the copies of Home's pages drawn in the tab lens deck.
    @Entry var inHomeDeck = false
}
