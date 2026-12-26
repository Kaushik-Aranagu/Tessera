import Foundation

/// Bridge has no `ShellRoomDriver`, so what Tess reads off it lives on its stage: the root shell takes this hook while
/// Bridge is on screen, as it takes a driver's `tessHook` in a room (docs/ai/harness/tess-screen.md).
extension BridgeStage {
    /// Every part of Bridge is a scene: the one thing under the mosaic and the board's two notice lines say what
    /// they show, and the rest say nothing.
    var tessHook: TessRoomHook {
        var scenes: [Place: [TessShown]] = [:]
        if things.indices.contains(thingIndex) {
            let thing = things[thingIndex]
            let name = [thing.big, thing.mid].filter { !$0.isEmpty }.joined(separator: " ")
            scenes[.widget] = [TessShown(id: "thing:\(thing.id)", object: thing.taskID, name: name,
                                         kind: thing.taskID == nil ? "thing" : nil)]
        }
        scenes[.switcher] = notices.prefix(2).enumerated().map { index, notice in
            TessShown(id: "notice:\(index)", name: notice.clause.text, kind: "notice")
        }
        return TessRoomHook(scenes: scenes)
    }
}
