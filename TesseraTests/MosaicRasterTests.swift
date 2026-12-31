import CoreGraphics
@testable import Tessera
import Testing

/// The mosaic's tiles are written into one picture; it has to be the picture the separate fills drew.
@MainActor
struct MosaicRasterTests {
    private struct Tile {
        let rect: CGRect
        let colour: MosaicTriple
    }

    private static let size = CGSize(width: 120, height: 80)

    /// Tiles at rest, grown by the wave until light ones touch, squashed by a flip, leaning, and off the edge.
    private static let tiles: [Tile] = {
        let grid = MosaicScreenGrid(size: size, coreTop: 0)
        var tiles: [Tile] = []
        for column in 0 ..< grid.columns {
            for row in 0 ..< grid.rows {
                let index = grid.index(column: column, row: row)
                func unit(_ salt: Int) -> Double {
                    MosaicColour.unit(index, salt: salt)
                }
                let moves = column > grid.columns / 2
                let tile = MosaicScreenTile(colour: (unit(1), unit(2), unit(3)), scale: 1 + 0.72 * unit(4),
                                            scaleY: moves ? max(unit(5), 0.08) : 1,
                                            offset: moves ? CGPoint(x: unit(6) * 60 - 30, y: unit(7) * 60 - 30) : .zero,
                                            ghost: nil)
                tiles.append(Tile(rect: tile.frame(in: grid.rect(column: column, row: row, side: 3.6)),
                                  colour: tile.colour))
            }
        }
        return tiles
    }()

    private func bytes(scale: CGFloat, draw: (CGContext) -> Void) throws -> [UInt8] {
        let width = Int(Self.size.width * scale), height = Int(Self.size.height * scale)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            let context = try #require(CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ))
            draw(context)
        }
        return bytes
    }

    @Test(arguments: [2, 3] as [CGFloat])
    func onePictureIsWhatTheSeparateFillsDrew(scale: CGFloat) throws {
        let height = Self.size.height * scale
        let fills = try bytes(scale: scale) { context in
            context.translateBy(x: 0, y: height)
            context.scaleBy(x: scale, y: -scale)
            for tile in Self.tiles {
                context.setFillColor(red: tile.colour.red, green: tile.colour.green, blue: tile.colour.blue, alpha: 1)
                context.fill(tile.rect)
            }
        }
        let raster = MosaicRaster()
        raster.begin(CGRect(origin: .zero, size: Self.size), scale: scale)
        for tile in Self.tiles {
            raster.fill(tile.rect, tile.colour)
        }
        let picture = try #require(raster.finish())
        let one = try bytes(scale: scale) { context in
            context.draw(picture, in: CGRect(x: 0, y: 0, width: Self.size.width * scale, height: height))
        }
        let apart = zip(fills, one).map { abs(Int($0) - Int($1)) }
        // A step or two of rounding a channel, never a difference anyone could see.
        #expect(apart.max() ?? 255 <= 6)
        #expect(Double(apart.reduce(0, +)) / Double(apart.count) < 0.5)
    }

    @Test func aPictureStillOnScreenKeepsItsPixels() throws {
        let raster = MosaicRaster()
        let whole = CGRect(x: 0, y: 0, width: 8, height: 8)
        func picture(_ colour: MosaicTriple) throws -> CGImage {
            raster.begin(whole, scale: 1)
            raster.fill(whole, colour)
            return try #require(raster.finish())
        }
        let first = try picture((1, 0, 0))
        let later = try (0 ..< 4).map { _ in try picture((0, 0, 1)) }
        let data = try #require(first.dataProvider?.data)
        let pixel = try #require(CFDataGetBytePtr(data))
        #expect(pixel[2] == 255 && pixel[0] == 0)
        #expect(later.count == 4)
    }
}
