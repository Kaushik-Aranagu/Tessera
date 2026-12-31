import SwiftUI
import UIKit

/// Lookout, the Weather landing on the sheet 283 scaffold: the page is the sky, the keystone is the night across the
/// glass (sheet 407), Hours, Week and Air on the dial, "Rain alert" at the foot. Never a city.
/// Entry: `-weatherLanding` on the simulator (there is no Weather room in the app yet).
struct WeatherLandingView: View {
    @State private var door: WeatherDoor?

    var body: some View {
        NavigationStack {
            WeatherLandingPage(openDoor: { door = $0 })
                .navigationDestination(item: $door) { WeatherDoorPage(door: $0) }
        }
    }
}

enum WeatherDoor: String, Hashable, Identifiable, CaseIterable {
    case hours, outside, tonight, week, air, sky

    var id: String {
        rawValue
    }

    var name: String {
        switch self {
        case .hours: "Hours"
        case .outside: "Outside"
        case .tonight: "Tonight"
        case .week: "This week"
        case .air: "Air"
        case .sky: "Sky"
        }
    }
}

enum WeatherAccent {
    static let room = Color(light: 0xC9772E, dark: 0xE8A06A)
    /// "Good" air in go green (241's done green).
    static let good = Color(light: 0x25803D, dark: 0x8FC9A0)
}

struct WeatherLandingPage: View {
    let openDoor: (WeatherDoor) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var focus = 0
    @State private var switcherIndex = 0
    @State private var switcherVerticalIndex = 0
    @State private var widgetIndex = 0
    @State private var alertOn = WeatherRainAlert.isOn()
    @State private var glass = LookoutGlass()
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            let facts = LookoutRoomContent.Facts(
                snapshot: LiveWeather.shared.snapshot(now: AppClock.now),
                alertOn: alertOn
            )
            let snapshot = facts.snapshot
            let night = facts.night
            LandingScaffold(title: "Lookout", accent: WeatherAccent.room, navWord: "Bridge", onBack: { dismiss() },
                            switcher: facts.isEmpty ? [] : WeatherWords.switcher, switcherIndex: $switcherIndex,
                            switcherVerticalIndex: $switcherVerticalIndex,
                            needs: snapshot.missing.map { [WeatherWords.missingLine($0)].compactMap(\.self) } ?? facts
                                .needs(switcherIndex),
                            keystone: { LookoutGlassKeystone(glass: glass, night: night) },
                            caption: glass.line.map { [$0] } ?? facts.caption,
                            widget: facts.widget, widgetIndex: $widgetIndex,
                            openWidget: { item in openDoor(facts.door(forItem: item.id)) },
                            glyph: { item in
                                LandingGlyph(item: item, color: item.bigColor ?? WeatherAccent.room, room: .lookout)
                            },
                            doors: facts.doors, focus: $focus,
                            openDoor: { door in openDoor(WeatherDoor(rawValue: door.id) ?? .hours) },
                            action: action(facts),
                            backdrop: AnyView(LookoutNightSky(
                                glass: glass, plates: facts.plates(dark: scheme == .dark),
                                fallback: AnyView(LookoutSkyView(kind: snapshot.kind, now: snapshot.now))
                            )),
                            summaryStyle: .fog)
                // Every sky is graded for light ink, so the page wears the dark scheme over it.
                .environment(\.colorScheme, .dark)
                .overlay {
                    if WeatherWords.isWet(snapshot.kind) {
                        LookoutDropHandover()
                    }
                }
                .onAppear {
                    glass.open = {
                        guard !glass.night.points.isEmpty else { return }
                        openDoor(.hours)
                    }
                }
        }
        .modifier(LiveWeatherLife())
        .toolbar(.hidden, for: .navigationBar)
    }

    /// Verb over object (283 v3), from the shared steps: Alert (rain), then Hours and Walk across.
    private func action(_ facts: LookoutRoomContent.Facts) -> LandingFootAction? {
        let steps = facts.steps
        guard !facts.isEmpty else {
            return steps.first.map { step in
                LandingFootAction(word: step.verb, object: step.object, hint: "Gets the forecast") {
                    LookoutActions.allow()
                }
            }
        }
        return LandingFootAction(word: steps[0].verb, object: steps[0].object,
                                 hint: alertOn ? "Turns the rain alert off" : "Tells you before rain",
                                 alternates: [
                                     .init(verb: steps[1].verb, object: steps[1].object) { openDoor(.hours) },
                                     .init(verb: steps[2].verb, object: steps[2].object) {
                                         LookoutActions.walk(facts.snapshot)
                                     },
                                 ]) {
            LookoutActions.toggleAlert { on in
                withTesseraAnimation(Theme.Motion.snappy, reduceMotion: reduceMotion) { alertOn = on }
            }
        }
    }
}

/// The page's sky (256, drawn until the photo plates land): the hour's and the condition's two colours, settling by
/// 520 pt and holding below. It is the page itself, not a panel.
struct LookoutSkyView: View {
    let kind: WeatherKind
    let now: Date
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { proxy in
            let stops = LookoutSky.stops(kind: kind, hour: LookoutSky.hour(now), dark: scheme == .dark)
            let settle = min(1, LookoutSky.settle / max(proxy.size.height, 1))
            LinearGradient(stops: [.init(color: Color(hex: stops.top), location: 0),
                                   .init(color: Color(hex: stops.bottom), location: settle),
                                   .init(color: Color(hex: stops.bottom), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .accessibilityHidden(true)
    }
}

/// The keystone hands the widget its item on arrival (283 v3): while it rains, 26 drops fall from the glass onto
/// the widget, once, about 1.4 s. Reduce Motion: nothing falls. Never takes a touch.
struct LookoutDropHandover: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now
    @State private var done = false

    static let count = 26
    static let length: TimeInterval = 1.4

    var body: some View {
        if !reduceMotion, !done {
            GeometryReader { proxy in
                let scale = max(0.86, min(1.1, proxy.size.height / 874))
                LiveTimeline(minimumInterval: 1 / 60) { context in
                    let elapsed = context.date.timeIntervalSince(start)
                    Canvas { canvas, size in
                        Self.draw(&canvas, width: size.width, scale: scale, elapsed: elapsed)
                    }
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .liveRegion(LiveFeatures.lookoutHandover)
            .task {
                start = .now
                try? await Task.sleep(for: .seconds(Self.length + 0.4))
                done = true
            }
        }
    }

    /// Each drop leaves the glass's lower edge (y about 360) a little after the last, falls with gravity's ease-in
    /// and lands on the widget's top (y about 440), fading as it lands.
    static func draw(_ canvas: inout GraphicsContext, width: CGFloat, scale: CGFloat, elapsed: TimeInterval) {
        let left = (width - 354) / 2 + 12
        for index in 0 ..< count {
            let seed = Double((index * 37) % count) / Double(count)
            let delay = seed * 0.6
            let fall = (elapsed - delay) / 0.8
            guard fall > 0, fall < 1 else { continue }
            let x = left + CGFloat((Double(index) + 0.5) / Double(count)) * 330 + CGFloat(sin(Double(index) * 2.3)) * 4
            let y = (352 + CGFloat(fall * fall) * 96) * scale
            var drop = Path()
            drop.move(to: CGPoint(x: x, y: y))
            drop.addLine(to: CGPoint(x: x - 1.5, y: y + 7))
            canvas.stroke(drop, with: .color(Theme.Colors.Accent.rain.opacity(1 - fall * fall)),
                          style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        }
    }
}

/// A door's page: the title, then plain lines (the room's first cut; sheet 243's day page follows the room).
struct WeatherDoorPage: View {
    let door: WeatherDoor
    @Environment(\.dismiss) private var dismiss
    @State private var detail: LookoutDetail?

    var body: some View {
        let snapshot = LiveWeather.shared.snapshot(now: AppClock.now)
        VStack(alignment: .leading, spacing: 12) {
            Button("Lookout") { dismiss() }
                .font(.custom("Figtree", size: 17, relativeTo: .body))
                .foregroundStyle(Theme.Colors.inkSecondary)
                .frame(minHeight: 44)
                .buttonStyle(.plain)
            Text(door.name)
                .font(.custom("Figtree", size: 34, relativeTo: .largeTitle).weight(.bold))
                .foregroundStyle(WeatherAccent.room)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(lines(snapshot).enumerated()), id: \.offset) { index, line in
                // A row opens what it names: the hour, the day or the air (the same detail as the shell's rows).
                Button {
                    detail = LookoutRoomContent.Facts(snapshot: snapshot).detail(forRow: "\(door.rawValue).\(index)")
                } label: {
                    FitLine(forms: FitLine.cuts(line), size: 17, color: Theme.Colors.ink)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens it")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { ThemedBackground() }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $detail) { LookoutDetailPage(detail: $0) }
    }

    private func lines(_ snapshot: WeatherSnapshot) -> [String] {
        LookoutRoomContent.Facts(snapshot: snapshot).lines(door)
    }
}
