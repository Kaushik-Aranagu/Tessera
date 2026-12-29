import Foundation

/// Who is speaking a line: Tess, or a room's expert answering for itself (docs/ai/harness/direct-talk.md).
public struct TessSpeaker: Sendable, Equatable {
    /// The agent's name ("Training"), the key its memory is kept under.
    public var agent: String
    /// The room name the person sees ("Deck").
    public var title: String

    public static let tess = TessSpeaker(agent: AgentSpec.tess.name, title: AgentSpec.tess.title)

    public init(agent: String, title: String) {
        self.agent = agent
        self.title = title
    }

    init(_ spec: AgentSpec) {
        self.init(agent: spec.name, title: spec.title)
    }

    public var isTess: Bool {
        agent == AgentSpec.tess.name
    }

    /// What still works in its room when Claude can't be reached, said after "I can't answer" (sheet 407). A room gets
    /// one when it can be talked to; nil says nothing.
    public var stillWorks: String? {
        agent == AgentSpec.training.name ? "The board still works" : nil
    }
}

/// Who a sentence is said to, read from its words alone: "ask the Deck how bench went", "hey Deck, what's next",
/// "back to Tess". Pure, on the phone, before the capture grammar gets the sentence. A room's name inside an
/// ordinary sentence ("add deck screws to the list", "go to the deck") is not an address.
public struct RoomAddress: Sendable, Equatable {
    /// Nil is Tess.
    public var expert: AgentSpec?
    /// What was said, without the address. Empty when the person only asked to talk ("talk to the Deck").
    public var text: String

    public init(expert: AgentSpec?, text: String) {
        self.expert = expert
        self.text = text
    }

    /// Room names that are also everyday verbs or nouns: these need "ask the ..." or a comma after the name.
    static let everydayWords: Set<String> = ["watch", "log", "body"]

    /// The address in `sentence`, among the experts that may be talked to; nil when it names nobody.
    public static func parse(_ sentence: String, experts: [AgentSpec]) -> RoomAddress? {
        let text = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        if let rest = rest(of: text, addressing: "tess", bare: false) {
            return RoomAddress(expert: nil, text: rest)
        }
        for expert in experts where !expert.title.isEmpty {
            let title = expert.title.lowercased()
            if let rest = rest(of: text, addressing: title, bare: !everydayWords.contains(title)) {
                return RoomAddress(expert: expert, text: rest)
            }
        }
        return nil
    }

    /// - bare: whether the name alone in front of a question counts ("deck how was bench"): speech has no commas.
    private static func rest(of text: String, addressing name: String, bare: Bool) -> String? {
        let who = #"(?:the\s+)?"# + NSRegularExpression.escapedPattern(for: name) + #"(?!['’\w-])"#
        let polite = #"(?:(?:hey|hi|ok|okay|please|can you|could you|can i|let me|i want to|i'd like to)[,\s]+)*"#
        var shapes = [
            // "ask the Deck how bench went", "tell the Deck I did five sets"
            "^" + polite + #"(?:ask|tell)\s+"# + who + #"[\s,:]*(?:(?:to|that)\s+)?(.*)$"#,
            // "talk to the Deck", "talk to the Deck about squats", "back to Tess"
            "^" + polite + #"(?:talk|speak|chat|back)\s+(?:to|with)\s+"# + who + #"[\s,:]*(.*)$"#,
            // "Deck, what's next", "hey Deck what's next"
            "^" + who + #"\s*[,:]\s*(.*)$"#,
            #"^(?:hey|hi|ok|okay)[,\s]+"# + who + #"[\s,:]*(.*)$"#,
            // "what's next, Deck?"
            #"^(.+?),\s*"# + who + #"\s*\?+$"#,
        ]
        if bare {
            shapes
                .append("^" + who +
                    #"\s+((?:how|what|what's|whats|when|why|should|can|is|am|did|do|does|which|where|who)\b.*)$"#)
        }
        for shape in shapes {
            guard let regex = try? NSRegularExpression(pattern: shape,
                                                       options: [.caseInsensitive, .dotMatchesLineSeparators]),
                let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                let range = Range(match.range(at: 1), in: text) else { continue }
            let rest = text[range].trimmingCharacters(in: .whitespacesAndNewlines)
            return rest.contains(where: { $0.isLetter || $0.isNumber }) ? rest : ""
        }
        return nil
    }
}
