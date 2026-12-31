import Observation
import SwiftUI

/// One change from one route to another, as the shell plays it. Only one is ever in flight: a new route during a
/// change replaces it (`retargeted`), starting from what the shell was presenting; nothing queues.
struct ShellChange: Equatable {
    let id: Int
    let from: ShellRoute
    let to: ShellRoute
    let retargeted: Bool

    /// Up a level, or home to Bridge. While one plays, the word for back waits: a second tap in the same place would
    /// go back twice. While anything else plays it answers at once, and the change turns around.
    var isBack: Bool {
        to.level < from.level || to.room == BridgeRoomContent.room
    }
}

/// The navigator (sheet 283 v5, layer 3): owns the route stack and each route's `RoomState`. Pushing a door keeps
/// the landing's state; popping drops the door's and restores the landing's exactly, so every place returns to what
/// it showed before.
@MainActor
@Observable
final class ShellNavigator {
    private(set) var stack: [ShellRoute]
    private var states: [ShellRoute: RoomState] = [:]
    /// The change in flight, or nil when the shell is at rest.
    private(set) var change: ShellChange?
    private var nextChangeID = 1

    init(root: ShellRoute) {
        stack = [root]
    }

    var route: ShellRoute {
        stack[stack.count - 1]
    }

    var canPop: Bool {
        stack.count > 1
    }

    func state(for route: ShellRoute) -> RoomState {
        states[route] ?? RoomState()
    }

    /// The current route's state; places write back into it (switcher, widget, dial, keystone page, scroll).
    var state: RoomState {
        get { state(for: route) }
        set { states[route] = newValue }
    }

    /// A binding to one field of the current route's state, for a place's own gestures.
    func binding<Value>(_ keyPath: WritableKeyPath<RoomState, Value>) -> Binding<Value> {
        Binding(get: { self.state[keyPath: keyPath] }, set: { self.state[keyPath: keyPath] = $0 })
    }

    func push(_ next: ShellRoute) {
        guard next != route else { return }
        let from = presenting
        stack.append(next)
        begin(from: from)
    }

    /// Across (sheet 284): the top route becomes its neighbour (the next door, the next item). The stack does not
    /// grow, so back still goes up one level, and the change plays as one more change of words.
    func replace(_ next: ShellRoute) {
        guard canPop, next != route else { return }
        let from = presenting
        let left = stack.removeLast()
        stack.append(next)
        if !stack.contains(left) {
            states[left] = nil
        }
        begin(from: from)
    }

    /// Straight to a page some levels down (a lift tapped on the landing or on the keystone): the levels above it go on
    /// the stack too, so its Nav word and back are true, and it plays as one change. From inside the room the pages
    /// open now give way to these; the room's landing stays as it was left.
    func go(_ path: [ShellRoute]) {
        guard let room = path.first?.room,
              let landing = stack.lastIndex(where: { $0.level == 0 && $0.room == room }) else { return }
        let next = Array(stack[...landing]) + path
        guard next != stack else { return }
        let from = presenting
        for left in stack where !next.contains(left) {
            states[left] = nil
        }
        stack = next
        begin(from: from)
    }

    /// Writes the state kept for a route below the top (a door page's across moves the landing's dial focus, so back
    /// lands on the door you were on).
    func setState(_ state: RoomState, for route: ShellRoute) {
        states[route] = state
    }

    func pop() {
        guard canPop else { return }
        let from = presenting
        let left = stack.removeLast()
        // A door's own state goes with it; the route below keeps its state untouched.
        if !stack.contains(left) {
            states[left] = nil
        }
        begin(from: from)
    }

    /// The shell calls this when a change's clock has run out. A stale id (a retargeted change) is ignored.
    func finish(_ id: Int) {
        if change?.id == id {
            change = nil
        }
    }

    /// The route the shell is showing, or heading to while a change is in flight: a retarget starts from here.
    private var presenting: ShellRoute {
        change?.to ?? route
    }

    private func begin(from: ShellRoute) {
        let retargeted = change != nil
        change = ShellChange(id: nextChangeID, from: from, to: route, retargeted: retargeted)
        nextChangeID += 1
    }
}
