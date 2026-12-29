import CoreGraphics
import SwiftUI
@testable import Tessera
import Testing

/// Nothing in a room stays under Tess's words, however long they are and at any text size.
@MainActor
struct TessLineRoomTests {
    private static let sizes: [DynamicTypeSize] = [.xSmall, .large, .xxxLarge, .accessibility2, .accessibility5]

    /// Words of `height` standing at the foot beside her.
    private func words(_ height: CGFloat) -> CGRect {
        CGRect(x: 24, y: 838 - height, width: 290, height: height)
    }

    @Test(arguments: [64, 88, 120, 200, 420] as [CGFloat]) func nothingStaysUnderHerWords(height: CGFloat) {
        let line = words(height)
        for layout in [LayoutKind.landing, .door] {
            for size in Self.sizes {
                for place in Place.allCases where place != .tess {
                    let rect = ShellLayout.screenRect(place, in: layout, scale: 1, typeSize: size)
                    switch TessLineRoom.way(place, rect: rect, line: line) {
                    case .stay: #expect(!rect.intersects(line), "\(place) stays under her words at \(size)")
                    case let .cut(end): #expect(place == .page && end < line.minY)
                    case .aside: #expect(place != .page)
                    }
                }
            }
        }
    }

    @Test func theActionWordStepsAsideAndNothingMovesWithoutWords() {
        let word = ShellLayout.screenRect(.actionWord, in: .door, scale: 1, typeSize: .large)
        #expect(TessLineRoom.way(.actionWord, rect: word, line: words(64)) == .aside)
        #expect(TessLineRoom.way(.tess, rect: word, line: words(64)) == .stay)
        for place in Place.allCases {
            let rect = ShellLayout.screenRect(place, in: .door, scale: 1, typeSize: .large)
            #expect(TessLineRoom.way(place, rect: rect, line: nil) == .stay)
        }
    }

    @Test func aLongLineStaysLongEnoughToRead() {
        #expect(TessVoice.reading("Logged") == nil)
        #expect(TessVoice.reading(Array(repeating: "word", count: 20).joined(separator: " ")) == .seconds(7))
        #expect(TessVoice.reading(Array(repeating: "word", count: 200).joined(separator: " ")) == .seconds(15))
    }
}
