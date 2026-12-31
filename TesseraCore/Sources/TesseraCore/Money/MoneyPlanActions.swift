import Foundation

// Bills, saving goals, debts and his own indices (Purse checklist, sheets 279 and 284): the actions. None is offered to
// a model. Each is one op with one Undo, and its summary is generic, so no name or amount lands in the op log's words;
// the receipt, on screen only, says the name. Every amount is typed digits, never a Double.

enum MoneyPlanRules {
    /// A name he gave, or nil when it can't be one.
    static func name(_ text: String) -> String? {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 60, !looksLikeClaudeKey(name),
              !SecretWords.mentions(name) else { return nil }
        return name
    }

    static func refused(_ action: ActionDescriptor, _ reason: String) -> ActionError {
        .invalidArguments(action: action.name, reason: reason)
    }

    static func checkedName(_ text: String, _ action: ActionDescriptor) throws -> String {
        guard let name = name(text) else { throw refused(action, "that can't be a name here") }
        return name
    }

    /// The digits as stored: "1,450.00" is kept as "1450".
    static func amount(_ typed: String, _ action: ActionDescriptor, orZero: Bool = false) throws -> String {
        if orZero, typed.wholeMatch(of: /\s*0+(?:\.0+)?\s*/) != nil {
            return "0"
        }
        guard let value = PoolRules.positive(typed)
        else { throw refused(action, "the amount must be a positive number") }
        return digits(value)
    }

    static func digits(_ value: Decimal) -> String {
        NSDecimalNumber(decimal: PoolMath.rounded(value, places: 2)).stringValue
    }

    static func day(_ day: Int, _ action: ActionDescriptor) throws -> FieldValue {
        guard (1 ... 31).contains(day) else { throw refused(action, "the day is 1 to 31") }
        return .number(Double(day))
    }

    static func code(_ currency: String?, _ action: ActionDescriptor) throws -> String {
        let code = PoolRules.currencyCode(currency)
        guard PoolRules.isCode(code) else { throw refused(action, "that isn't a currency code") }
        return code
    }

    /// A name as the Purse says it: his word, or the private label when it is walled.
    @MainActor
    static func shown(_ object: ObjectRecord, _ label: String, in store: ObjectStore) -> String {
        ObjectPrivacy.isPrivateWord(object.title, in: store) ? label : object.title
    }

    /// What a payment pays, and with what.
    struct Payment {
        /// The spend's link to what it paid: "bill" or "debt".
        let field: String
        /// A spend he already logged; nil logs a new one.
        let spend: UUID?
        let amount: String
        let currency: String
        let pool: UUID?
        let moment: Date
    }

    /// The spend a payment makes, or the one he already logged, marked as paying `owner`.
    @MainActor
    static func pay(_ owner: ObjectRecord, _ payment: Payment, in transaction: inout Transaction,
                    action: ActionDescriptor) throws -> ObjectRecord
    {
        let row: ObjectRecord
        if let spend = payment.spend {
            row = try transaction.object(spend, is: .spend)
            guard transaction.store.linkedObjects("bill", of: row).isEmpty,
                  transaction.store.linkedObjects("debt", of: row).isEmpty
            else { throw refused(action, "that spend already paid something") }
            guard PoolRules.currencyCode(transaction.store.value("currency", of: row)?.stringValue) == payment.currency
            else { throw refused(action, "that spend is in another currency") }
        } else {
            // The typed digits are the money; the Double beside them is the field every spend has.
            let value = NSDecimalNumber(decimal: PoolBook.decimal(payment.amount)).doubleValue
            row = try LogSpend(amount: value, typed: payment.amount, currency: payment.currency, note: owner.title,
                               spentAt: payment.moment, pool: payment.pool).apply(&transaction)
        }
        try transaction.setLinks(payment.field, on: row, to: [owner])
        return row
    }
}

// MARK: - Bills

/// Adds a bill: a name, an amount and the day of the month it is due.
public struct AddBill: EngineAction {
    public static let descriptor = ActionDescriptor(
        name: "addBill", summary: "Add a monthly bill",
        parameters: [
            .init("name", .string, "What it is, e.g. Rent"), .init("amount", .string, "The amount, e.g. 1450"),
            .init("day", .integer, "The day of the month, 1 to 31"),
            .init("currency", .string, "ISO code; USD if not said", required: false),
            .init("pool", .object, "The pool it is paid from", required: false),
            .init("from", .date, "The first day it can be due; today when left out", required: false),
        ], isOfferedToModel: false
    )

    public var name: String
    public var amount: String
    public var day: Int
    public var currency: String?
    public var pool: UUID?
    public var from: Date?

    public init(name: String, amount: String, day: Int, currency: String? = nil, pool: UUID? = nil, from: Date? = nil) {
        self.name = name
        self.amount = amount
        self.day = day
        self.currency = currency
        self.pool = pool
        self.from = from
    }

    public func apply(_ transaction: inout Transaction) throws -> ObjectRecord {
        let name = try MoneyPlanRules.checkedName(name, Self.descriptor)
        let amount = try MoneyPlanRules.amount(amount, Self.descriptor)
        let day = try MoneyPlanRules.day(day, Self.descriptor)
        let source = try pool.map { try transaction.object($0, is: .pool) }
        let held = source.map { PoolRules.code(of: $0, in: transaction.store) }
        let code = try MoneyPlanRules.code(currency ?? held, Self.descriptor)
        if let held, held != code {
            throw PoolRules.mismatch(Self.descriptor.name, holds: held)
        }
        let bill = try transaction.create(transaction.classDef(.bill), title: name)
        try transaction.set("amountTyped", to: .text(amount), on: bill)
        try transaction.set("currency", to: .text(code), on: bill)
        try transaction.set("day", to: day, on: bill)
        try transaction.set("startsAt", to: .date(from ?? transaction.now), on: bill)
        if let source {
            try transaction.setLinks("pool", on: bill, to: [source])
        }
        return bill
    }

    public func summary(in _: ObjectStore) -> String {
        "New bill"
    }

    public func receipt(in store: ObjectStore, output bill: ObjectRecord) -> String? {
        "\(MoneyPlanRules.shown(bill, ObjectPrivacy.billLabel, in: store)), added"
    }

    public func receipt(in _: ObjectStore) -> String? {
        nil
    }
}

/// Changes a bill's name, amount or day. What was already paid keeps its own amount.
public struct EditBill: EngineAction {
    public static let descriptor = ActionDescriptor(
        name: "editBill", summary: "Change a bill",
        parameters: [
            .init("bill", .object, "The bill"), .init("name", .string, "Its new name", required: false),
            .init("amount", .string, "Its new amount", required: false),
            .init("day", .integer, "Its new day, 1 to 31", required: false),
        ], isOfferedToModel: false
    )

    public var bill: UUID
    public var name: String?
    public var amount: String?
    public var day: Int?

    public init(bill: UUID, name: String? = nil, amount: String? = nil, day: Int? = nil) {
        self.bill = bill
        self.name = name
        self.amount = amount
        self.day = day
    }

    public func apply(_ transaction: inout Transaction) throws {
        let target = try transaction.object(bill, is: .bill)
        let newName = try name.map { try MoneyPlanRules.checkedName($0, Self.descriptor) }
        let newAmount = try amount.map { try MoneyPlanRules.amount($0, Self.descriptor) }
        let newDay = try day.map { try MoneyPlanRules.day($0, Self.descriptor) }
        if let newName {
            transaction.setTitle(newName, on: target)
        }
        if let newAmount {
            try transaction.set("amountTyped", to: .text(newAmount), on: target)
        }
        if let newDay {
            try transaction.set("day", to: newDay, on: target)
        }
    }

    public func summary(in _: ObjectStore) -> String {
        "Bill changed"
    }

    public func receipt(in store: ObjectStore) -> String? {
        store.object(id: bill).map { "\(MoneyPlanRules.shown($0, ObjectPrivacy.billLabel, in: store)), changed" }
    }
}

/// Stops a bill from today: it is no longer due, and what it paid stays in the ledger.
public struct StopBill: EngineAction {
    public static let descriptor = ActionDescriptor(
        name: "stopBill", summary: "Stop a bill", parameters: [.init("bill", .object, "The bill")],
        isOfferedToModel: false
    )

    public var bill: UUID

    public init(bill: UUID) {
        self.bill = bill
    }

    public func apply(_ transaction: inout Transaction) throws {
        let target = try transaction.object(bill, is: .bill)
        try transaction.set("endedAt", to: .date(transaction.now), on: target)
    }

    public func summary(in _: ObjectStore) -> String {
        "Bill stopped"
    }

    public func receipt(in store: ObjectStore) -> String? {
        store.object(id: bill).map { "\(MoneyPlanRules.shown($0, ObjectPrivacy.billLabel, in: store)), stopped" }
    }
}

/// Pays a bill once: logs the spend it is, or marks a spend he already logged. Undo takes the spend back, and the bill
/// is owed again. It pays the first due day of the month still owed (else the next one); a due day is paid once.
public struct PayBill: EngineAction {
    public static let descriptor = ActionDescriptor(
        name: "payBill", summary: "Mark a bill paid",
        parameters: [
            .init("bill", .object, "The bill"),
            .init("amount", .string, "What it came to, when not the usual", required: false),
            .init("spend", .object, "A spend already logged that paid it", required: false),
            .init("at", .date, "When; defaults to now", required: false),
            .init("due", .date, "The due day it pays; the first one owed when left out", required: false),
        ], isOfferedToModel: false
    )

    public var bill: UUID
    public var amount: String?
    public var spend: UUID?
    public var at: Date?
    public var due: Date?

    public init(bill: UUID, amount: String? = nil, spend: UUID? = nil, at: Date? = nil, due: Date? = nil) {
        self.bill = bill
        self.amount = amount
        self.spend = spend
        self.at = at
        self.due = due
    }

    public func apply(_ transaction: inout Transaction) throws -> ObjectRecord {
        let target = try transaction.object(bill, is: .bill)
        let when = at ?? transaction.now
        let store = transaction.store
        let plan = MoneyPlan(store: store, classes: transaction.classes, now: when, calendar: transaction.calendar)
        let owed: MoneyPlan.Due? = if let due {
            plan.dues(monthOf: due).first { $0.id == target.id && !$0.isPaid }
        } else {
            (plan.dues(monthOf: when) + plan.dues(monthOf: plan.month(after: when)))
                .first { $0.id == target.id && !$0.isPaid }
                // Both already paid: the first day after them, as `bills` shows it. Never for a day he named: rent said
                // to be paid on September 28, with that month paid, says nothing about January.
                ?? (at == nil ? plan.nextOwed().first { $0.id == target.id } : nil)
        }
        guard let owed else {
            let today = MoneyPlan(store: store, classes: transaction.classes, now: transaction.now,
                                  calendar: transaction.calendar)
            throw MoneyPlanRules.refused(Self.descriptor, today.whyNotOwed(target.id, for: due ?? when))
        }
        let typed = try amount.map { try MoneyPlanRules.amount($0, Self.descriptor) }
            ?? MoneyPlanRules.digits(owed.amount)
        let row = try MoneyPlanRules.pay(target, .init(
            field: "bill", spend: spend, amount: typed, currency: owed.currency,
            pool: store.linkedObjects("pool", of: target).first.flatMap { $0.isDeleted ? nil : $0.id }, moment: when
        ), in: &transaction, action: Self.descriptor)
        try transaction.set("billDue", to: .date(owed.due), on: row)
        return row
    }

    public func summary(in _: ObjectStore) -> String {
        "Bill paid"
    }

    public func receipt(in store: ObjectStore) -> String? {
        store.object(id: bill).map { "\(MoneyPlanRules.shown($0, ObjectPrivacy.billLabel, in: store)), paid" }
    }
}

// MARK: - Saving

/// Sets a saving pool's goal: how much, by when, and what goes in each month. Leaving the target out clears the goal.
/// The plan starts from what the pool holds now; changing only the monthly amount keeps the plan's start.
public struct SetSavingGoal: EngineAction {
    public static let descriptor = ActionDescriptor(
        name: "setSavingGoal", summary: "Set a saving goal",
        parameters: [
            .init("pool", .object, "The saving pool"),
            .init("target", .string, "How much, e.g. 5000; left out clears the goal", required: false),
            .init("by", .date, "By when", required: false),
            .init("monthly", .string, "What goes in each month", required: false),
            .init("day", .integer, "On which day of the month, 1 to 31", required: false),
            .init("from", .date, "When the plan began; today when left out", required: false),
        ], isOfferedToModel: false
    )

    public var pool: UUID
    public var target: String?
    public var by: Date? // swiftlint:disable:this identifier_name
    public var monthly: String?
    public var day: Int?
    public var from: Date?

    // swiftlint:disable:next identifier_name
    public init(pool: UUID, target: String? = nil, by: Date? = nil, monthly: String? = nil, day: Int? = nil,
                from: Date? = nil)
    {
        self.pool = pool
        self.target = target
        self.by = by
        self.monthly = monthly
        self.day = day
        self.from = from
    }

    public func apply(_ transaction: inout Transaction) throws {
        let action = Self.descriptor
        let object = try transaction.object(pool, is: .pool)
        let store = transaction.store
        guard store.value("poolKind", of: object)?.stringValue == "saving" else {
            throw MoneyPlanRules.refused(action, "a goal sits on a saving pool")
        }
        let goal = try target.map { try MoneyPlanRules.amount($0, action) }
        let began = from ?? transaction.now
        if let by, by <= began {
            throw MoneyPlanRules.refused(action, "the goal's date must be ahead")
        }
        let add = try monthly.map { try MoneyPlanRules.amount($0, action) }
        let addDay = try day.map { try MoneyPlanRules.day($0, action) }
        let moved = store.value("goalTyped", of: object)?.stringValue != goal
            || store.value("goalBy", of: object)?.dateValue != by || from != nil
        if moved {
            let held = PoolBook(store: store, classes: transaction.classes).balance(of: object, at: began)
            try transaction.set("goalTyped", to: goal.map(FieldValue.text), on: object)
            try transaction.set("goalBy", to: goal == nil ? nil : by.map(FieldValue.date), on: object)
            try transaction.set("goalFromTyped", to: goal == nil ? nil : .text(MoneyPlanRules.digits(held)),
                                on: object)
            try transaction.set("goalSetAt", to: goal == nil ? nil : .date(began), on: object)
        }
        try transaction.set("monthlyTyped", to: goal == nil ? nil : add.map(FieldValue.text), on: object)
        try transaction.set("monthlyDay", to: goal == nil ? nil : addDay, on: object)
    }

    public func summary(in _: ObjectStore) -> String {
        target == nil ? "Saving goal cleared" : "Saving goal set"
    }

    public func receipt(in store: ObjectStore) -> String? {
        store.object(id: pool).map { "\(PoolRules.shown($0, in: store)), goal \(target == nil ? "cleared" : "set")" }
    }
}

// MARK: - Debts

/// Adds a debt: what is owed now, what goes out each month and when it ends.
public struct AddDebt: EngineAction {
    public static let descriptor = ActionDescriptor(
        name: "addDebt", summary: "Add a debt",
        parameters: [
            .init("name", .string, "What it is, e.g. Car loan"), .init("balance", .string, "What is owed, e.g. 6200"),
            .init("monthly", .string, "The monthly payment", required: false),
            .init("day", .integer, "The day it goes out, 1 to 31", required: false),
            .init("endsOn", .date, "When it is paid off", required: false),
            .init("currency", .string, "ISO code; USD if not said", required: false),
            .init("paidInFull", .boolean, "A card paid in full each month", required: false),
            .init("from", .date, "When that balance was true; now when left out", required: false),
        ], isOfferedToModel: false
    )

    public var name: String
    public var balance: String
    public var monthly: String?
    public var day: Int?
    public var endsOn: Date?
    public var currency: String?
    public var paidInFull: Bool?
    public var from: Date?

    public init(name: String, balance: String, monthly: String? = nil, day: Int? = nil, endsOn: Date? = nil,
                currency: String? = nil, paidInFull: Bool? = nil, from: Date? = nil)
    {
        self.name = name
        self.balance = balance
        self.monthly = monthly
        self.day = day
        self.endsOn = endsOn
        self.currency = currency
        self.paidInFull = paidInFull
        self.from = from
    }

    public func apply(_ transaction: inout Transaction) throws -> ObjectRecord {
        let action = Self.descriptor
        let name = try MoneyPlanRules.checkedName(name, action)
        let balance = try MoneyPlanRules.amount(balance, action, orZero: true)
        let monthly = try monthly.map { try MoneyPlanRules.amount($0, action) }
        let day = try day.map { try MoneyPlanRules.day($0, action) }
        let code = try MoneyPlanRules.code(currency, action)
        let began = from ?? transaction.now
        if let endsOn, endsOn <= began {
            throw MoneyPlanRules.refused(action, "the end must be ahead")
        }
        let debt = try transaction.create(transaction.classDef(.debt), title: name)
        for key in ["balanceTyped", "startTyped"] {
            try transaction.set(key, to: .text(balance), on: debt)
        }
        for key in ["balanceAt", "startedAt"] {
            try transaction.set(key, to: .date(began), on: debt)
        }
        try transaction.set("monthlyTyped", to: monthly.map(FieldValue.text), on: debt)
        try transaction.set("day", to: day, on: debt)
        try transaction.set("endsOn", to: endsOn.map(FieldValue.date), on: debt)
        try transaction.set("currency", to: .text(code), on: debt)
        try transaction.set("paidInFull", to: .bool(paidInFull ?? false), on: debt)
        return debt
    }

    public func summary(in _: ObjectStore) -> String {
        "New debt"
    }

    public func receipt(in store: ObjectStore, output debt: ObjectRecord) -> String? {
        "\(MoneyPlanRules.shown(debt, ObjectPrivacy.debtLabel, in: store)), added"
    }

    public func receipt(in _: ObjectStore) -> String? {
        nil
    }
}

/// Changes a debt. A new balance is what his statement says today, and payments count down from there.
public struct EditDebt: EngineAction {
    public static let descriptor = ActionDescriptor(
        name: "editDebt", summary: "Change a debt",
        parameters: [
            .init("debt", .object, "The debt"), .init("name", .string, "Its new name", required: false),
            .init("balance", .string, "What is owed now", required: false),
            .init("monthly", .string, "The monthly payment", required: false),
            .init("day", .integer, "The day it goes out, 1 to 31", required: false),
            .init("endsOn", .date, "When it is paid off", required: false),
        ], isOfferedToModel: false
    )

    public var debt: UUID
    public var name: String?
    public var balance: String?
    public var monthly: String?
    public var day: Int?
    public var endsOn: Date?

    public init(debt: UUID, name: String? = nil, balance: String? = nil, monthly: String? = nil, day: Int? = nil,
                endsOn: Date? = nil)
    {
        self.debt = debt
        self.name = name
        self.balance = balance
        self.monthly = monthly
        self.day = day
        self.endsOn = endsOn
    }

    public func apply(_ transaction: inout Transaction) throws {
        let action = Self.descriptor
        let target = try transaction.object(debt, is: .debt)
        let newName = try name.map { try MoneyPlanRules.checkedName($0, action) }
        let newBalance = try balance.map { try MoneyPlanRules.amount($0, action, orZero: true) }
        let newMonthly = try monthly.map { try MoneyPlanRules.amount($0, action) }
        let newDay = try day.map { try MoneyPlanRules.day($0, action) }
        if let endsOn, endsOn <= transaction.now {
            throw MoneyPlanRules.refused(action, "the end must be ahead")
        }
        if let newName {
            transaction.setTitle(newName, on: target)
        }
        if let newBalance {
            try transaction.set("balanceTyped", to: .text(newBalance), on: target)
            try transaction.set("balanceAt", to: .date(transaction.now), on: target)
        }
        if let newMonthly {
            try transaction.set("monthlyTyped", to: .text(newMonthly), on: target)
        }
        if let newDay {
            try transaction.set("day", to: newDay, on: target)
        }
        if let endsOn {
            try transaction.set("endsOn", to: .date(endsOn), on: target)
        }
    }

    public func summary(in _: ObjectStore) -> String {
        "Debt changed"
    }

    public func receipt(in store: ObjectStore) -> String? {
        store.object(id: debt).map { "\(MoneyPlanRules.shown($0, ObjectPrivacy.debtLabel, in: store)), changed" }
    }
}

/// Pays toward a debt: logs the spend, or marks one he already logged. The balance falls by it; Undo brings both back.
public struct PayDebt: EngineAction {
    public static let descriptor = ActionDescriptor(
        name: "payDebt", summary: "Pay toward a debt",
        parameters: [
            .init("debt", .object, "The debt"),
            .init("amount", .string, "How much; the monthly payment when left out", required: false),
            .init("spend", .object, "A spend already logged that paid it", required: false),
            .init("pool", .object, "The pool it came out of", required: false),
            .init("at", .date, "When; defaults to now", required: false),
            .init("due", .date, "The due day it pays; when left out it counts for the month it was paid in",
                  required: false),
        ], isOfferedToModel: false
    )

    public var debt: UUID
    public var amount: String?
    public var spend: UUID?
    public var pool: UUID?
    public var at: Date?
    public var due: Date?

    public init(debt: UUID, amount: String? = nil, spend: UUID? = nil, pool: UUID? = nil, at: Date? = nil,
                due: Date? = nil)
    {
        self.due = due
        self.debt = debt
        self.amount = amount
        self.spend = spend
        self.pool = pool
        self.at = at
    }

    public func apply(_ transaction: inout Transaction) throws -> ObjectRecord {
        let target = try transaction.object(debt, is: .debt)
        let store = transaction.store
        let usual = store.value("monthlyTyped", of: target)?.stringValue
        guard spend != nil || amount != nil || usual != nil else {
            throw MoneyPlanRules.refused(Self.descriptor, "how much was it?")
        }
        let typed = try (amount ?? usual).map { try MoneyPlanRules.amount($0, Self.descriptor) } ?? "0"
        let row = try MoneyPlanRules.pay(target, .init(
            field: "debt", spend: spend, amount: typed,
            currency: PoolRules.currencyCode(store.value("currency", of: target)?.stringValue), pool: pool,
            moment: at ?? transaction.now
        ), in: &transaction, action: Self.descriptor)
        if let due {
            try transaction.set("billDue", to: .date(due), on: row)
        }
        return row
    }

    public func summary(in _: ObjectStore) -> String {
        "Debt payment"
    }

    public func receipt(in store: ObjectStore) -> String? {
        store.object(id: debt).map { "\(MoneyPlanRules.shown($0, ObjectPrivacy.debtLabel, in: store)), payment in" }
    }
}

// MARK: - Indices

/// Makes an index of his own: a name and the rule that picks its rows.
public struct MakeIndex: EngineAction {
    public static let descriptor = ActionDescriptor(
        name: "makeIndex", summary: "Make a money index",
        parameters: [.init("name", .string, "What it follows, e.g. India"),
                     .init("rule", .json, "The rows it takes: kinds, words, pools, bills, debts, currency, over")],
        isOfferedToModel: false
    )

    public var name: String
    public var rule: MoneyRule

    public init(name: String, rule: MoneyRule) {
        self.name = name
        self.rule = rule
    }

    public func apply(_ transaction: inout Transaction) throws -> ObjectRecord {
        let name = try MoneyPlanRules.checkedName(name, Self.descriptor)
        guard !rule.isEmpty, let text = rule.text else {
            throw MoneyPlanRules.refused(Self.descriptor, "an index needs something to follow")
        }
        let index = try transaction.create(transaction.classDef(.moneyIndex), title: name)
        try transaction.set("rule", to: .text(text), on: index)
        return index
    }

    public func summary(in _: ObjectStore) -> String {
        "New index"
    }

    public func receipt(in store: ObjectStore, output index: ObjectRecord) -> String? {
        "\(MoneyPlanRules.shown(index, ObjectPrivacy.indexLabel, in: store)), made"
    }

    public func receipt(in _: ObjectStore) -> String? {
        nil
    }
}

/// Renames an index or changes what it follows ("not this one" adds the row to the rule's `leftOut`).
public struct EditIndex: EngineAction {
    public static let descriptor = ActionDescriptor(
        name: "editIndex", summary: "Change a money index",
        parameters: [.init("index", .object, "The index"), .init("name", .string, "Its new name", required: false),
                     .init("rule", .json, "The rows it takes now", required: false)],
        isOfferedToModel: false
    )

    public var index: UUID
    public var name: String?
    public var rule: MoneyRule?

    public init(index: UUID, name: String? = nil, rule: MoneyRule? = nil) {
        self.index = index
        self.name = name
        self.rule = rule
    }

    public func apply(_ transaction: inout Transaction) throws {
        let target = try transaction.object(index, is: .moneyIndex)
        let newName = try name.map { try MoneyPlanRules.checkedName($0, Self.descriptor) }
        if let rule {
            guard !rule.isEmpty, let text = rule.text else {
                throw MoneyPlanRules.refused(Self.descriptor, "an index needs something to follow")
            }
            try transaction.set("rule", to: .text(text), on: target)
        }
        if let newName {
            transaction.setTitle(newName, on: target)
        }
    }

    public func summary(in _: ObjectStore) -> String {
        "Index changed"
    }

    public func receipt(in store: ObjectStore) -> String? {
        store.object(id: index).map { "\(MoneyPlanRules.shown($0, ObjectPrivacy.indexLabel, in: store)), changed" }
    }
}
