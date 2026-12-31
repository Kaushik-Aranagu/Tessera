import Foundation

/// Starts saving for something in one step: the saving pool when there is none by that name yet, and its goal. One
/// record, one Undo.
public struct StartSaving: EngineAction {
    public static let descriptor = ActionDescriptor(
        name: "startSaving", summary: "Save for something",
        parameters: [
            .init("name", .string, "What it is for, e.g. Japan"), .init("target", .string, "How much, e.g. 4200"),
            .init("by", .date, "By when", required: false),
            .init("monthly", .string, "What goes in each month", required: false),
            .init("day", .integer, "On which day of the month, 1 to 31", required: false),
            .init("currency", .string, "ISO code; USD if not said", required: false),
        ], isOfferedToModel: false
    )

    public var name: String
    public var target: String
    public var by: Date? // swiftlint:disable:this identifier_name
    public var monthly: String?
    public var day: Int?
    public var currency: String?

    // swiftlint:disable:next identifier_name
    public init(name: String, target: String, by: Date? = nil, monthly: String? = nil, day: Int? = nil,
                currency: String? = nil)
    {
        self.name = name
        self.target = target
        self.by = by
        self.monthly = monthly
        self.day = day
        self.currency = currency
    }

    public func apply(_ transaction: inout Transaction) throws -> ObjectRecord {
        let name = try MoneyPlanRules.checkedName(name, Self.descriptor)
        let pool = try CreatePool(name: name, currency: currency, kind: "saving").apply(&transaction)
        try SetSavingGoal(pool: pool.id, target: target, by: by, monthly: monthly, day: day).apply(&transaction)
        return pool
    }

    public func summary(in _: ObjectStore) -> String {
        "Saving goal set"
    }

    public func receipt(in store: ObjectStore, output pool: ObjectRecord) -> String? {
        "\(PoolRules.shown(pool, in: store)), goal set"
    }

    public func receipt(in _: ObjectStore) -> String? {
        nil
    }
}
