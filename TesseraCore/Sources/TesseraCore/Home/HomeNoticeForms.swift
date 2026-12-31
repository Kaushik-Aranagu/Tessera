import Foundation

public extension HomeNotice {
    /// The notice, longest first, for a board that may be too narrow for all of it. A name is said whole or not at
    /// all: first what stands after it goes, part by part ("Stretch & mobility at 6:30 pm", "Stretch & mobility"), and
    /// where the name alone is too long, what it is stands in its place ("Workout at 6:30 pm", "Workout").
    var forms: [HomeSentence.Clause] {
        // The sun and the rain are short, and say nothing without their hour.
        guard target != .weather, text != "Private" else { return [clause] }
        if clause.app == .notes, text.hasPrefix("Your note on ") {
            return [clause, said("Your note", key: nil)]
        }
        let (name, tails) = Self.parted(text, isRoutine: clause.app == .routines)
        let kind = kind(tails)
        var ends = (0 ... tails.count).reversed().map { tails.prefix($0).joined() }
        // What has to be eaten today keeps its day.
        if let last = tails.last, last == ", use it today" || last == " goes out today" {
            ends.insert(" today", at: 1)
        }
        let whole = ends.dropFirst().map { said(name + $0, key: name) }
        return [clause] + whole + ends.map { said(kind + $0, key: kind) }
    }

    private func said(_ text: String, key: String?) -> HomeSentence.Clause {
        HomeSentence.Clause(app: clause.app, sentence: LandingSentence(text: text, key: clause.app == nil ? nil : key),
                            opens: clause.opens, time: clause.time, since: clause.since)
    }

    private func kind(_ tails: [String]) -> String {
        switch clause.app {
        case .training: "Workout"
        case .kitchen: tails.first == " tonight" ? "Dinner" : tails.first == " today" ? "Cooking" : "Food"
        case .routines: "Routine"
        case .notes: "Note"
        case .lists: "List"
        case .money: "Bill"
        case nil: "To do"
        }
    }

    /// The ways a notice goes on after its name, as `AppSummaryLines` and `HomeNotices` write them.
    private static let endings = [
        #" at (\d{1,2}(:\d\d)?\s(am|pm)|noon|midnight)$"#, #" (tonight|today)$"#, #" goes out today$"#,
        #", use it today$"#, #", \d+ (to get|left)$"#, #", all done$"#, #", edited at [^,]+$"#, #", [^,]+ first$"#,
        #" is due [^,]+$"#, #" is running.*$"#,
    ]

    /// The name, and what follows it in order. Read from the end, so a name with a comma or an "at" of its own
    /// ("Rice, beans and eggs") stays whole.
    private static func parted(_ text: String, isRoutine: Bool) -> (name: String, tails: [String]) {
        var name = text, tails: [String] = []
        // The longer ending first: "Rice goes out today" is not "Rice goes out" and "today".
        let patterns = endings.reversed() + (isRoutine ? [#", [^,]+$"#] : [])
        while let range = patterns.lazy.compactMap({ name.range(of: $0, options: .regularExpression) }).first,
              range.lowerBound > name.startIndex
        {
            tails.insert(String(name[range]), at: 0)
            name = String(name[..<range.lowerBound])
        }
        return (name, tails)
    }
}
