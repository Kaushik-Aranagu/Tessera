import SwiftUI
import TesseraCore

/// The scroll offset, in an object so only the views that read `value` redraw when it changes.
@MainActor
@Observable
final class HomeScrollOffset {
    var value: CGFloat = 0
}

/// A's layer with the shields moved by the scroll: the words move with the page, so their rectangles do too. Reading
/// the offset here keeps the page itself from redrawing on every scroll frame.
struct HomeLayerHost: View {
    let scroll: HomeScrollOffset
    let scrollMinY: CGFloat
    let facts: MosaicFacts
    @Binding var scene: MosaicScene
    let controller: MosaicScreenController
    let coreTop: CGFloat
    let shield: [CGRect]
    let mood: MosaicMood
    let moment: MosaicMomentEvent?
    @Binding var caption: String
    var page: MosaicPage = .mood
    var pageDirection = 1
    var signSpec: MosaicSignSpec?
    var scenery: MosaicScenery?
    var dusk = false
    var faceModel: MosaicFaceModel?

    var body: some View {
        MosaicHomeLayer(
            facts: facts,
            scene: $scene,
            controller: controller,
            coreTop: coreTop,
            // Content origin is the scroll view's top less its offset.
            shield: shield.map { $0.offsetBy(dx: 0, dy: scrollMinY - scroll.value) },
            mood: mood,
            moment: moment,
            caption: $caption,
            page: page,
            pageDirection: pageDirection,
            signSpec: signSpec,
            scenery: scenery,
            dusk: dusk,
            faceModel: faceModel
        )
    }
}

/// Bridge's places from sheet 283 v4 (`LandingPlace`), as frames.
enum BridgePlace {
    /// The shell root's coordinate space, which the mosaic's shields and core read their points in.
    static let space = "homeMosaicPage"
    static let board = LandingPlace.Masthead.departureBoard
    static let settings = LandingPlace.Masthead.settingsWord
    static let keystone = LandingPlace.keystone.frame
    static let widget = LandingPlace.widget.frame
    static let doors = LandingPlace.doors.frame
    /// The 160 pt mosaic core centred in the 182 pt keystone band.
    static let coreTop = keystone.minY + (keystone.height - HomeMosaic.moodsMosaicSize.height) / 2
}

extension EnvironmentValues {
    /// The mosaic keeps its last picture: a room is opening over it, and the opening needs the main thread. Its clock
    /// goes on from the time it is then, so it comes back on the right hour.
    @Entry var mosaicHolds = false
}
