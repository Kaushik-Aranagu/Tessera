import Foundation
import TesseraCore

/// Talking to a room's expert directly (docs/ai/harness/direct-talk.md). The expert answers as itself, with its own
/// memory, tools and expertise; Tess is told what was said, so either one can carry on. One speaker at a time.
///
/// A sitting is one unbroken conversation with one expert. Its messages are kept in memory exactly as they were sent
/// and only ever grow, so follow-ups work and the prefix caches. When it goes quiet it is dropped, and the next one
/// starts from the expert's episodes, notebook and beliefs, which are in the store and outlive the app.
struct RoomSitting {
    var spec: AgentSpec
    var policy: DoorPolicy
    /// The room on screen when it began: walking away ends the "no need to say its name" part.
    var room: String?
    var system: [TextBlock]
    var tools: [ToolSpec]
    var messages: [BrainMessage] = []
    /// The handles named so far. One handle means one thing for the whole sitting.
    var handles: [String: UUID] = [:]
    /// The room's facts as last sent: they go again only once something in them changed.
    var facts: [PackFragment] = []
    /// What it has read: after a page, nothing in this sitting may teach the expert.
    var read: RunProvenance?
    var lastAt: Date
}

extension TessRun {
    public static let handToTess = "hand_to_tess"
    /// A sitting quiet for this long is over; the next ask starts a fresh one from the expert's memory.
    static let sittingWindow: TimeInterval = 1800
    /// How long a follow-up needs no name.
    static let followUpWindow: TimeInterval = 300
    /// The most messages a sitting carries before it starts again from memory.
    static let maxSittingMessages = 40
    /// How far back Tess is told about talks with the experts, and how many exchanges.
    static let toldWindow: TimeInterval = 86400
    static let toldLimit = 3
    static let coachWords: Set<String> = ["form", "shape"]
    /// In its own room an expert's words sit in the title's place, where about three lines fit (sheet 407). Sent with
    /// the message, not in the system block: the same talk can go on somewhere with more space.
    static let shortHere = "Your words show in the small space under your room's name: keep the whole answer under "
        + "100 characters unless they ask for more"
    /// Sent when the person only asked to talk ("talk to the Deck").
    static let openingAsk = "I'm here to talk with you. What matters most in your room right now, in a line?"

    static var handToTessSpec: ToolSpec {
        let schema: [String: Any] = ["type": "object", "additionalProperties": false, "properties": [String: Any](),
                                     "required": [String]()]
        return ToolSpec(name: handToTess, description: "Pass the person's last message to Tess, who answers it "
            + "instead of you. Only when it is about something outside your room. Say nothing yourself first.",
            schema: (try? JSONSerialization.data(withJSONObject: schema, options: [.sortedKeys])) ?? Data(
                "{}".utf8
            ))
    }

    /// The experts that can be talked to.
    public var experts: [AgentSpec] {
        AgentSpec.available(under: door.policy()).filter { directAgents.contains($0.name) }
    }

    // MARK: Who it is said to

    /// Who a sentence goes to and what was said to them. By name first; then the expert just being talked to, while
    /// the person is still where that talk began; then the expert whose room is on screen. A command about something
    /// on screen ("open this", a look change) and a question about how the app works stay with Tess. A question that
    /// only has a command's word in it ("how did bench go") is the room's.
    public func address(_ sentence: String, frame: TessFrame?) -> RoomAddress {
        if let named = RoomAddress.parse(sentence, experts: experts) {
            return named
        }
        let tess = RoomAddress(expert: nil, text: sentence)
        let room = frame?.room.lowercased()
        var expert = experts.first { $0.title.lowercased() == room }
        if let sitting, talkingTo == sitting.spec.name, sitting.room == room,
           now().timeIntervalSince(sitting.lastAt) < Self.followUpWindow
        {
            expert = sitting.spec
        } else if frame == nil {
            expert = nil
        }
        guard let expert else { return tess }
        // "How is my squat form" and "am I in better shape" are for a coach, not about how the screen looks.
        let words = TessFrame.words(sentence).filter { !Self.coachWords.contains($0) }.joined(separator: " ")
        if TessGuide.isAbout(sentence) || LookWords.isAbout(words) {
            return tess
        }
        if let frame, !ToolPicker.isQuestion(sentence) {
            let pick = ToolPicker.pick(sentence, frame: frame, agent: agent,
                                       looks: SettingsStore(engine: engine).read().looks)
            guard pick.bound == nil, pick.matched.isEmpty else { return tess }
        }
        return RoomAddress(expert: expert, text: sentence)
    }

    // MARK: The talk

    enum TalkEnd {
        case reply(String)
        case phone(String)
        /// The expert passed it on: Tess answers the same words.
        case handed
    }

    /// One exchange with an expert. Its words stream to the person, its changes land as ghost rows, and the exchange
    /// is kept: in the conversation (who said it), and as the expert's own episode.
    func talk(to spec: AgentSpec, _ said: String, about: [ObjectRecord], context: Context,
              sink: (TessRunEvent) -> Void) async -> TalkEnd
    {
        let text = said.isEmpty ? Self.openingAsk : said
        let claudeOn = flagOn() && door.asksClaude()
        let room = context.frame?.room.lowercased()
        var sitting = openSitting(with: spec, room: room)
        let policy = door.policy()

        let shown = brief(for: &sitting, about: about, context: context, policy: policy, onClaude: claudeOn)
        var message = [BrainContent.text(text)]
        if !shown.isEmpty {
            // Part of the message for good, not a fragment the Door adds: what was sent is never edited later.
            message.append(.text(shown.map(\.text).joined(separator: "\n")))
        }
        let askedAt = now()

        var read = RunProvenance(fragments: shown)
        if let earlier = sitting.read {
            read.read(earlier)
        }
        let child = roomRun(for: spec, read: read)
        let pack: Pack
        let messages: [BrainMessage]
        if claudeOn {
            pack = Pack(system: sitting.system, cacheAfter: [CacheMark(0, .oneHour), CacheMark(1, .fiveMinutes)],
                        tools: sitting.tools, fragments: [], handles: sitting.handles)
            messages = sitting.messages + [BrainMessage(.user, message)]
        } else {
            // The phone's own model has a small window and no tools: who it is, its memory, and this one question.
            pack = Pack(system: AgentContext.blocks(for: spec, engine: engine, policy: policy, now: now(),
                                                    calendar: calendar, direct: true),
                        cacheAfter: [], tools: [], fragments: [], handles: sitting.handles)
            messages = [BrainMessage(.user, message)]
        }
        let plan = !claudeOn ? RungPlan.deviceOnly : RungPlan.pick(text) == .open ? spec.open : spec.plain
        var state = TessRunState(startedAt: now(), askText: text, aboutIDs: about.map(\.id), messages: messages)
        let outcome = await child.rounds(&state, plan: plan, pack: pack, runID: state.id, sink: sink)
        if Task.isCancelled {
            return .phone("")
        }
        if child.handedOver {
            talkingTo = nil
            return .handed
        }
        keep(.user, text, about: about, at: askedAt)
        guard case let .reply(reply) = outcome else {
            if case let .phone(line) = outcome {
                return .phone(line)
            }
            return .phone(Self.noAnswer)
        }

        let at = now()
        keep(.tess, reply, about: about, at: at, speaker: spec.name)
        // As with a report to Tess: an answer made after a page is not kept, or the next talk would start from it.
        if child.lastRead?.hasUntrusted != true {
            AgentEpisodes(engine: engine).append(agent: spec.name, ask: text, report: reply, about: about,
                                                 lab: policy == .lab, at: at)
        }
        if claudeOn {
            sitting.messages = state.messages + [BrainMessage(.assistant, child.lastWords)]
            sitting.read = child.lastRead
        }
        sitting.lastAt = at
        self.sitting = sitting
        talkingTo = spec.name
        return .reply(reply)
    }

    /// The sitting to go on with, or a new one. A long quiet, another expert, a new policy, a cleared conversation or
    /// a sitting grown too long all start a new one.
    private func openSitting(with spec: AgentSpec, room: String?) -> RoomSitting {
        let policy = door.policy()
        if var open = sitting, open.spec == spec, open.policy == policy,
           now().timeIntervalSince(open.lastAt) < Self.sittingWindow, open.messages.count < Self.maxSittingMessages,
           conversation.hasTurn(by: spec.name, at: open.lastAt)
        {
            open.room = room
            return open
        }
        return RoomSitting(
            spec: spec, policy: policy, room: room,
            system: AgentContext.blocks(for: spec, engine: engine, policy: policy, now: now(), calendar: calendar,
                                        direct: true, expertise: policy == .lab),
            tools: Self.toolSpecs(only: spec.tools.filter { $0 != Self.askAgent }) + [Self.handToTessSpec],
            lastAt: now()
        )
    }

    /// What goes with one message: the time, where the person is, the things it is about, and what was said to Tess
    /// since this expert last heard from them.
    private func brief(for sitting: inout RoomSitting, about: [ObjectRecord], context: Context, policy: DoorPolicy,
                       onClaude: Bool) -> [PackFragment]
    {
        let plain = pack(about: [], screen: context.screen, withTools: false, frame: context.frame).fragments
        let format = Date.FormatStyle(date: .complete, time: .shortened, locale: Locale(identifier: "en_US"),
                                      calendar: calendar, timeZone: calendar.timeZone)
        var out = [PackFragment("Now: \(now().formatted(format))")] + plain
        if context.frame?.room.lowercased() == sitting.spec.title.lowercased() {
            out.append(PackFragment(Self.shortHere))
        }
        let facts = sendsRoomFacts ? roomFacts().fragments(for: sitting.spec) : []
        if facts != sitting.facts || !onClaude {
            sitting.facts = facts
            out += facts
        }
        for (object, line) in zip(
            about,
            pack(about: about, screen: nil, withTools: false).fragments.suffix(about.count)
        )
            where !object.isDeleted
        {
            let handle = sitting.handles.first { $0.value == object.id }?.key ?? "o\(sitting.handles.count + 1)"
            sitting.handles[handle] = object.id
            var line = line
            if let close = line.text.firstIndex(of: "]") {
                line.text = "[\(handle)" + line.text[close...]
            }
            out.append(line)
        }
        let since = sitting.messages.isEmpty ? now().addingTimeInterval(-Self.followUpWindow) : sitting.lastAt
        let withTess = conversation.withTess(since: since, everything: policy == .lab)
        if !withTess.isEmpty {
            out.append(PackFragment("Just before, with Tess:\n" + withTess.map {
                ($0.role == .user ? "They said: " : "Tess said: ") + $0.text
            }.joined(separator: "\n"), taint: policy == .lab ? .deviceOnly : .claudeSafe))
        }
        return out.filter { policy.allows($0, onClaude: onClaude) }
    }

    // MARK: What Tess is told

    /// The latest talks with the experts, for Tess's own pack: she knows they happened and what was said. The words
    /// come from the expert's episodes, so they keep the walls those have.
    func toldLine() -> PackFragment? {
        let spoken = conversation.expertTurns(since: now().addingTimeInterval(-Self.toldWindow))
        guard !spoken.isEmpty else { return nil }
        let episodes = AgentEpisodes(engine: engine)
        let format = Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "en_US"),
                                      calendar: calendar, timeZone: calendar.timeZone)
        let lines = spoken.suffix(Self.toldLimit).compactMap { turn -> String? in
            guard let spec = AgentRegistry(engine: engine).agent(turn.speaker, under: door.policy()),
                  let kept = episodes.recent(agent: turn.speaker, policy: door.policy(), limit: 50, now: now())
                      .last(where: { abs($0.at.timeIntervalSince(turn.at)) < 1 })
            else { return nil }
            return "\(kept.at.formatted(format)), to the \(spec.title): \(kept.ask)\nThe \(spec.title) said: \(kept.report)"
        }
        guard !lines.isEmpty else { return nil }
        return PackFragment("They also talked to your room experts directly (not to you):\n"
            + lines.joined(separator: "\n"), taint: .deviceOnly)
    }
}
