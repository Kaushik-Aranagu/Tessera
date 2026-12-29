import SwiftUI
import TesseraCore

/// The rooms Home opens (named for sheet 137, where they began), each a room in the shell or its own full-screen page.
enum HomeV2Door: Identifiable, Hashable {
    case review
    case app(HomeApp)
    /// Bridge's dial (sheet 283): the weather landing and Settings are doors too.
    case lookout
    case settings
    /// The Chart room (experimental, behind the `chartRoom` flag).
    case chart

    /// The doorway's colour for this room.
    var accent: Color {
        switch self {
        case .review: HomeApp.routines.accent
        case let .app(app): app.accent
        case .lookout: Color(light: 0xC9772E, dark: 0xE8A06A)
        case .settings: Theme.Colors.ink
        case .chart: Theme.Colors.Accent.chart
        }
    }

    /// The room Tess takes her colour from on this door's landing; nil for the week, Lookout and Settings.
    var roomID: AppID? {
        guard case let .app(app) = self else { return nil }
        return switch app {
        case .training: .training
        case .kitchen: .kitchen
        case .money: .money
        case .notes: .notes
        case .lists: .lists
        case .routines: .routines
        case .tasks: nil
        }
    }

    var id: String {
        switch self {
        case .review: "review"
        case let .app(app): app.rawValue
        case .lookout: "lookout"
        case .settings: "settings"
        case .chart: "chart"
        }
    }
}

extension HomeLink {
    /// The room Tess takes her colour from when this link's page is a room landing.
    var roomID: AppID? {
        switch self {
        case .training: .training
        case .recipes, .groceries, .pantry, .pasteRecipe: .kitchen
        case .money: .money
        case .notes: .notes
        case .lists: .lists
        case .review, .today, .settings: nil
        }
    }
}

/// The page a door opens: Review's page, or an app's landing (or its page where the landing isn't built yet).
struct HomeV2DoorPage: View {
    let door: HomeV2Door
    @State private var link: HomeLink?

    var body: some View {
        Group {
            switch door {
            case .review:
                ScrollView { ReviewPage().padding(.horizontal, Theme.Spacing.gutter) }
            case .app(.training):
                if LandingSwitch.isOn {
                    TrainingRoomView()
                } else {
                    ScrollView { TrainingPage().padding(.horizontal, Theme.Spacing.gutter) }
                }
            case .app(.kitchen):
                // The landing owns its whole frame (landing contract §1): no scroll, no padding around it.
                KitchenLandingPage()
            case .app(.money): MoneyLandingView()
            case .app(.notes): NotesView()
            case .app(.lists): ListsView()
            case .app(.tasks): TasksLandingPage()
            case .app(.routines):
                // Routines' landing is Builder A's (sheet 131 L4); until then its plans.
                ScrollView { TrainingPage().padding(.horizontal, Theme.Spacing.gutter) }
            case .lookout: WeatherLandingView()
            case .chart: ChartShellHost()
            case .settings: NavigationStack { SettingsPage(cameFrom: "Bridge") }
            }
        }
        .scrollIndicators(.hidden)
        .background { ThemedBackground() }
        .environment(\.openHomeLink) { link = $0 }
        .fullScreenCover(item: $link) { link in
            link.destination
                .safeAreaInset(edge: .top, spacing: 0) {
                    HStack {
                        Spacer()
                        Button("Close") { self.link = nil }
                            .buttonStyle(InkLabelWordStyle())
                    }
                    .padding(.horizontal, Theme.Spacing.gutter - 8)
                }
        }
    }
}
