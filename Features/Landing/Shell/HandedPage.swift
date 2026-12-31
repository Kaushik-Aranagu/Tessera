import SwiftUI
import TesseraTess

/// What the landing shows while Tess holds a thing (sheet 428): the thing in the widget, and on the wheel what he can
/// ask about it, each with her answer beside it. The last is always "Tell me", with things he could say; the action
/// word
/// says them. Everything else on the landing stays, and Back puts the thing away.
struct HandedPage {
    let handed: Handed
    let word: WordCarry.Word

    static let header = "With Tess"
    static let tellMe = "Tell me"
    static let askPrefix = "handed.ask."
    static let sayPrefix = "handed.say."
    static let openID = "handed.open"

    func doors(accent: Color) -> [DialDoor] {
        let asks = handed.questions.enumerated().map { index, question in
            DialDoor(id: "\(Self.askPrefix)\(index)", name: question.ask, color: accent, label: "Tess",
                     lines: question.lines + [question.small].filter { !$0.isEmpty }, isHers: true)
        }
        guard !handed.sayings.isEmpty else { return asks }
        return asks + [DialDoor(id: "\(Self.askPrefix)tell", name: Self.tellMe, color: accent, label: "Say",
                                lines: handed.sayings.map { "“\($0.words)”" }, isHers: true)]
    }

    /// The foot under a question opens the thing; under "Tell me" it says one of the sayings for him, the next with a
    /// swipe.
    func steps(tells: Bool) -> [ShellStep] {
        tells ? handed.sayings.enumerated().map { index, saying in
            ShellStep(id: "\(Self.sayPrefix)\(index)", verb: "Say", object: "“\(saying.words)”")
        } : [ShellStep(id: Self.openID, verb: "Open", object: Self.small(handed.title))]
    }

    /// The small line under "Open" holds two lines of words; a longer name gives its shorter true one, never a cut one.
    static func small(_ title: String) -> String {
        title.count > 56 ? LogWindow.shortName(title) ?? title : title
    }

    func saying(_ action: String) -> Handed.Saying? {
        guard action.hasPrefix(Self.sayPrefix), let index = Int(action.dropFirst(Self.sayPrefix.count)),
              handed.sayings.indices.contains(index) else { return nil }
        return handed.sayings[index]
    }

    /// The widget: the item he lifted with its own lines, or the thing's name over the line he lifted.
    func item(face: WidgetItem.BigFace) -> WidgetItem {
        var item = word.item ?? WidgetItem(id: word.id, header: "", big: handed.title,
                                           middle: word.text == handed.title ? "" : word.text, face: face)
        item.header = Self.header
        item.strikeable = false
        return item
    }

    func show(on screen: Screen, room: String, state: RoomState, accent: Color) -> Screen {
        guard screen.layout == .landing else { return screen }
        var screen = screen
        var face = WidgetItem.BigFace.figtree
        if case let .widget(items)? = screen.slots[.widget]?.payload, let first = items.first {
            face = first.face
        }
        let item = item(face: face), doors = doors(accent: accent)
        func id(_ part: String) -> ContentID {
            ContentID("\(room).handed.\(part)")
        }
        screen.slots[.navWord] = SlotContent(id: id("nav"), kind: .text, payload: .navWord("Back"))
        screen.slots[.widget] = SlotContent(id: id("widget"), kind: .widget, payload: .widget([item]))
        screen.slots[.glyph] = SlotContent(id: id("glyph"), kind: .glyph,
                                           payload: .glyph(item, color: item.bigColor ?? accent))
        guard !doors.isEmpty else { return screen }
        let focus = ((state.dialFocus % doors.count) + doors.count) % doors.count
        let door = doors[focus]
        let tells = door.name == Self.tellMe
        screen.slots[.dial] = SlotContent(id: id("dial"), kind: .dial, payload: .dial(doors))
        screen.slots[.doorSummary] = SlotContent(id: id("summary.\(focus)"), kind: .summary, payload: .summary(door))
        screen.slots[.actionWord] = SlotContent(id: id(tells ? "say" : "open"), kind: .action,
                                                payload: .action(steps(tells: tells), accent: accent))
        return screen
    }
}
