import SwiftUI
import TesseraCore

/// What he types or taps in the Purse, done: one record and one Undo each, said back with the thing first and no
/// figure. A sentence is read on the phone (`PurseReader`); what it can't read is a plain spend ("12.40 lunch").
@MainActor
enum PurseSay {
    /// What the field asks for, by the word he tapped.
    enum Asking: String {
        case spend, bill, saving, debt, index, payment

        var title: String {
            switch self {
            case .spend: "Log a spend or pay"
            case .bill: "Add a bill"
            case .saving: "Save for something"
            case .debt: "Add what you owe"
            case .index: "Follow something"
            case .payment: "Log a payment"
            }
        }

        /// How to say it, in words he can copy.
        var example: String {
            switch self {
            case .spend: "12.40 lunch, or got paid 2150"
            case .bill: "Rent 1450 on the 1st"
            case .saving: "Save 900 for a bike by May"
            case .debt: "I owe 3000 on the car, 200 a month"
            case .index: "Track coffee"
            case .payment: "Paid 50 on the car"
            }
        }
    }

    /// True when the sentence was a pay, a bill, a debt, a goal or something to follow, or a question about one.
    static func hear(_ draft: String, model: AppModel, reduceMotion: Bool) -> Bool {
        let plan = MoneyPlan(store: model.store, classes: model.classes, now: AppClock.now)
        guard let said = PurseReader(plan: plan, inPurse: true).read(draft) else { return false }
        if case let .ask(line) = said {
            TessVoice.shared.say(line)
            return true
        }
        finish(model: model, reduceMotion: reduceMotion) { try said.perform(by: .user, engine: model.engine) }
        return true
    }

    /// When something was last marked paid here. The word under his finger turns to the next bill or the next month at
    /// once, so a tap that follows straight after is the same tap twice and pays nothing.
    private static var lastPaid = ContinuousClock.now - .seconds(60)
    static let sameTap = Duration.seconds(1)

    /// What to ask before paying something he paid a moment ago: "Pay Water for Jan 31 too?"
    struct Again: Equatable {
        let id: UUID
        let title: String
        let yes: String
    }

    /// The bill or the debt's payment went out: the late day first, else the next one owed, or no day at all for a debt
    /// without one. One he paid just now is not paid again without a yes (`isSure`): it comes back, to ask about.
    @discardableResult
    static func paid(_ id: UUID, model: AppModel, reduceMotion: Bool, isSure: Bool = false) -> Again? {
        guard isSure || ContinuousClock.now - lastPaid > sameTap else { return nil }
        let plan = MoneyPlan(store: model.store, classes: model.classes, now: AppClock.now)
        guard let due = plan.bills().first(where: { $0.id == id }) else {
            guard let debt = plan.undated(id) else {
                TessVoice.shared.say("Nothing is owed there now")
                return nil
            }
            guard isSure || !plan.wasPaidToday(id) else {
                return Again(id: id, title: "Pay \(debt.name) again?", yes: "Pay again")
            }
            lastPaid = .now
            finish(model: model, reduceMotion: reduceMotion) {
                try model.engine.perform(PayDebt(debt: id), by: .user).record
            }
            return nil
        }
        guard isSure || !plan.wasJustPaid(due) else {
            let day = PursePages.shortDate(due.due, calendar: .current)
            return Again(id: id, title: "Pay \(due.name) for \(day) too?", yes: "Pay early")
        }
        lastPaid = .now
        finish(model: model, reduceMotion: reduceMotion) {
            switch due.kind {
            case .bill: try model.engine.perform(PayBill(bill: id, due: due.due), by: .user).record
            case .debt: try model.engine.perform(PayDebt(debt: id, due: due.due), by: .user).record
            }
        }
        return nil
    }

    /// Whether something is still owed on a bill or a debt, so its page has more to say.
    static func isOwed(_ item: String?, model: AppModel?) -> Bool {
        guard let model, let id = item.flatMap(UUID.init(uuidString:)) else { return false }
        let plan = MoneyPlan(store: model.store, classes: model.classes, now: AppClock.now)
        return plan.bills().contains { $0.id == id } || plan.undated(id) != nil
    }

    static func stop(_ id: UUID, model: AppModel, reduceMotion: Bool) {
        finish(model: model, reduceMotion: reduceMotion) {
            try model.engine.perform(StopBill(bill: id), by: .user).record
        }
    }

    /// Something that comes every month becomes a bill, on its usual day.
    static func keep(_ id: String, model: AppModel, reduceMotion: Bool) {
        let plan = MoneyPlan(store: model.store, classes: model.classes, now: AppClock.now)
        guard let found = plan.repeating().first(where: { PursePages.id(of: $0) == id }) else { return }
        finish(model: model, reduceMotion: reduceMotion) {
            try model.engine.perform(AddBill(name: found.name, amount: "\(found.amount)", day: found.day,
                                             currency: found.currency), by: .user).record
        }
    }

    private static func finish(model: AppModel, reduceMotion: Bool, _ act: () throws -> OpRecord?) {
        let record: OpRecord
        do {
            guard let made = try act() else { return }
            record = made
        } catch let ActionError.invalidArguments(_, reason) {
            // Its own words, as in the Bar: trying a month already paid again would change nothing.
            TessVoice.shared.say("Didn't save that. \(reason.prefix(1).uppercased() + reason.dropFirst())")
            return
        } catch {
            TessVoice.shared.say("Didn't save that. Try again")
            return
        }
        withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) { model.touch() }
        // Pay's own receipt carries its amount; said here it stays quiet like the rest.
        let line = record.action == LogInflow.descriptor.name ? "Pay, logged" : record.receipt ?? "Saved"
        TessVoice.shared.say(line, undo: record, holds: .seconds(10))
    }
}
