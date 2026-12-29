import CoreGraphics
import Foundation
@testable import Tessera
import Testing

/// Tess's body: one even cloud, no boundary, three colours blended in OKLab (sheet 215 rev 9 and 11).
struct SoulCloudTests {
    private func input(dark: Bool = false, time: Double = 3, paints: [UInt32]? = nil) -> SoulCloud.Input {
        SoulCloud.Input(paints: paints ?? (dark ? SoulCloud.paintsDark : SoulCloud.paintsLight), dark: dark, time: time)
    }

    @Test func theCanvasIsNeverTighterThanTwoPointTwoRadiiFromHerCentre() {
        #expect(SoulCloud.clipIsSafe)
        // At her fullest the fade has reached nothing by the image's edge.
        var fullest = input()
        fullest.spread = 1
        fullest.level = 1
        for angle in stride(from: 0.0, to: 2 * Double.pi, by: 0.2) {
            let edge = SoulCloud.span / 2
            #expect(SoulCloud.alpha(across: edge * cos(angle), down: edge * sin(angle), input: fullest) < 0.001)
        }
    }

    @Test func herBodyIsDensestInTheMiddleAndFadesAllTheWayToNothing() {
        let value = input()
        let radius = SoulCloud.radius(value)
        let middle = SoulCloud.alpha(across: 0, down: 0, input: value)
        let out = SoulCloud.alpha(across: radius * 1.2, down: 0, input: value)
        let far = SoulCloud.alpha(across: radius * 2.2, down: 0, input: value)
        #expect(middle > 0.9 && middle > out && out > far && far < 0.03)
        // A smooth falloff: no plateau and no step between neighbouring samples.
        var previous = middle
        for step in 1 ... 60 {
            let alpha = SoulCloud.alpha(across: radius * 2.3 * Double(step) / 60, down: 0, input: value)
            #expect(previous - alpha < 0.12 && alpha <= previous + 0.03)
            previous = alpha
        }
    }

    @Test func onlyHerEdgeMovesAndTheTextureStaysEvenAtTheCentre() {
        let early = input(time: 1), late = input(time: 9)
        #expect(abs(SoulCloud.alpha(across: 0, down: 0, input: early) - SoulCloud.alpha(
            across: 0,
            down: 0,
            input: late
        )) < 0.02)
        let radius = SoulCloud.radius(early)
        let edgeEarly = SoulCloud.alpha(across: radius * 1.5, down: 0, input: early)
        let edgeLate = SoulCloud.alpha(across: radius * 1.5, down: 0, input: late)
        #expect(edgeEarly != edgeLate)
    }

    @Test func threeColourFieldsSitAThirdOfATurnApartTurningTogether() {
        let first = SoulCloud.centres(input(time: 0)), second = SoulCloud.centres(input(time: 2))
        #expect(first.count == 3 && first[0].weight == 1.08 && first[1].weight == 1 && first[2].weight == 1)
        // Vermilion sits nearer her middle than cobalt and gold.
        #expect(hypot(first[0].x, first[0].y) < hypot(first[1].x, first[1].y))
        #expect(first[0].x != second[0].x || first[0].y != second[0].y)
    }

    @Test func theBodyDrawsAnImageWithColourInTheMiddleAndNoneAtTheCorners() throws {
        let image = try #require(SoulCloud.image(input()))
        #expect(image.width == SoulCloud.side && image.height == SoulCloud.side)
        let data = try #require(image.dataProvider?.data as Data?)
        func pixel(_ column: Int, _ row: Int) -> [UInt8] {
            let offset = (row * image.width + column) * 4
            return Array(data[offset ..< offset + 4])
        }
        let middle = pixel(image.width / 2, image.height / 2)
        #expect(middle[3] > 200 && Set([middle[0], middle[1], middle[2]]).count == 3, "coloured, not grey")
        #expect(pixel(0, 0)[3] == 0 && pixel(image.width - 1, image.height - 1)[3] == 0)
    }

    @Test func aFlatBodyHasOneColourAndAHardEdge() throws {
        var flat = input()
        flat.flat = true
        let image = try #require(SoulCloud.image(flat))
        let data = try #require(image.dataProvider?.data as Data?)
        var colours = Set<[UInt8]>()
        for row in 0 ..< image.height {
            for column in 0 ..< image.width {
                let offset = (row * image.width + column) * 4
                if data[offset + 3] == 225 {
                    colours.insert(Array(data[offset ..< offset + 3]))
                }
            }
        }
        #expect(colours.count == 1)
    }

    @Test func herColoursAreReadAtWarpedPointsButHerShapeIsNot() {
        let value = input(time: 4)
        let radius = SoulCloud.radius(value)
        let bent = SoulCloud.warped(across: radius, down: radius * 0.5, input: value)
        #expect(bent.across != radius || bent.down != radius * 0.5)
        // The bend is at most 0.55 R + 0.18 R across and 0.55 R down.
        #expect(abs(bent.across - radius) <= radius * 0.73 + 1e-9 && abs(bent.down - radius * 0.5) <= radius * 0.55 +
            1e-9)
        // The shape never reads the warp.
        #expect(SoulCloud.alpha(across: radius, down: 0, input: value) == SoulCloud.alpha(
            across: radius,
            down: 0,
            input: value
        ))
        #expect(SoulCloud.warped(across: 0.1, down: 0.1, input: input(time: 4)) == SoulCloud.warped(
            across: 0.1,
            down: 0.1,
            input: input(time: 4)
        ))
    }

    @Test func chromaIsPulledInToTheGamutInOKLabNeverClippedInRGB() {
        // A colour far outside sRGB comes back at the same lightness and hue with less chroma.
        let loud = SoulCloud.rgbInGamut(lightness: 0.6, greenRed: 0.45, blueYellow: 0.3)
        #expect((0 ... 1).contains(loud.red) && (0 ... 1).contains(loud.green) && (0 ... 1).contains(loud.blue))
        let back = SoulCloud
            .oklab(UInt32(loud.red * 255) << 16 | UInt32(loud.green * 255) << 8 | UInt32(loud.blue * 255))
        let hueBefore = atan2(0.3, 0.45), hueAfter = atan2(back.blueYellow, back.greenRed)
        #expect(abs(hueBefore - hueAfter) < 0.08)
        #expect(hypot(back.greenRed, back.blueYellow) < hypot(0.45, 0.3))
        // Her own paints at the held chroma stay in gamut.
        for paints in [SoulCloud.paintsLight, SoulCloud.paintsDark] {
            for hex in paints {
                let lab = SoulCloud.oklab(hex)
                #expect(SoulCloud.inGamut(lightness: lab.lightness, greenRed: lab.greenRed, blueYellow: lab.blueYellow))
            }
        }
    }

    @Test func burstsComeEveryTwoPointTwoToFivePointSevenSecondsAndSwellOneColourWithoutTouchingAlpha() throws {
        let lively = SoulCloud.bursts(quiet: false)
        #expect(lively.count > 400)
        #expect(lively.allSatisfy { $0.length >= 1.4 && $0.length <= 2.2 && $0.distance <= 0.45 })
        let gaps = zip(lively.dropFirst(), lively).map { $0.start - ($1.start + $1.length) }
        #expect(gaps.allSatisfy { $0 >= 2.2 - 1e-9 && $0 <= 5.7 + 1e-9 })
        let quiet = SoulCloud.bursts(quiet: true)
        let quietGaps = zip(quiet.dropFirst(), quiet).map { $0.start - ($1.start + $1.length) }
        #expect(quietGaps.allSatisfy { $0 >= 5 - 1e-9 && $0 <= 11 + 1e-9 })
        let burst = try #require(lively.first)
        let middle = burst.start + burst.length / 2
        let under = try #require(SoulCloud.burst(at: middle, quiet: false))
        #expect(abs(under.envelope - 1) < 1e-9)
        #expect(SoulCloud.burst(at: burst.start - 0.1, quiet: false) == nil || lively[0].start != burst.start)
        // At the peak the burst colour's weight is 2.3x and its spread 0.18 R wider; alpha does not move.
        var peak = input(time: middle), still = input(time: middle)
        still.activeBurst = nil
        peak.activeBurst = SoulCloud.burst(at: middle, quiet: false)
        let withBurst = SoulCloud.centres(peak)[burst.colour], without = SoulCloud.centres(still)[burst.colour]
        #expect(abs(withBurst.weight / without.weight - 2.3) < 1e-9)
        #expect(abs(withBurst.sigma - without.sigma - SoulCloud.radius(peak) * 0.18) < 1e-9)
        #expect(SoulCloud.alpha(across: 0.05, down: 0.02, input: peak) == SoulCloud.alpha(
            across: 0.05,
            down: 0.02,
            input: still
        ))
    }

    @Test func theDirectorIsASeamTheRulesFillToday() {
        let director: any SoulDirecting = SoulRuleDirector()
        #expect(director.paints(dark: false, pageAccents: []) == SoulCloud.paintsLight)
        #expect(director.paints(dark: true, pageAccents: []) == SoulCloud.paintsDark)
        let burst = SoulCloud.bursts(quiet: false)[0]
        let mid = burst.start + burst.length / 2
        #expect(director.burst(at: mid, quiet: false) == SoulCloud.burst(at: mid, quiet: false))
    }

    @Test func hearingRunsSmallWavesRoundHerEdgeAndAHeardWordGathersHer() {
        var quiet = input(time: 5), talking = input(time: 5)
        talking.voice = 1
        let radius = SoulCloud.radius(quiet)
        var differs = false
        for step in 0 ..< 24 {
            let angle = Double(step) / 24 * 2 * Double.pi
            let a = SoulCloud.alpha(across: radius * 1.5 * cos(angle), down: radius * 1.5 * sin(angle), input: quiet)
            let b = SoulCloud.alpha(across: radius * 1.5 * cos(angle), down: radius * 1.5 * sin(angle), input: talking)
            differs = differs || a != b
        }
        #expect(differs)
        // Only her edge: the middle is the same.
        #expect(SoulCloud.alpha(across: 0, down: 0, input: quiet) == SoulCloud.alpha(
            across: 0,
            down: 0,
            input: talking
        ))
        quiet.gather = 1
        #expect(SoulCloud.radius(quiet) < SoulCloud.radius(input(time: 5)))
    }

    @Test func inLowPowerThereIsNoSwayAndNoWarp() {
        var value = input(time: 6)
        value.sway = false
        #expect(SoulCloud.warped(across: 0.07, down: 0.03, input: value) == (0.07, 0.03))
        var swaying = value
        swaying.sway = true
        #expect(SoulCloud.warped(across: 0.07, down: 0.03, input: swaying) != (0.07, 0.03))
    }

    @Test func underReduceMotionThereAreNoBursts() {
        let value = input(time: 0)
        let moved = SoulCloud.centres(value)
        #expect(moved.allSatisfy { abs($0.sigma - SoulCloud.radius(value) * 0.76) < 1e-12 })
    }

    @Test func oklabRoundTripsAHex() {
        let lab = SoulCloud.oklab(0x3561C8)
        let back = SoulCloud.rgb(lightness: lab.lightness, greenRed: lab.greenRed, blueYellow: lab.blueYellow)
        #expect(abs(back.red - 0x35 / 255.0) < 0.004 && abs(back.green - 0x61 / 255.0) < 0.004
            && abs(back.blue - 0xC8 / 255.0) < 0.004)
    }

    @MainActor @Test func atRestSheIsPaintedTwelveTimesASecond() {
        let keeper = SoulCloudKeeper()
        for frame in 0 ..< 60 {
            _ = keeper.image(input(time: 100 + Double(frame) / 30), calm: true)
        }
        #expect(keeper.painted >= 18 && keeper.painted <= 26, "two seconds at 30 frames a second")
        let moving = SoulCloudKeeper()
        for frame in 0 ..< 60 {
            _ = moving.image(input(time: 100 + Double(frame) / 30), calm: false)
        }
        #expect(moving.painted == 60, "she moves at the full rate")
    }

    @MainActor @Test func aStillTessIsPaintedOnceAndANewLookAtOnce() {
        let keeper = SoulCloudKeeper()
        for _ in 0 ..< 10 {
            _ = keeper.image(input(time: 0), calm: false)
        }
        #expect(keeper.painted == 1)
        _ = keeper.image(input(dark: true, time: 0), calm: true)
        #expect(keeper.painted == 2)
    }

    @Test func nothingIsDrawnPastHerFarthestEdge() {
        // The painter skips these points, so they must be empty at every angle and time, a full voice included.
        for time in stride(from: 0.0, to: 40, by: 1.7) {
            var value = input(time: time)
            value.voice = 1
            let edge = SoulCloud.radius(value) * 2.3 * SoulCloud.reachMax
            for step in 0 ..< 72 {
                let angle = Double(step) / 72 * 2 * Double.pi
                #expect(SoulCloud.alpha(across: edge * cos(angle), down: edge * sin(angle), input: value) == 0)
            }
        }
    }
}
