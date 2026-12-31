import SwiftUI
@testable import Tessera
import Testing
import UIKit

/// The widget's Big line takes a name too long for it, however it arrives.
@MainActor
struct LandingWidgetTests {
    private func lay(_ items: [WidgetItem], at index: Int) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        window.rootViewController = UIHostingController(rootView: LandingWidget(
            items: items, index: .constant(index), open: { _ in }, glyph: { _ in Color.clear }
        ))
        window.isHidden = false
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        window.isHidden = true
    }

    @Test func aLongNameIsLaidOutWithoutATrap() async throws {
        let title = "Bench Press felt heavy on the third set"
        let item = WidgetItem(id: "long", header: "Newest", big: title, middle: "3 days ago",
                              small: "Maybe the grip. Try a touch narrower", strikeable: false,
                              bigShort: LogWindow.shortName(title))
        #expect(item.bigForms.count > 1, "the case that trapped: a shorter form beside the whole name")
        try await lay([item], at: 0)
    }

    @Test func aLongHeaderGetsShorterAndIsNeverCut() {
        func forms(_ header: String) -> [String] {
            WidgetItem(id: "a", header: header, big: "Read").headerForms
        }
        #expect(forms("For today, from yesterday") == ["For today, from yesterday", "For today"])
        #expect(forms("Newest") == ["Newest"])
    }
}
