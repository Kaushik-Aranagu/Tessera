import Foundation
import TesseraCore

/// What fills the Purse, said anywhere: pay, a bill, a payment, a debt, a goal (`PurseReader` in TesseraCore reads
/// it, on the phone only). The live workout has read the phrase before this, and a sentence that doesn't say it is
/// money keeps its own reading.
extension TessGrammar {
    func parsePurse(_ phrase: String, context: TessContext) -> Parse? {
        // A set in focus owns its numbers; "paid rent" said between sets still counts.
        let plan = MoneyPlan(store: store, classes: classes, now: context.now, calendar: context.calendar)
        return PurseReader(plan: plan, inPurse: false).read(phrase).map(Parse.purse)
    }
}

extension PurseSaid {
    /// What is said back where the amount must not show (Home, the bar): the thing first, never a figure.
    @MainActor
    func quietLine(for record: OpRecord?) -> String {
        switch self {
        case .pay: "Pay, logged"
        case let .ask(line): line
        default: record?.receipt ?? "Money, noted"
        }
    }

    var actionName: String {
        switch self {
        case .pay: "logInflow"
        case .bill: "addBill"
        case .billChange: "editBill"
        case .billPaid: "payBill"
        case .billStops: "stopBill"
        case .debt: "addDebt"
        case .debtChange: "editDebt"
        case .debtPaid: "payDebt"
        case .saving: "startSaving"
        case .savingChange: "setSavingGoal"
        case .follow: "makeIndex"
        case .ask: "ask"
        }
    }

    /// The Home receipt before anything is written: no name, since it can't be checked for a private word yet.
    var routedReceipt: String {
        switch self {
        case .pay: "Pay, logged"
        case .bill, .billChange, .billStops: "Bill, noted"
        case .billPaid: "Bill, paid"
        case .debt, .debtChange: "What you owe, noted"
        case .debtPaid: "Payment, logged"
        case .saving, .savingChange: "Goal, set"
        case .follow: "Following it"
        case let .ask(line): line
        }
    }
}
