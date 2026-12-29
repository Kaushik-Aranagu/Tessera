import SwiftUI
import TesseraCore
import TesseraTess
import UIKit

/// His own words on their way, when he says a second thing while the first is still being done (Design's ruling "a
/// second ask waits its turn"): from where he said them down to where they wait, and up again when their turn comes.
/// That move is the only sign that he was heard, so the words are one thing all the way and never drawn twice.
@MainActor @Observable
final class AskMove {
    /// Where his words can stand while he says them, with the size they are written in.
    enum Source: CaseIterable {
        /// Tess's layer on Home, while he talks.
        case live
        /// Her surface: what she understood, then what she hears.
        case ghost, heard
        /// A room's own page, while he talks to it.
        case masthead
        /// What he types: on Home, and in her surface.
        case field, draft

        var size: CGFloat {
            switch self {
            case .live: 28
            case .ghost, .heard, .masthead: 21
            case .field, .draft: 18
            }
        }
    }

    struct Start: Equatable {
        let frame: CGRect
        let size: CGFloat
    }

    struct Flight: Equatable {
        enum Way: Equatable {
            /// Down to the small line under the action word.
            case waits
            /// The same with another waiting there already: his words go in behind it.
            case joins
            /// Up to where a room shows what he asked.
            case rises
        }

        let id: UUID
        let way: Way
        /// As they are written at the end of the way.
        let text: String
        let from: Start
        /// The small line; a rise ends at the room's masthead, which the shell knows.
        var to = CGRect.zero
        /// How far into the small line his words stand ("then ").
        var inset: CGFloat = 0
    }

    private(set) var flight: Flight?
    /// The line of his that comes to its place in the conversation, and from where.
    private(set) var landing: (id: UUID, from: Start)?
    /// The next question a room shows comes up from the small line, this far into it.
    @ObservationIgnored var risesNext: CGFloat?

    @ObservationIgnored private var places: [Source: (frame: CGRect, goneAt: Date?)] = [:]

    /// Goes up when Home's Undo is no longer fresh, so the foot is looked at again.
    private(set) var footTurns = 0

    static let seconds = 0.3
    /// A foot that was another word before it became "Stop" is only there after this long; his words wait for it.
    static let footComes = 0.56

    /// The words are on their way from or to here: whoever draws them at that end leaves them out meanwhile.
    var hidesSmallLine: Bool {
        flight?.way == .waits || flight?.way == .rises
    }

    var hidesQuestion: Bool {
        flight?.way == .rises
    }

    func turnFoot() {
        footTurns += 1
    }

    func stands(_ source: Source, at frame: CGRect) {
        places[source] = (frame, nil)
    }

    func left(_ source: Source) {
        places[source]?.goneAt = .now
    }

    /// Where he just said it. Words that have only just gone from the screen still count.
    private var start: Start? {
        for source in Source.allCases {
            guard let place = places[source], !place.frame.isEmpty,
                  place.goneAt.map({ Date.now.timeIntervalSince($0) < 1 }) ?? true else { continue }
            return Start(frame: place.frame, size: source.size)
        }
        return nil
    }

    /// He was heard while something else is being done. `joins`: another waits already. `isReady`: "Stop" is at the
    /// foot already.
    func waits(_ text: String, id: UUID, smallLine: CGRect?, joins: Bool, isReady: Bool) {
        guard !UIAccessibility.isReduceMotionEnabled, let start else { return }
        landing = (id, start)
        if let smallLine {
            flight = Flight(id: id, way: joins ? .joins : .waits, text: AskWords.small([text], limit: 25), from: start,
                            to: smallLine, inset: Self.then)
        }
        end(id, after: isReady || joins ? Self.seconds : Self.footComes)
    }

    /// Its turn has come, in a room: his words go back up.
    func rises(_ text: String, inset: CGFloat, smallLine: CGRect?) {
        guard !UIAccessibility.isReduceMotionEnabled, let smallLine else { return }
        let id = UUID()
        flight = Flight(id: id, way: .rises, text: text, from: Start(frame: smallLine, size: 13), inset: inset)
        end(id, after: Self.seconds)
    }

    private func end(_ id: UUID, after seconds: Double) {
        Task {
            // One frame more, so the last step of the move is drawn.
            try? await Task.sleep(for: .seconds(seconds + 0.02))
            if flight?.id == id {
                flight = nil
            }
            if landing?.id == id {
                landing = nil
            }
        }
    }

    /// How wide "then " is in the small line.
    static var then: CGFloat {
        let font = UIFont(name: "Figtree-Medium", size: 13) ?? .systemFont(ofSize: 13, weight: .medium)
        let scaled = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: font)
        return ("then " as NSString).size(withAttributes: [.font: scaled]).width
    }
}

/// The words between two places. They are laid out as they end, so nothing changes when the real line takes over.
struct AskFlight: View {
    let flight: AskMove.Flight
    /// Where a rise ends: the first line of the room's masthead.
    let question: CGRect

    @State private var there = false

    private var rises: Bool {
        flight.way == .rises
    }

    private var end: CGPoint {
        rises ? question.origin : CGPoint(x: flight.to.minX + flight.inset, y: flight.to.minY)
    }

    private var begin: CGPoint {
        CGPoint(x: flight.from.frame.minX + (rises ? flight.inset : 0), y: flight.from.frame.minY)
    }

    var body: some View {
        Text(flight.text)
            .font(rises ? Theme.voice(size: 15) : .custom("Figtree", size: 13, relativeTo: .caption).weight(.medium))
            .foregroundStyle(Theme.Colors.inkSecondary)
            .lineLimit(1)
            // A long question opens out on its way up, so it never runs under Tess.
            .frame(width: rises ? (there ? question.width : flight.from.frame.width) : nil,
                   height: rises ? question.height : flight.to.height, alignment: .leading)
            .fixedSize(horizontal: !rises, vertical: false)
            .scaleEffect(there ? 1 : flight.from.size / (rises ? 15 : 13), anchor: .topLeading)
            .opacity(there && flight.way == .joins ? 0 : 1)
            .offset(x: there ? end.x : begin.x, y: there ? end.y : begin.y)
            .onAppear {
                withTesseraAnimation(RoomMotion.settle(AskMove.seconds), reduceMotion: false) { there = true }
            }
            .accessibilityHidden(true)
    }
}

/// His line in the conversation, coming from where he said it.
struct AskLanding: ViewModifier {
    /// The size the line is written in.
    let size: CGFloat
    @State private var from: AskMove.Start?
    @State private var home: CGRect?
    @State private var there = false

    init(from: AskMove.Start?, size: CGFloat) {
        self.size = size
        _from = State(initialValue: from)
    }

    func body(content: Content) -> some View {
        let away = there ? nil : from
        content
            .scaleEffect(away.map { $0.size / size } ?? 1, anchor: .topLeading)
            .offset(x: away.map { $0.frame.minX - (home?.minX ?? 0) } ?? 0,
                    y: away.map { $0.frame.minY - (home?.minY ?? 0) } ?? 0)
            .opacity(away != nil && home == nil ? 0 : 1)
            // Measured on a still background, so the move never moves its own mark.
            .background {
                Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    guard home == nil else { return }
                    home = frame
                    guard from != nil else { return }
                    Task { @MainActor in
                        withTesseraAnimation(RoomMotion.settle(AskMove.seconds), reduceMotion: false) { there = true }
                    }
                }
            }
    }
}

/// Says where his words stand while he says them.
private struct AskSource: ViewModifier {
    let source: AskMove.Source
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                model.askMove.stands(source, at: $0)
            }
            .onDisappear { model.askMove.left(source) }
    }
}

extension View {
    func saysAsk(_ source: AskMove.Source) -> some View {
        modifier(AskSource(source: source))
    }
}

/// Over the whole shell: his words between her surface, the foot and a room's masthead.
struct AskFlights: View {
    let move: AskMove
    /// Tess's layer is open on Home: there his line comes to its place in the conversation instead.
    let isInLayer: Bool
    @ScaledMetric(relativeTo: .body) private var hisLine: CGFloat = 20

    var body: some View {
        if let flight = move.flight, !isInLayer {
            GeometryReader { proxy in
                let place = RoomMasthead.place
                let scale = max(0.86, min(1.1, proxy.size.height / 874))
                AskFlight(flight: flight, question: CGRect(x: place.minX + (proxy.size.width - 402) / 2,
                                                           y: place.minY * scale, width: place.width, height: hisLine))
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .id(flight.id)
            .transition(.identity)
        }
    }
}

/// The move over the shell, and the word of it for the places at either end.
struct AskFlying: ViewModifier {
    let move: AskMove
    let isInLayer: Bool
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        let undoEnds = model.freshUndoEnds()
        content
            .overlay { AskFlights(move: move, isInLayer: isInLayer) }
            .task(id: undoEnds) {
                guard let undoEnds else { return }
                try? await Task.sleep(for: .seconds(undoEnds.timeIntervalSinceNow + 0.1))
                guard !Task.isCancelled else { return }
                move.turnFoot()
            }
            .environment(\.askMove, move)
    }
}

extension EnvironmentValues {
    /// His words on their way, for the places that wait for them; nil outside the shell.
    @Entry var askMove: AskMove?
}
