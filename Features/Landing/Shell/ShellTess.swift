import SwiftUI
import TesseraCore
import TesseraTess
import UIKit

/// The shell's side of Tess's screen awareness (docs/ai/harness/tess-screen.md): when the shell is really what he
/// sees, how one of her view changes plays, and which place a tap landed in.
@MainActor
enum ShellTess {
    /// Something hides the shell: a page pushed over Home, the workout, or any sheet or cover (a room's own too).
    /// Tess's own surface is not one: she is asked from there about the page behind it.
    static func isCovered(_ model: AppModel, presenting: Bool = isPresenting) -> Bool {
        model.isWorkoutPresented || !model.path.isEmpty || presenting
    }

    /// A sheet, cover or alert is up anywhere over the root.
    static var isPresenting: Bool {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).contains { $0.rootViewController?.presentedViewController != nil }
    }

    static func play(_ step: TessScreenMap.Play, navigator: ShellNavigator, handle: (ShellIntent) -> Void) {
        switch step {
        case let .intent(intent):
            handle(intent)
        case let .window(across, vertical):
            var state = navigator.state
            state.switcherIndex = across ?? state.switcherIndex
            state.switcherVerticalIndex = vertical ?? state.switcherVerticalIndex
            navigator.state = state
        }
    }

    /// The place on `screen` an item id was tapped in, and nil for a tap that is not on a thing (back, a door, a verb).
    static func touched(_ intent: ShellIntent, on screen: Screen) -> (place: Place, id: String)? {
        let id: String
        switch intent {
        case let .openItem(item), let .done(item), let .notNow(item): id = item
        case .back, .openDoor, .action: return nil
        }
        let place = Place.allCases.first { place in
            switch screen[place]?.payload {
            case let .widget(items)?: items.contains { $0.id == id }
            case let .wall(words, _)?: words.contains { $0.id == id }
            case let .list(rows)?: rows.contains { $0.id == id }
            case let .ranked(page)?: page.rows.contains { $0.id == id }
            case .item?: true
            default: false
            }
        }
        return place.map { ($0, id) }
    }

    #if DEBUG
        /// `-shellTess "enter:deck,openDoor:Bests,openItem:Bench Press,goBack"` (simulator only, LaunchFlags): plays
        /// Tess's view
        /// changes on the real screen, one every 2.5 s, as her answers would, for recordings and the UI test. `enter`
        /// opens a room from Bridge first.
        static func walkIfRequested(_ model: AppModel, enter: (String) -> Void) async {
            guard let script = LaunchFlags.value(after: "-shellTess") else { return }
            for step in script.split(separator: ",") {
                try? await Task.sleep(for: .seconds(2.5))
                let parts = step.split(separator: ":", maxSplits: 1).map(String.init)
                if parts[0] == "enter", parts.count > 1 {
                    enter(parts[1])
                    continue
                }
                if parts[0] == "openThing" {
                    // The one thing on Bridge, by the words she reads there.
                    let map = model.tessScreen.read?()
                    let name = map?.frame.element(.widget)?.items.first?.name ?? ""
                    model.tessScreen.answer(
                        [TesseraTess.ShellIntent(call: "openItem", arguments: ["item": name])],
                        on: map
                    )
                    continue
                }
                let key = ["openItem": "item", "openDoor": "door", "showWindow": "window"][parts[0]]
                let arguments = key.flatMap { key in parts.count > 1 ? [key: parts[1]] : nil } ?? [:]
                model.tessScreen.answer([TesseraTess.ShellIntent(call: parts[0], arguments: arguments)],
                                        on: model.tessScreen.read?())
            }
        }
    #endif
}

extension BridgeStage {
    /// Bridge has no driver, so Tess's "open this" lands here and does what his tap does: "thing:<id>" is the one thing
    /// in the box, "notice:<n>" one of the board's lines. False when it isn't on the page any more.
    @discardableResult
    func openShown(_ id: String) -> Bool {
        if id.hasPrefix("thing:") {
            guard let thing = things.first(where: { id == "thing:\($0.id)" }) else { return false }
            openThing(thing)
            return true
        }
        guard id.hasPrefix("notice:"), let index = Int(id.dropFirst("notice:".count)), notices.indices.contains(index)
        else { return false }
        switch notices[index].target {
        case let .room(app): openRoomWord(app)
        case .today: present(.today)
        case .weather: playDusk()
        // The note itself: its clause opens it, as his tap does.
        case .note:
            guard let model else { return false }
            DaySentence.open(notices[index].clause, model: model, openLink: present)
        }
        return true
    }
}
