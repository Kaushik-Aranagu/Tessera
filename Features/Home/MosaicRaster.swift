import CoreGraphics
import Foundation
import os

/// The mosaic's tiles as one picture. Eleven thousand separate fills a frame cost more to hand over than to draw, so
/// the tiles are written straight into pixels here and the canvas draws a single image. An edge that falls between two
/// pixels covers its share of each, as a filled rectangle's does.
@MainActor
final class MosaicRaster {
    /// The picture's frame in points, on whole pixels.
    private(set) var frame = CGRect.zero
    private var width = 0
    private var height = 0
    private var scale: CGFloat = 1
    private var pixels: UnsafeMutablePointer<UInt32>?
    private let pool = MosaicPixelPool()
    /// Each column's and row's share of the tile being drawn, 0 to 256.
    private var across = [UInt32](repeating: 0, count: 64)

    /// A clear picture covering `rect`, at `scale` pixels a point.
    func begin(_ rect: CGRect, scale: CGFloat) {
        self.scale = scale
        let left = (rect.minX * scale).rounded(.down), top = (rect.minY * scale).rounded(.down)
        width = max(Int((rect.maxX * scale).rounded(.up) - left), 1)
        height = max(Int((rect.maxY * scale).rounded(.up) - top), 1)
        frame = CGRect(x: left / scale, y: top / scale, width: CGFloat(width) / scale, height: CGFloat(height) / scale)
        if let pixels {
            pool.give(pixels)
        }
        pixels = pool.take(count: width * height)
    }

    /// One solid tile, over whatever is under it.
    func fill(_ rect: CGRect, _ colour: MosaicTriple) {
        guard let pixels else { return }
        let left = max((rect.minX - frame.minX) * scale, 0), right = min(
            (rect.maxX - frame.minX) * scale,
            CGFloat(width)
        )
        let top = max((rect.minY - frame.minY) * scale, 0), bottom = min(
            (rect.maxY - frame.minY) * scale,
            CGFloat(height)
        )
        guard right > left, bottom > top else { return }
        let firstX = Int(left), lastX = min(Int(right.rounded(.up)), width)
        let firstY = Int(top), lastY = min(Int(bottom.rounded(.up)), height)
        let count = lastX - firstX
        if across.count < count {
            across = [UInt32](repeating: 0, count: count)
        }
        for index in 0 ..< count {
            across[index] = Self.share(of: firstX + index, from: left, to: right)
        }
        let red = Self.byte(colour.red), green = Self.byte(colour.green), blue = Self.byte(colour.blue)
        let solid = Self.pixel(red, green, blue, 255)
        across.withUnsafeBufferPointer { across in
            for y in firstY ..< lastY {
                let down = Self.share(of: y, from: top, to: bottom)
                let row = pixels + y * width + firstX
                for index in 0 ..< count {
                    let cover = across[index] * down
                    if cover == 65536 {
                        row[index] = solid
                    } else if cover > 0 {
                        row[index] = Self.over(row[index], red, green, blue, cover)
                    }
                }
            }
        }
    }

    /// The finished picture. Its pixels come back to be drawn on again once nothing shows it.
    func finish() -> CGImage? {
        guard let pixels else { return nil }
        self.pixels = nil
        let pool = pool
        let bytes = width * height * 4
        let info = Unmanaged.passRetained(MosaicPixelLoan(pool: pool, pixels: pixels)).toOpaque()
        guard let provider = CGDataProvider(
            dataInfo: info,
            data: pixels,
            size: bytes,
            releaseData: { @Sendable info, _, _ in
                // The renderer lets a picture go from its own thread.
                guard let info else { return }
                let loan = Unmanaged<MosaicPixelLoan>.fromOpaque(info).takeRetainedValue()
                loan.pool.give(loan.pixels)
            }
        ) else {
            Unmanaged<MosaicPixelLoan>.fromOpaque(info).release()
            pool.give(pixels)
            return nil
        }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: Self.space, bitmapInfo: Self.layout, provider: provider, decode: nil,
                       shouldInterpolate: false, intent: .defaultIntent)
    }

    // MARK: Pixels

    private static let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private static let layout = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
        | CGBitmapInfo.byteOrder32Little.rawValue)

    /// How much of pixel `index` lies between `from` and `to`, in 256ths.
    private static func share(of index: Int, from: CGFloat, to: CGFloat) -> UInt32 {
        let covered = min(CGFloat(index + 1), to) - max(CGFloat(index), from)
        return UInt32((min(max(covered, 0), 1) * 256).rounded())
    }

    private static func byte(_ value: Double) -> UInt32 {
        UInt32((min(max(value, 0), 1) * 255).rounded())
    }

    private static func pixel(_ red: UInt32, _ green: UInt32, _ blue: UInt32, _ alpha: UInt32) -> UInt32 {
        alpha << 24 | red << 16 | green << 8 | blue
    }

    /// The colour at `cover` (65536 is all of it) over a premultiplied pixel.
    private static func over(_ under: UInt32, _ red: UInt32, _ green: UInt32, _ blue: UInt32,
                             _ cover: UInt32) -> UInt32
    {
        let rest = 65536 - cover
        func mix(_ value: UInt32, _ shift: UInt32) -> UInt32 {
            (value * cover + (under >> shift & 0xFF) * rest + 32768) >> 16
        }
        return pixel(mix(red, 16), mix(green, 8), mix(blue, 0), mix(255, 24))
    }
}

/// Pixels lent to a picture on screen.
private final class MosaicPixelLoan: @unchecked Sendable {
    let pool: MosaicPixelPool
    let pixels: UnsafeMutablePointer<UInt32>

    init(pool: MosaicPixelPool, pixels: UnsafeMutablePointer<UInt32>) {
        self.pool = pool
        self.pixels = pixels
    }
}

/// The few buffers the pictures take turns in, so a frame never waits for fresh memory. A picture may be let go from
/// any thread.
private final class MosaicPixelPool: Sendable {
    private struct Spare: @unchecked Sendable {
        var count = 0
        var free: [UnsafeMutablePointer<UInt32>] = []
        /// Every buffer of the size in use, so one of an older size is freed instead of kept.
        var known: Set<UnsafeMutablePointer<UInt32>> = []
    }

    private let spare = OSAllocatedUnfairLock(initialState: Spare())

    /// A clear buffer of `count` pixels.
    func take(count: Int) -> UnsafeMutablePointer<UInt32> {
        let kept = spare.withLockUnchecked { spare -> UnsafeMutablePointer<UInt32>? in
            if spare.count != count {
                spare.free.forEach { $0.deallocate() }
                spare = Spare(count: count)
            }
            return spare.free.popLast()
        }
        let pixels = kept ?? .allocate(capacity: count)
        pixels.update(repeating: 0, count: count)
        if kept == nil {
            spare.withLockUnchecked { spare in
                if spare.count == count {
                    spare.known.insert(pixels)
                }
            }
        }
        return pixels
    }

    func give(_ pixels: UnsafeMutablePointer<UInt32>) {
        spare.withLockUnchecked { spare in
            guard spare.known.contains(pixels) else {
                pixels.deallocate()
                return
            }
            if spare.free.count < 2 {
                spare.free.append(pixels)
            } else {
                spare.known.remove(pixels)
                pixels.deallocate()
            }
        }
    }

    deinit {
        spare.withLockUnchecked { spare in spare.free.forEach { $0.deallocate() } }
    }
}
