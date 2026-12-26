import Foundation

/// Bridge has no `ShellRoomDriver`, so what Tess reads off it lives on its stage: the root shell takes this hook while
/// Bridge is on screen, as it takes a driver's `tessHook` in a room (docs/ai/harness/tess-screen.md).
extension BridgeStage {
    var tessHook: TessRoomHook {
        TessRoomHook()
    }
}
