import Foundation

/// Money and body facts stay on the phone (Product 999df84, Research 129 MU2 and 138 MW1/MW7; docs/ai/architecture.md
/// §7). One check for every Claude caller: the router skips Claude's route for a walled phrase before any
/// `isAvailable`, Claude's own route refuses it again, and the inbox never keeps one. The grammar and the phone's own
/// model may still read it. A money or body word with no number passes (W4): "pay rent fri" is a task. In the past
/// tense the past-tense log wins over W4: "paid rent fri" and "bought milk sat" are ordinary dated notes, not tasks
/// and not private (Product, 12:21 PM PT Oct 16).
public enum PrivateFacts {
    /// Whether a title must stay off surfaces he doesn't unlock (Siri read-backs, the Live Activity, Spotlight): a
    /// secret word, money or a body fact (Product P14, decisions 12:26 PM PT Oct 16).
    /// `lastWeightKg` is his last logged body weight, or nil with none logged or with a set in focus (a number is then
    /// the bar). No default: every caller says which (board 0ai, Product 4:46 PM PT).
    public static func isPrivateTitle(_ title: String, lastWeightKg: Double?) -> Bool {
        title == SecretWords.title || SecretWords.mentions(title) || isWalled(title, lastWeightKg: lastWeightKg)
    }

    /// Whether a phrase must never reach Claude: money-shaped or body-shaped (secret words have their own wall).
    public static func isWalled(_ phrase: String, lastWeightKg: Double?) -> Bool {
        isMoneyShaped(phrase) || isBodyShaped(phrase, lastWeightKg: lastWeightKg)
    }

    /// A calorie or energy line that logs one ("calories 2400 today", "burned 400 kcal", "ate 600 calories"): a number
    /// beside the word, or a logging verb. "low calorie yogurt" and "add calories to the recipe" are not walled.
    public static func isCalorieShaped(_ phrase: String) -> Bool {
        let lower = phrase.lowercased()
        return lower.firstMatch(of: /\b\d[\d,.]*\s*(?:calories|calorie|kcal|cals|cal)\b/) != nil
            || lower
            .firstMatch(of: /\b(?:calories|calorie|kcal|cals|cal)\s*(?:of\s+|:\s*|=\s*|is\s+|was\s+|were\s+)?\d/) !=
            nil
            || lower
            .firstMatch(
                of: /\b(?:burned|burnt|ate|eaten|logged|tracked|consumed)\b.*\b(?:calories|calorie|kcal|cals|cal)\b/
            )
            != nil
    }

    // MARK: Money (W1)

    /// Currency words, spend and pay words, accounts, and the memory screen's money words (one list for both walls).
    static let moneyWords: Set<String> = TessMemoryScreen.moneyWords.union([
        "usd", "dollar", "dollars", "bucks", "buck", "gbp", "pound", "pounds", "quid", "tenner", "fiver", "eur", "euro",
        "euros", "inr", "rs", "rupee", "rupees", "cad", "aud", "chf", "jpy", "yen", "spend", "paid", "pay",
        "cost", "costs", "refund", "refunded", "tip", "tipped", "venmo", "venmoed", "zelle", "zelled", "paypal", "owe",
        "owes", "balance", "checking", "savings", "salary", "paycheck", "copay", "rent",
    ])

    /// Whether a phrase is money-shaped: a currency sign, a money word with an amount, or an amount with exactly two
    /// decimals ("costco 212.37", "coffee 6.25 today"). Training notation ("82.50 x 8", "80 for 8", "5 reps") and
    /// clock times ("3pm") are never money.
    public static func isMoneyShaped(_ phrase: String) -> Bool {
        let lower = phrase.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }
        // "paid" or "spent" with an amount is always money, even shaped like a set: "paid 20 for 2 tickets" (L3).
        // "bought a tv for 800" is a spend too; "bought 2 lemons" is not (QA F2 on #534).
        let signed = lower.contains { "$£€₹¥".contains($0) }
        // Every other rule needs a number, and most titles have none.
        guard !signed, hasDigit(lower) else { return signed }
        let spent = (lower.firstMatch(of: Pattern.spent) != nil
            || lower.firstMatch(of: Pattern.boughtFor) != nil) && hasAmount(lower)
        if spent {
            return true
        }
        // Only the set itself is the bar (AI architecture D1 on #643): "Rent 1850 for 5x5" is still money.
        // "dinner at 7.30" and "dentist by 4.15" are clocks, not money (Research #880), unless a money word is there.
        let clockless = words(lower).contains(where: moneyWords.contains)
            ? lower : lower.replacing(Pattern.dottedClock, with: " at ")
        let words = words(withoutTimes(withoutNotation(clockless)))
        if words.contains(where: isAmount), words.contains(where: moneyWords.contains) {
            return true
        }
        return words.contains { $0.wholeMatch(of: Pattern.twoPlaces) != nil }
    }

    // MARK: Body (W2, W3)

    /// Research private-health-words CR1: "sick of rice", "that set was sick", "sick beat".
    nonisolated(unsafe) static let sickSlang: [Regex<Substring>] = [
        /\bsick\s+of\b/,
        /\b(?:set|lift|pr|workout|session|pump|song|view|beat|car|shot|play|trick)\s+(?:was|is|looks|looked)?\s*sick\b/,
        /\bsick\s+(?:set|lift|pr|workout|session|pump|song|view|beat|car|shot|play|trick)\b/,
    ]

    /// "log my weight 82.4" is his weight (Research, Siri BX): Siri would speak the number back.
    static let weighWords: Set<String> = ["weigh", "weighs", "weighed", "weighing", "weigh-in", "weight", "bw",
                                          "scale"]
    static let bodyUnits: Set<String> = ["lb", "lbs", "kg", "kgs", "pounds", "kilos"]
    static let dayWords: Set<String> = ["this", "morning", "today", "tonight", "evening", "night", "am", "pm", "at",
                                        "yesterday", "now", "in", "me", "i", "my", "was", "is"]
    /// Words that make a bare number his body weight (Product 4:46 PM PT): "my weight is 82.4, good?".
    static let bodyWords: Set<String> = ["weight", "weigh", "weighed", "kg", "lb", "lbs", "bmi"]
    /// A number with one of these after it is something else: a duration, a distance, food, a share or a set
    /// (Product 4:55 PM PT): "80 min walk", "75 g oats", "85% done".
    static let otherUnits: Set<String> = ["min", "mins", "minute", "minutes", "h", "hr", "hrs", "hour", "hours", "km",
                                          "mi", "mile", "miles", "g", "gram", "grams", "%", "cal", "cals", "kcal",
                                          "rep", "reps", "set", "sets", "x", "×", "oz", "ml", "cup", "cups"]
    static let vitals: Set<String> = ["bp", "hr", "hrv", "spo2", "pulse", "resting", "temp", "temperature", "glucose",
                                      "bpm", "systolic", "diastolic"]
    public static let medicines: Set<String> = ["advil", "tylenol", "ibuprofen", "acetaminophen", "aspirin", "aleve",
                                                "lexapro", "zoloft", "sertraline", "prozac", "adderall", "xanax",
                                                "melatonin",
                                                "benadryl", "claritin", "zyrtec", "pill", "pills", "tablet", "tablets",
                                                "capsule", "capsules", "dose", "meds", "medication", "ozempic",
                                                "wegovy",
                                                "mounjaro", "insulin",
                                                "metformin", "omeprazole", "prednisone", "amoxicillin", "antibiotic",
                                                "antibiotics", "ritalin", "vyvanse", "ambien", "nexium", "prilosec"]
    /// Symptoms and hurts: walled with no number (Product on QA L1): "knee hurts", "headache", "slept badly".
    static let symptoms: Set<String> = ["migraine", "nausea", "nauseous", "fever", "rash", "headache", "vomiting",
                                        "vomited", "dizzy", "diarrhea", "cramps", "insomnia", "symptoms", "hurts",
                                        "hurt", "hurting", "aches", "ache", "aching", "sore", "injured", "sprained",
                                        "slept", "cramping", "sick", "unwell"]
    /// Kitchen units: "weigh the flour 500 g" is the kitchen, not his body (MB34).
    static let kitchenUnits: Set<String> = ["g", "gram", "grams", "oz", "ml", "cup", "cups", "tbsp", "tsp"]

    /// Whether a phrase is a fact about his body: his weight, a vital, sleep as a fact, a medicine or a symptom. A lift
    /// weight is the bar, not his body (MB31, MB32); food amounts and distances pass (MB33, MB40).
    public static func isBodyShaped(_ phrase: String, lastWeightKg: Double?) -> Bool {
        let lower = phrase.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // A vital is his body even beside set notation: "Heart rate day 5x5" (Research W13, decisions 7:31 PM PT).
        if lower.contains("heart rate") || lower.contains("blood pressure")
            || lower.firstMatch(of: Pattern.vital) != nil
        {
            return true
        }
        guard !lower.isEmpty else { return false }
        // Only the set itself is the bar, not the whole phrase (AI architecture D1 on #643): "Weigh in 182.4 lb 5x5"
        // is still his weight.
        return isBodyShaped(rest: withoutNotation(lower), lastWeightKg: lastWeightKg)
    }

    /// Number words a spoken weight uses: "eleven stone four", "twelve st 3".
    static let spokenNumbers: Set<String> = [
        "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen",
        "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty",
    ]

    static func isBodyShaped(rest lower: String, lastWeightKg: Double?) -> Bool {
        if isBareWeight(lower, lastWeightKg: lastWeightKg) {
            return true
        }
        // "Eleven stone four" is his weight in stone (Research #880), said in words or digits.
        let spoken = words(lower)
        if let stone = spoken.firstIndex(where: { $0 == "stone" || $0 == "st" }), stone > 0,
           spokenNumbers.contains(spoken[stone - 1]) || spoken[stone - 1].first?.isNumber == true
        {
            return true
        }
        let words = words(lower)
        let hasNumber = words.contains { $0.first?.isNumber == true }
        // "Feeling sick" is a body fact (HW19, health slice 1); slang and "sick of" are not (Research CR1).
        let sickOf = words.contains("sick") && Self.sickSlang.contains { lower.firstMatch(of: $0) != nil }
        if words.contains(where: { symptoms.contains($0) && !($0 == "sick" && sickOf) })
            || isDosed(lower)
            || lower.firstMatch(of: Pattern.bodyFat) != nil
        {
            return true
        }
        guard hasNumber else { return false }
        if words.contains(where: medicines.contains) || words.contains("slept") || words
            .contains(where: vitals.contains)
            || lower.contains("blood pressure") || lower.contains("heart rate")
        {
            return true
        }
        if words.contains(where: weighWords.contains) {
            return !words.contains(where: kitchenUnits.contains) && !words
                .contains { $0.wholeMatch(of: Pattern.grams) != nil }
        }
        // A lone number with a body unit, or a bare decimal, and only day words: "182.4 this morning".
        let rest = words.filter { $0.first?.isNumber != true && !bodyUnits.contains($0) }
        let unitOrDecimal = words.contains(where: bodyUnits.contains) || words.contains { $0.contains(".") }
            || words.contains { $0.wholeMatch(of: Pattern.joinedUnit) != nil }
        return unitOrDecimal && rest.allSatisfy(dayWords.contains)
    }

    /// Words before a number that make it a name, not an amount ("room 82", "bus 76").
    static let namingWords = ["room", "rm", "gate", "bus", "route", "line", "flat", "apt", "apartment", "unit", "suite",
                              "platform", "table", "seat", "row", "floor", "level", "page", "chapter", "exit",
                              "highway",
                              "hwy", "no", "number", "order", "ticket", "flight"]
    nonisolated(unsafe) static let namedNumber = try! Regex( // swiftlint:disable:this force_try
        #"\b(?:"# + namingWords.joined(separator: "|") + #")\s*#?\s*\d+\b|#\s*\d+\b"#
    )

    /// A plural noun after a number makes it a count, not his weight: "80 stickers", "76 emails" (Product 8:28 PM PT).
    static func isCountNoun(_ word: String) -> Bool {
        word.count > 3 && word.hasSuffix("s") && !bodyWords.contains(word) && !bodyUnits.contains(word)
            && !dayWords.contains(word) && !notNouns.contains(word)
    }

    /// Words ending in "s" that are not things counted (QA on #638: "is 82 less?").
    static let notNouns: Set<String> = ["less", "plus", "minus", "this", "does", "looks", "seems", "always", "perhaps",
                                        "unless", "across", "thus", "yours", "ours", "hers", "theirs", "goes", "says",
                                        "means", "feels", "sounds", "gets", "makes", "stays", "keeps", "shows"]

    /// A bare number that is his weight (Product 2:56 and 4:46 PM PT): within 10% of his last logged weight, with or
    /// without a day word ("is 82.4 good?", "how's 76 looking?"); with none logged, a decimal beside a body word
    /// ("my weight is 82.4"). A number with another unit after it stays plain, read on the raw phrase ("85% done").
    static func isBareWeight(_ lower: String, lastWeightKg: Double?) -> Bool {
        guard hasDigit(lower) else { return false }
        // A price is never his weight, per pound or not ("chicken $1.29/lb"; Research US3), and nor is a number that
        // names something ("room 82", "bus 76", "#80"; QA low on 0ai).
        let text = withoutTimes(lower).replacing(Pattern.price, with: " ")
            .replacing(namedNumber, with: " ")
        let numbers = text.matches(of: Pattern.numberAndUnit).compactMap { match -> Double? in
            let unit = match.output.2.map(String.init)
            guard unit.map({ !otherUnits.contains($0) && !isCountNoun($0) }) ?? true,
                  var value = Double(match.output.1.replacingOccurrences(of: ",", with: ".")) else { return nil }
            if let unit, ["lb", "lbs", "pounds"].contains(unit) {
                value *= 0.453_592
            }
            return value
        }
        guard !numbers.isEmpty else { return false }
        // A number right beside a real lift name, with no weigh word, is the bar ("bench 82.4 kg", "82 kg squat"),
        // even inside his band. Only those numbers; "82.4 kg this morning, leg day after" is still his weight (QA on
        // #644).
        let named = words(text)
        if !named.contains(where: weighWords.contains), numbersBesideALift(named) == named.count(where: isNumberWord),
           named.contains(where: isNumberWord)
        {
            return false
        }
        if let last = lastWeightKg, last > 0, numbers.contains(where: { abs($0 - last) <= last * 0.1 }) {
            return true
        }
        let bodyWord = words(text).contains(where: bodyWords.contains) || text.contains("body fat")
        return bodyWord && text.firstMatch(of: Pattern.decimal) != nil
    }

    // MARK: Shared

    /// The patterns, built once. Written where they are used, each is built again on every call, and the first read of
    /// what is private asks about every title and text in the store (4.5 s on a season of training).
    enum Pattern {
        nonisolated(unsafe) static let spent = /\b(?:paid|spent|spend)\b/
        nonisolated(unsafe) static let boughtFor = /\bbought\b.*\bfor\s+\d/
        nonisolated(unsafe) static let dottedClock = /\b(?:at|by)\s+(?:[01]?\d|2[0-3])\.[0-5]\d\b/
        nonisolated(unsafe) static let twoPlaces = /\d{1,3}(?:,\d{3})*\.\d{2}|\d+\.\d{2}|\d+,\d{2}/
        nonisolated(unsafe) static let vital = /\b(?:hrv|spo2)\b|\bbp\s*\d+\s*\/\s*\d+/
        nonisolated(unsafe) static let dose = /\d\s*(?:mg|mcg)\b/
        nonisolated(unsafe) static let bodyFat = /\bbody\s?fat\b|\bbf\s*\d/
        nonisolated(unsafe) static let grams = /\d+g/
        nonisolated(unsafe) static let joinedUnit = /\d+(?:\.\d+)?(?:lbs?|kgs?)/
        nonisolated(unsafe) static let price = /[$£€₹¥]\s?\d[\d,]*(?:\.\d+)?(?:\s*\/\s*[a-z]+)?/
        nonisolated(unsafe) static let numberAndUnit = /(\d+(?:[.,]\d+)?)\s*(%|×|[a-z]+)?/
        nonisolated(unsafe) static let decimal = /\d[.,]\d/
        nonisolated(unsafe) static let clock = /\b\d{1,2}:\d{2}\s*(?:am|pm)?|\b\d{1,2}\s*(?:am|pm)\b/
        nonisolated(unsafe) static let hour = /\d{1,2}(?:am|pm)/
        nonisolated(unsafe) static let forReps =
            /\b\d{1,3}(?:[.,]\d+)?\s*(?:kg|kgs|lb|lbs)?\s*(?:for|by)\s*\d{1,2}\s*reps?\b/
        nonisolated(unsafe) static let reps = /\b\d{1,2}\s*reps?\b/
    }

    /// Whether any character is a number at all: false means no pattern that needs a digit can match.
    static func hasDigit(_ text: String) -> Bool {
        var isASCII = true
        for byte in text.utf8 {
            if byte >= 0x30, byte <= 0x39 {
                return true
            }
            isASCII = isASCII && byte < 0x80
        }
        return !isASCII && text.contains(where: \.isNumber)
    }

    /// "20 mg", "5mcg".
    static func isDosed(_ lower: String) -> Bool {
        hasDigit(lower) && lower.firstMatch(of: Pattern.dose) != nil
    }

    /// The words of a phrase: letters and digits, with "." and "," kept inside numbers.
    static func words(_ lower: String) -> [String] {
        lower.split { !$0.isLetter && !$0.isNumber && $0 != "." && $0 != "," && $0 != "-" }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,-")) }
            .filter { !$0.isEmpty }
    }

    /// Whether a phrase holds an amount: a number that is not a clock time.
    public static func hasAmount(_ phrase: String) -> Bool {
        words(withoutTimes(phrase.lowercased())).contains(where: isAmount)
    }

    /// The phrase with clock times taken out ("7:30", "3pm", "11 am"), so a time is never an amount.
    static func withoutTimes(_ lower: String) -> String {
        hasDigit(lower) ? lower.replacing(Pattern.clock, with: " ") : lower
    }

    /// A number that is an amount, not a clock time ("3pm", "7:30" are times).
    static func isAmount(_ word: String) -> Bool {
        word.first?.isNumber == true && word.wholeMatch(of: Pattern.hour) == nil
    }

    /// The phrase with its set notation taken out ("82.5 x 8", "5x5", "80 for 8", "5 reps"), so the rest is still
    /// read for money and his body. "for" and "by" need a bar-sized number (up to 3 digits) and a rep count (up to 2):
    /// "4417 by 2" is no set.
    static let setPattern = #"\d+(?:[.,]\d+)?\s*(?:kg|kgs|lb|lbs)?\s*[x×]\s*\d+(?:\s*reps?\b)?"#
    /// A time word after the second number makes "for 3 days" a span, never a set.
    static let timeWordPattern =
        #"(?:days?|weeks?|wks?|months?|years?|yrs?|hours?|hrs?|mins?|minutes?|seconds?|secs?|nights?|times?)"#
    static let forSetPattern =
        #"\b\d{1,3}(?:[.,]\d+)?\s*(?:kg|kgs|lb|lbs)?\s*(?:for|by)\s*\d{1,2}\b(?!\s*"# + timeWordPattern
            + #"\b)(?:\s*reps?\b)?"#
    nonisolated(unsafe) static let setRegex = try! Regex(setPattern) // swiftlint:disable:this force_try
    nonisolated(unsafe) static let forSetRegex = try! Regex(forSetPattern) // swiftlint:disable:this force_try
    /// "80 for 8" is part of an N x M set only when it sits right beside it: "5x5 80 for 8" (QA low on #644, #654).
    /// "weighed 82 kg for 3 days after 5x5 bench" keeps the 82.
    nonisolated(unsafe) static let setBesideFor = try! Regex( // swiftlint:disable:this force_try
        "(?:" + setPattern + #")\s*"# + forSetPattern + "|" + forSetPattern + #"\s*(?:"# + setPattern + ")"
    )

    static func withoutNotation(_ lower: String) -> String {
        guard hasDigit(lower) else { return lower }
        let crossed = lower.replacing(setBesideFor, with: " ").replacing(setRegex, with: " ")
        // "for" and "by" are a set only with reps after, or a lift named: "bench 80 for 8", "80 for 8 reps".
        // "weighed 82 kg for 3 days" is not (QA on #644).
        let lifted = words(crossed).contains(where: liftNames.contains)
        let forms = lifted ? crossed.replacing(forSetRegex, with: " ")
            : crossed.replacing(Pattern.forReps, with: " ")
        return forms.replacing(Pattern.reps, with: " ")
    }

    static func isNumberWord(_ word: String) -> Bool {
        word.first?.isNumber == true
    }

    /// How many numbers sit right beside a real lift name: just after it ("bench 82.4"), or just before it with at
    /// most a unit between ("82 kg squat"). "bench day 82.4 kg" is not (QA low on #644).
    static func numbersBesideALift(_ words: [String]) -> Int {
        words.indices.count { index in
            guard isNumberWord(words[index]) else { return false }
            let before = index > 0 && liftNames.contains(words[index - 1])
            var next = index + 1
            if next < words.count, bodyUnits.contains(words[next]) {
                next += 1
            }
            return before || (next < words.count && liftNames.contains(words[next]))
        }
    }

    /// Real lift names only: everyday words ("leg", "push", "bar") never make a number the bar (QA on #644).
    static let liftNames: Set<String> = ["squat", "squats", "bench", "deadlift", "deadlifts", "ohp", "press", "row",
                                         "rows", "curl", "curls", "lunge", "lunges", "rdl", "snatch", "pullup",
                                         "pullups", "dip", "dips", "thrust"]

    /// Set notation: a weight by reps is the bar, never money or his body.
    static func isTraining(_ lower: String) -> Bool {
        lower.firstMatch(of: /\d\s*(?:x|×|for|by)\s*\d/) != nil || lower.firstMatch(of: /\d\s*reps?\b/) != nil
    }
}
