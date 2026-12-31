import SwiftUI

/// What is left to draw after a step, which sets the clock's pace.
enum KeystoneMotion: Equatable {
    /// Nothing moves: the clock stops and the drawing costs nothing.
    case still
    /// Only motion with no cause (grass, rain): 30 frames a second.
    case ambient
    /// A finger is down or something is settling: the display's own rate.
    case moving
}

/// What a piece draws with: the look's own colors, for this scheme.
struct KeystoneLook {
    var dark: Bool
    var accent: Color
    var ink = Theme.Colors.ink
    var inkSecondary = Theme.Colors.inkSecondary
    /// The page itself, for a piece that melts into it.
    var paper = Theme.Colors.paper
    /// How much larger than drawn its small words are (his text size, held to what the slot takes).
    var words: CGFloat = 1
    /// How far past the slot, on each side, the drawing is seen.
    var reach: CGFloat = 24
    /// The room's light (sheet 443); nil where the look keeps its own colors.
    var room: RoomLight.Half?
    /// False where the screen around it writes the numbers and names itself.
    var hasWords = true

    /// One of the room's four stronger colors, for a shape, never for small words; `own` where there is no room's
    /// light.
    func picture(_ index: Int, else own: Color) -> Color {
        room.map { Color(hex: $0.picture[index]) } ?? own
    }

    /// The room's second color, for a word that asks for him; `own` where there is no room's light.
    func second(else own: Color) -> Color {
        room.map { Color(hex: $0.second) } ?? own
    }
}

/// The contract every room's centerpiece keeps (docs/design/centerpieces/README.md, sheet 407). A piece is a class
/// its room's driver owns, so a new load of the room's facts never restarts it. It holds plain numbers, moves them in
/// `step` and draws them in one pass. All points are in the slot (354 x 182), whatever it draws past the edges.
///
/// The piece never loads or saves anything while it moves: `KeystoneStage` runs it, and what he changed is handed
/// back once it has come to rest.
@MainActor
protocol KeystonePiece: AnyObject {
    /// Set by the stage. Call it whenever something outside `down`, `move` and `up` starts the piece moving.
    var wake: (@MainActor () -> Void)? { get set }
    /// The one line under the piece; nil keeps the room's own hint. Observable.
    var line: String? { get }
    /// One light tick per step, one medium one per finish. Observable.
    var cue: HapticCue { get }

    /// The room has just come in.
    func arrive()
    /// Moves everything on. `calm` (Reduce Motion) sends every value straight to its end and has no ambient motion.
    func step(_ seconds: Double, calm: Bool) -> KeystoneMotion
    func draw(_ context: inout GraphicsContext, look: KeystoneLook)

    func down(_ point: CGPoint)
    func move(_ point: CGPoint, at time: TimeInterval)
    /// The finger left. `tapped` when it never went anywhere.
    func up(tapped: Bool)
    /// Which of the gestures its hint teaches a finished touch was (sheet 415); nil for none. Asked after `up`.
    func taught(_ travel: CGSize, seconds: Double) -> HintGesture?
    /// A thing below was touched or opened, by its id; nil when none is.
    func point(_ id: String?)
    /// The foot's own action ran.
    func act()
    /// Puts away anything not yet saved (he is leaving, or about to start). Called with nothing to save too.
    func flush()
}

extension KeystonePiece {
    func taught(_: CGSize, seconds _: Double) -> HintGesture? {
        nil
    }

    func point(_: String?) {}
    func act() {}
    func flush() {}
}

/// The room's caption, spoken by its centerpiece: read in the caption's own place, so a word that changes under his
/// finger draws one line again and nothing else.
struct KeystoneCaption<Fallback: View>: View {
    @ViewBuilder let line: (String?) -> Fallback

    @Environment(\.keystoneLine) private var spoken

    var body: some View {
        line(spoken?())
    }
}

extension EnvironmentValues {
    /// The line the room's centerpiece says now; nil when the room has none or it is quiet.
    @Entry var keystoneLine: (@MainActor () -> String?)?
    /// Turns the room's centerpiece to the thing of a row he slid to, by the row's id.
    @Entry var pointKeystone: @MainActor (String) -> Void = { _ in }
}
