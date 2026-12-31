import Foundation

/// The last dish he cooked, as one line: "Last cooked dal on Monday". Nil after two weeks, and for a private recipe
/// (its earlier neighbour isn't said in its place, so nothing hints that one was left out).
@MainActor
public enum LastCook {
    public static let forgotten = 14

    public static func line(store: ObjectStore, classes: [SystemCatalog.Key: ClassDef], now: Date,
                            calendar: Calendar = .current) -> String?
    {
        guard let cookClass = classes[.cook] else { return nil }
        let cooks = store.objects(of: cookClass).compactMap { cook -> (cook: ObjectRecord, at: Date)? in
            guard !cook.isDeleted, let at = store.value("cookedAt", of: cook)?.dateValue, at <= now else { return nil }
            return (cook, at)
        }
        guard let last = cooks.max(by: { $0.at < $1.at }),
              let recipe = store.linkedObjects("recipe", of: last.cook).first, !recipe.isDeleted,
              !ObjectPrivacy.isPrivateRecipe(recipe, in: store) else { return nil }
        let day = TesseraDay(calendar: calendar)
        let since = day.day(of: last.at)
        let days = calendar.dateComponents([.day], from: since, to: day.today(now)).day ?? 0
        let name = recipe.title.lowercased()
        return switch days {
        case 0: "Cooked \(name) today"
        case 1: "Cooked \(name) yesterday"
        case 2 ... 6: "Last cooked \(name) on \(Leftovers.weekday(since, calendar))"
        case 7 ... forgotten: "Last cooked \(name) \(days) days ago"
        default: nil
        }
    }
}
