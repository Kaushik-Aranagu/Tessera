import SwiftUI
@testable import Tessera
import Testing
import UIKit

/// Her line comes in and can be read, also when it takes the place of one with an Undo that has only just come up.
@Suite(.serialized) @MainActor
struct FootWordsTests {
    @MainActor @Observable
    fileprivate final class Foot {
        var text: String?
        var canUndo = false
    }

    private struct Page: View {
        let foot: Foot

        var body: some View {
            ZStack(alignment: .bottomTrailing) {
                Color.clear
                if let text = foot.text {
                    FootWords(text: text, soul: CGRect(x: 325, y: 774, width: 64, height: 64),
                              undo: foot.canUndo ? {} : nil, isHers: true, dismiss: {}, rolls: { _ in })
                        .transition(FootTurn.words(reduceMotion: false))
                }
            }
        }
    }

    private let answer = "Already paid today, the next one is Jan 31. To pay that too, say pay Jan 31 early"

    private func show(_ foot: Foot) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        window.rootViewController = UIHostingController(rootView: Page(foot: foot))
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }

    /// Whether `text` (nil: nothing) can be read in a while; a busy Mac may need more than a quarter second.
    private func isRead(_ text: String?) async -> Bool {
        let end = ContinuousClock.now + .seconds(10)
        while TessVoice.shared.foot.read != text, ContinuousClock.now < end {
            try? await Task.sleep(for: .milliseconds(20))
        }
        return TessVoice.shared.foot.read == text
    }

    /// The payment's line comes up as her surface closes, and her answer takes its place some milliseconds later.
    /// It comes back at once, while it may still be leaving, or after a while, as it does for him.
    @Test(arguments: [0, 8, 60, 400], [0, 1000])
    func anAnswerInPlaceOfAnUndoIsRead(after wait: Int, back pause: Int) async throws {
        let foot = Foot()
        let window = try show(foot)
        defer { window.isHidden = true }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.9)) {
            foot.text = "Rent, paid"
            foot.canUndo = true
        }
        window.layoutIfNeeded()
        if wait > 0 {
            try await Task.sleep(for: .milliseconds(wait))
        }
        withAnimation {
            foot.text = answer
            foot.canUndo = false
        }
        #expect(await isRead(answer))
        #expect(TessVoice.shared.foot.movesActionWord, "two lines or more, so it was measured")
        if pause > 0 {
            try await Task.sleep(for: .milliseconds(pause))
        }
        foot.text = "Rent, paid"
        foot.canUndo = true
        #expect(await isRead("Rent, paid"))
        // Nothing of this line is left for the next one to count.
        foot.text = nil
        #expect(await isRead(nil))
    }
}
