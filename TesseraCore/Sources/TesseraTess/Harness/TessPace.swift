import Foundation

/// Ways to bring her first word sooner that are still to be measured: each could cost a right answer, so each is off
/// until a test on real questions says otherwise. A test turns them on one at a time (`TessRun.pace`).
public struct TessPace: Equatable, Sendable {
    /// An ask from the same screen always carries the same tools in the same order, `zoom` with them. Claude keeps the
    /// start of a request it has seen; one tool more or fewer and it reads the whole start again.
    public var steadyTools = false
    /// She is told to ask for every lookup she needs in her first reply. Each round saved is one call fewer.
    public var looksUpAtOnce = false
    /// A plain ask (a lookup, a count, a small action) runs at low effort, all of its calls: changing the effort
    /// between them can lose the kept start.
    public var thinksLess = false

    public init(steadyTools: Bool = false, looksUpAtOnce: Bool = false, thinksLess: Bool = false) {
        self.steadyTools = steadyTools
        self.looksUpAtOnce = looksUpAtOnce
        self.thinksLess = thinksLess
    }

    static let atOnceLine = """
    When an answer needs more than one lookup, ask for all of them together in your first reply. Look again only when a \
    result shows you need something you couldn't have known to ask for.
    """

    func plan(_ plan: RungPlan) -> RungPlan {
        guard thinksLess, plan == .plain else { return plan }
        var lighter = plan
        lighter.effort = .low
        return lighter
    }
}
