import CoreGraphics
import Foundation
@testable import Tessera
import Testing

/// The blackboard's slate is a picture painted once, away from the main thread, and kept.
@MainActor
struct BlackboardSlateTests {
    private let key = SlateKey(size: CGSize(width: 60, height: 40), scale: 2, dark: true)

    @Test func aSlateIsPaintedOnceAndKept() async throws {
        let store = SlateStore()
        #expect(store.kept(key) == nil)
        async let first = store.paint(key)
        async let second = store.paint(key)
        let (one, two) = await (first, second)
        let picture = try #require(one)
        #expect(picture === two, "two asks at once share one painting")
        #expect(store.kept(key) === picture)
        #expect(picture.width == 120 && picture.height == 80)
    }

    @Test func onlyTheLastFewAreKept() async {
        let store = SlateStore()
        for width in 0 ... SlateStore.most {
            _ = await store.paint(SlateKey(size: CGSize(width: 20 + width, height: 20), scale: 1, dark: false))
        }
        #expect(store.kept(SlateKey(size: CGSize(width: 20, height: 20), scale: 1, dark: false)) == nil)
        #expect(store.kept(SlateKey(size: CGSize(width: 21, height: 20), scale: 1, dark: false)) != nil)
    }

    @Test func anEmptySlotPaintsNothing() async {
        #expect(await SlateStore().paint(SlateKey(size: .zero, scale: 3, dark: false)) == nil)
    }

    /// The middle is solid slate and the corner has dissolved into the page.
    @Test func theSlateIsSolidInTheMiddleAndGoneAtItsCorner() throws {
        let key = SlateKey(size: CGSize(width: 354, height: 182), scale: 1, dark: false)
        let picture = try #require(SlatePainter.paint(key))
        let data = try #require(picture.dataProvider?.data as Data?)
        func alpha(_ x: Int, _ y: Int) -> UInt8 {
            data[y * picture.bytesPerRow + x * 4 + 3]
        }
        #expect(alpha(177, 91) == 255)
        #expect(alpha(0, 0) < 128)
    }
}
