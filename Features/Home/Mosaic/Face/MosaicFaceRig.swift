import Foundation
import TesseraCore

/// What the layer needs of a face for one retarget: the art for the current face and its neighbours, the tint every
/// face tile goes through (the colour rule and the look), the baked colour of a tile, the live light that redraws only
/// what changed since the bake (a ticking numeral, a scene's one slow life), and the 1:1 slide under the finger.
@MainActor
struct MosaicFaceRig {
    let art: MosaicFaceArt?
    private let drag: MosaicFaceDrag?
    private let ground: MosaicTriple
    private let dark: Bool
    private let calm: Bool
    private let bake: Date

    struct Setup {
        var face: MosaicFace?
        var neighbours: (previous: MosaicFace?, next: MosaicFace?)
        var model: MosaicFaceModel?
        var palette: MosaicFacePalette
        var columns: Int
        var ground: MosaicTriple
        var dark: Bool
        /// Reduce Motion or Low Power: faces hold still (numerals still tick).
        var calm: Bool
        var bake: Date
    }

    init(_ setup: Setup) {
        let palette = setup.palette
        let bake = setup.bake
        func makeArt(_ face: MosaicFace, columns: Int) -> MosaicFaceArt {
            MosaicFaceArt(face: face, columns: columns, rows: MosaicFaceArt.rowsDefault, palette: palette, now: bake,
                          evening: face.kind == .evening ? setup.model?.evening.art ?? face.evening.map(EveningArt.init)
                              : nil)
        }
        let current = setup.face.map { makeArt($0, columns: setup.columns) }
        art = current
        drag = setup.model?.drag
        ground = setup.ground
        dark = setup.dark
        calm = setup.calm
        self.bake = bake
        if let drag = setup.model?.drag {
            drag.arts = .init(previous: setup.neighbours.previous.map { makeArt($0, columns: $0.width) },
                              current: current, next: setup.neighbours.next.map { makeArt($0, columns: $0.width) })
            drag.width = setup.columns
        }
    }

    /// The colour rule and the look's tint, for every face tile.
    func tint(_ colour: MosaicTriple) -> MosaicTriple {
        MosaicSceneArt.tinted(MosaicSceneArt.safe(colour), ground: ground, dark: dark)
    }

    /// The baked colour of a window tile, nil with no face.
    func colour(column: Int, row: Int) -> MosaicTriple? {
        if let evening = art?.evening {
            // The evening's colors are clear of Ember already, and it runs on past the window.
            return look(evening.bake(column: column, row: row))
        }
        return art.map { art in
            tint(art.colour(column: min(column, art.columns - 1), row: min(row, art.rows - 1), animation: 0,
                            now: bake))
        }
    }

    /// The evening is drawn in the board's own colors in every look (most of it is night already, and a tint dulls its
    /// lights): untinted, with the light grade taken back out.
    private func look(_ colour: MosaicTriple) -> MosaicTriple {
        MosaicColour.lightUngrade(colour, ground: ground)
    }

    /// Whether the picture runs on past its window instead of being mirrored there.
    var continues: Bool {
        art?.evening != nil
    }

    /// The evening moves as a whole, so every tile is drawn live, but only once its changeover has reached it.
    private func eveningLight(_ evening: EveningArt) -> MosaicMoodField.Overlay {
        let calm = calm
        return { column, row, time, colour in
            let still = look(evening.bake(column: column, row: row))
            guard abs(colour.red - still.red) + abs(colour.green - still.green) + abs(colour.blue - still.blue) < 0.006
            else { return colour }
            return look(evening.colour(column: column, row: row, time: calm ? 0 : time))
        }
    }

    /// The live light: a tile that differs from its bake is drawn as it is now.
    var light: MosaicMoodField.Overlay? {
        guard let art else { return nil }
        if let evening = art.evening {
            return eveningLight(evening)
        }
        let frame = FaceFrame()
        let calm = calm, bake = bake
        let stills = FaceStills(columns: art.columns, rows: art.rows)
        return { column, row, time, colour in
            let now = frame.now(at: time)
            let still = stills.colour(column: column, row: row) {
                tint(art.colour(column: column, row: row, animation: 0, now: bake))
            }
            let live = tint(art.colour(column: column, row: row, animation: calm ? 0 : time, now: now))
            guard live.red != still.red || live.green != still.green || live.blue != still.blue else {
                return colour
            }
            return live
        }
    }

    /// The engine's overlay: `inner` (a face's or a mood's light) with the slide over it while a finger is down.
    func overlay(_ inner: MosaicMoodField.Overlay?, mapped: @escaping (Int, Int) -> (Int, Int))
        -> (Int, Int, TimeInterval, MosaicTriple) -> MosaicTriple
    {
        let frame = FaceFrame()
        let drag = drag
        return { column, row, time, colour in
            let place = mapped(column, row)
            let base = inner?(place.0, place.1, time, colour) ?? colour
            guard let drag, drag.isActive,
                  let slid = slid(drag, column: place.0, row: place.1, time: time, now: frame.now(at: time))
            else { return base }
            return slid
        }
    }

    /// A tile while the faces slide (1:1, nothing over them): the current face moved by the travel and its neighbour
    /// following it, both live.
    private func slid(_ drag: MosaicFaceDrag, column: Int, row: Int, time: TimeInterval, now: Date) -> MosaicTriple? {
        let shift = Int(drag.shift().rounded())
        guard shift != 0, let current = drag.arts.current else { return nil }
        let x = column - shift
        func colour(_ art: MosaicFaceArt, _ own: Int) -> MosaicTriple {
            if let evening = art.evening {
                return look(evening.colour(column: own, row: row, time: calm ? 0 : time))
            }
            let row = MosaicRim.mirror(row, count: art.rows)
            return tint(art.colour(column: own, row: min(row, art.rows - 1), animation: calm ? 0 : time, now: now))
        }
        if (0 ..< current.columns).contains(x) {
            return colour(current, x)
        }
        if shift < 0, x < 0, current.evening != nil {
            // The evening leaves with the edge it runs on past.
            return colour(current, x)
        }
        if shift < 0, let next = drag.arts.next {
            let own = x - current.columns
            return (0 ..< next.columns).contains(own) ? colour(next, own) : ground
        }
        if shift > 0, let previous = drag.arts.previous {
            let own = x + previous.columns
            return (0 ..< previous.columns).contains(own) ? colour(previous, own) : ground
        }
        return ground
    }

    // MARK: Arrival

    enum Arrival: Equatable {
        /// Already there (the finger slid it, or a quiet change): settle with no changeover.
        case settle
        case morph(MosaicChangeoverKind, total: TimeInterval?)
    }

    /// How a new face comes in: slid by the finger, one of the sheet 200 changeovers, the page's wipe in the swipe's
    /// direction, or a plain swap.
    static func arrival(_ transition: MosaicFaceTransition) -> Arrival {
        switch transition {
        case .slid, .none: .settle
        case let .changeover(index):
            .morph(MosaicTurnPolicy.changeovers[index % MosaicTurnPolicy.changeovers.count], total: nil)
        case let .wipe(reverse): .morph(.wipeColumns(reverse: reverse), total: MosaicPage.wipeSeconds)
        case .plain: .morph(.standard(.wave), total: nil)
        }
    }
}

extension MosaicColour {
    /// Home 236 v2.7: on LIGHT pages only, each tile colour has its saturation x1.55 around its mean, then its
    /// brightness
    /// x1.08 with a 5% lift toward white. Dark pages are not graded.
    static let lightSaturation = 1.55
    static let lightBrightness = 1.08
    static let lightLift = 0.05

    static func isLightPage(_ ground: MosaicTriple) -> Bool {
        0.2126 * ground.red + 0.7152 * ground.green + 0.0722 * ground.blue > 0.5
    }

    static func graded(_ colour: MosaicTriple) -> MosaicTriple {
        let mean = (colour.red + colour.green + colour.blue) / 3
        func grade(_ value: Double) -> Double {
            let saturated = min(max(mean + (value - mean) * lightSaturation, 0), 1)
            let bright = min(saturated * lightBrightness, 1)
            return bright + (1 - bright) * lightLift
        }
        return (grade(colour.red), grade(colour.green), grade(colour.blue))
    }

    /// What to hand the grade so that it gives `colour`: for a picture made in its final colors already.
    static func ungraded(_ colour: MosaicTriple) -> MosaicTriple {
        func ease(_ value: Double) -> Double {
            max((value - lightLift) / (1 - lightLift), 0) / lightBrightness
        }
        let eased = (red: ease(colour.red), green: ease(colour.green), blue: ease(colour.blue))
        let mean = (eased.red + eased.green + eased.blue) / 3
        return (mean + (eased.red - mean) / lightSaturation, mean + (eased.green - mean) / lightSaturation,
                mean + (eased.blue - mean) / lightSaturation)
    }

    static func lightUngrade(_ colour: MosaicTriple, ground: MosaicTriple) -> MosaicTriple {
        isLightPage(ground) ? ungraded(colour) : colour
    }

    static func lightGrade(_ colour: MosaicTriple, ground: MosaicTriple) -> MosaicTriple {
        isLightPage(ground) ? graded(colour) : colour
    }
}

extension MosaicScreenEngine {
    /// The tile's side: 3.6 pt of the 4 pt cell on a light page, 3.2 pt on a dark one.
    var tileSide: CGFloat {
        // The evening's sky needs the room on a dark page too.
        dark && !continues ? MosaicScreenGrid.side : MosaicScreenGrid.lightSide
    }
}

/// A face's baked tiles, each worked out once: they are what every later frame is compared with.
@MainActor
private final class FaceStills {
    private let columns: Int
    private let rows: Int
    private var kept: [MosaicTriple?]

    init(columns: Int, rows: Int) {
        self.columns = max(columns, 0)
        self.rows = max(rows, 0)
        kept = Array(repeating: nil, count: self.columns * self.rows)
    }

    func colour(column: Int, row: Int, make: () -> MosaicTriple) -> MosaicTriple {
        guard (0 ..< columns).contains(column), (0 ..< rows).contains(row) else { return make() }
        let index = column * rows + row
        if let colour = kept[index] {
            return colour
        }
        let colour = make()
        kept[index] = colour
        return colour
    }
}
