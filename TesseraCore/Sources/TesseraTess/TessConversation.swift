import Foundation
import TesseraCore

/// Her conversation (sheet 215 rev 5), on the phone only. One row per turn, written without ops (so never in the op
/// log,
/// sync, logs or analytics), kept seven days, and in no backup copy at all (the local one included, the iCloud copy, an
/// export): `Tess Turn` is a mirror class (`PrivateWords.mirrorClassKeys`).
///
/// The words are stored as they were said, so Claude gets them whole (his Oct 27 rule, `ClaudeSees`). What the phone
/// shows of a stored turn (`text(of:)`) is masked, by class and by words:
/// - a turn about money, health, body or calendar shows a placeholder;
/// - a turn about a private thing shows that thing's label only;
/// - walled words (a secret, money, a body fact, calories) show a placeholder;
/// - key-shaped words are never stored, so they go nowhere;
/// - an unsent draft is never stored: only a turn that was sent or said is handed to `append`.
///
/// Toward Claude, only under `asksClaude`, at most the last few turns. A masked turn goes in its own words, unless the
/// caller asks for the old walls (the strict policy). A cleared conversation sends nothing. It appears in no widget,
/// Lock Screen, notice, Spotlight, Siri suggestion or Handoff (a test scans).
@MainActor
public struct TessConversation {
    public enum Role: String, Sendable {
        case user, tess
    }

    /// What Claude may be given: a role and plain words.
    public struct Turn: Equatable, Sendable {
        public let role: Role
        public let text: String
    }

    public static let keepDays = 7
    /// Shown in place of walled words or a thing that is not to be named, and stored in place of a key.
    public static let placeholder = "Something private"
    /// The receipt for Clear: plain, and there is no Undo.
    public static let clearedLine = "Cleared"
    public static let claudeTurnLimit = 4

    public let store: ObjectStore
    public let classes: [SystemCatalog.Key: ClassDef]

    public init(store: ObjectStore, classes: [SystemCatalog.Key: ClassDef]) {
        self.store = store
        self.classes = classes
    }

    // MARK: Reading

    /// Every live turn, oldest first.
    public func turns() -> [ObjectRecord] {
        guard let turnClass = classes[.tessTurn] else { return [] }
        return store.objects(of: turnClass).filter { !$0.isDeleted }.sorted { $0.createdAt < $1.createdAt }
    }

    public var count: Int {
        turns().count
    }

    /// What the phone shows of a turn: its words, or the mask of a held-back one.
    public func text(of turn: ObjectRecord) -> String {
        guard isHeldBack(turn) else { return words(of: turn) }
        let about = about(turn)
        guard !about.contains(where: { TessAskRouter.isUnnameable($0, classes: classes) }) else {
            return Self.placeholder
        }
        return about.lazy.compactMap { ObjectPrivacy.shownLabel(of: $0, in: store, classes: classes) }.first
            ?? Self.placeholder
    }

    /// The words as they were said, for Claude only: never for a screen, a widget, a log or a copy.
    func words(of turn: ObjectRecord) -> String {
        store.value("text", of: turn)?.stringValue ?? ""
    }

    public func role(of turn: ObjectRecord) -> Role {
        store.value("role", of: turn)?.stringValue.flatMap(Role.init(rawValue:)) ?? .tess
    }

    /// How a turn an expert said is marked in its role ("expert:Training"). A build that doesn't know the mark reads
    /// the turn as hers.
    static let expertPrefix = "expert:"

    /// The room expert that said this turn ("Training"), or nil when it was him or Tess.
    public func speaker(of turn: ObjectRecord) -> String? {
        guard let role = store.value("role", of: turn)?.stringValue, role.hasPrefix(Self.expertPrefix) else {
            return nil
        }
        return String(role.dropFirst(Self.expertPrefix.count))
    }

    /// What an expert said since `date`, oldest first: who, and when.
    func expertTurns(since date: Date) -> [(speaker: String, at: Date)] {
        turns().compactMap { turn in
            guard turn.createdAt >= date, let speaker = speaker(of: turn) else { return nil }
            return (speaker, turn.createdAt)
        }
    }

    func hasTurn(by speaker: String, at date: Date) -> Bool {
        turns().contains { self.speaker(of: $0) == speaker && abs($0.createdAt.timeIntervalSince(date)) < 1 }
    }

    /// The turns that were between him and Tess: an expert's answer and the question it answered are left out, so she
    /// never takes an expert's words for her own.
    func tessTurns() -> [ObjectRecord] {
        let all = turns()
        return all.indices.filter { index in
            if speaker(of: all[index]) != nil {
                return false
            }
            let answeredByExpert = index + 1 < all.count && speaker(of: all[index + 1]) != nil
            return !(role(of: all[index]) == .user && answeredByExpert)
        }.map { all[$0] }
    }

    /// The last exchange with Tess after `date`, for an expert who is asked next: in his own words, by the same
    /// rule as her history (`mayGo`).
    func withTess(since date: Date, everything: Bool) -> [Turn] {
        tessTurns().filter { $0.createdAt > date && mayGo($0, everything: everything) }.suffix(2)
            .map { Turn(role: role(of: $0), text: words(of: $0)) }
    }

    /// Whether the phone shows a mask in place of this turn's words.
    public func isHeldBack(_ turn: ObjectRecord) -> Bool {
        store.value("held", of: turn) == .bool(true)
    }

    /// The objects a turn named, still live.
    public func about(_ turn: ObjectRecord) -> [ObjectRecord] {
        store.linkedObjects("about", of: turn).filter { !$0.isDeleted }
    }

    /// Her last turn as the opener needs it: when, and the ids of what it named (a deleted thing included, so a
    /// deletion
    /// counts as a change). No words leave this function.
    public func lastTessTurn() -> TessLastTurn? {
        guard let turn = turns().last(where: { role(of: $0) == .tess }) else { return nil }
        let field = classes[.tessTurn].flatMap { ClassResolver.field("about", of: $0) }
        let ids = (turn.outgoingLinks ?? []).filter { $0.fieldID == field?.id }.compactMap { $0.toObject?.id }
        return TessLastTurn(at: turn.createdAt, about: ids)
    }

    // MARK: Writing

    /// Writes one turn. `about` is what the turn is about (an object he dragged her onto, a thing she named). Returns
    /// nil when the catalog has no turn class. The words are stored as said, except a key's; `held` marks a turn the
    /// phone shows masked. `speaker` is the room expert that said it, when it wasn't Tess.
    @discardableResult
    public func append(role: Role, text: String, about: [ObjectRecord] = [], at date: Date = .now,
                       speaker: String? = nil) -> ObjectRecord?
    {
        guard let turnClass = classes[.tessTurn] else { return nil }
        expire(now: date)
        var stored = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if stored.isEmpty || looksLikeClaudeKey(stored) {
            stored = Self.placeholder
        }
        let held = stored == Self.placeholder || isWalled(stored) || about.contains {
            TessAskRouter.isUnnameable($0, classes: classes)
                || ObjectPrivacy.shownLabel(of: $0, in: store, classes: classes) != nil
        }
        guard let row = try? store.create(turnClass, title: "") else { return nil }
        row.createdAt = date
        try? store.set("role", to: .text(speaker.map { Self.expertPrefix + $0 } ?? role.rawValue), on: row)
        try? store.set("text", to: .text(stored), on: row)
        try? store.set("at", to: .date(date), on: row)
        try? store.set("held", to: .bool(held), on: row)
        let named = about.filter { !$0.isDeleted }
        if !named.isEmpty {
            try? store.setLinks("about", on: row, to: named)
        }
        return row
    }

    private func isWalled(_ words: String) -> Bool {
        SecretWords.mentions(words) || ObjectPrivacy.containsPrivateWord(words, in: store)
            || PrivateFacts.isWalled(words, lastWeightKg: BodyWeight.lastKg(in: store))
            || PrivateFacts.isCalorieShaped(words)
    }

    // MARK: Toward Claude

    /// The last few turns between him and Tess Claude may be given: only with `asksClaude`, nothing after a clear. Each
    /// goes in its own
    /// words; with `everything` off (the strict policy, or `ClaudeSees.everything` off) a held-back one stays here.
    public func forClaude(asksClaude: Bool, limit: Int = TessConversation.claudeTurnLimit,
                          everything: Bool = true) -> [Turn]
    {
        guard asksClaude, limit > 0 else { return [] }
        return tessTurns().suffix(limit).filter { mayGo($0, everything: everything) }
            .map { Turn(role: role(of: $0), text: words(of: $0)) }
    }

    /// Whether a turn may go to Claude. One whose words were not kept (a key, or a turn from a build that stored the
    /// mask) has nothing to send.
    func mayGo(_ turn: ObjectRecord, everything: Bool) -> Bool {
        guard isHeldBack(turn) else { return true }
        return everything && ClaudeSees.everything && words(of: turn) != Self.placeholder
    }

    // MARK: Keeping and clearing

    /// Removes turns older than seven days. Called when the app launches and before every write.
    @discardableResult
    public func expire(now: Date = .now) -> Int {
        var removed = 0
        for turn in turns() where now.timeIntervalSince(turn.createdAt) > Double(Self.keepDays) * 86400 {
            store.context.delete(turn)
            removed += 1
        }
        if removed > 0 {
            store.save()
            store.context.scrubLog()
        }
        return removed
    }

    /// Clear: every turn is erased for good (no Undo, no op).
    @discardableResult
    public func clear() -> String {
        for turn in turns() {
            store.context.delete(turn)
        }
        store.save()
        store.context.scrubLog()
        return Self.clearedLine
    }
}
