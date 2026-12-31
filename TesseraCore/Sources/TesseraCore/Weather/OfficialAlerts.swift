import Foundation

/// A watch, warning or advisory the US National Weather Service has out for his area. Its name and how long it holds;
/// never its area, its office or its text, which name places.
public struct OfficialAlert: Equatable, Sendable, Identifiable {
    public enum Severity: Int, Sendable, Comparable {
        case unknown, minor, moderate, severe, extreme

        public static func < (one: Severity, two: Severity) -> Bool {
            one.rawValue < two.rawValue
        }
    }

    public let id: String
    /// "Winter weather advisory".
    public let name: String
    public let severity: Severity
    public let starts: Date?
    public let ends: Date?

    public init(id: String, name: String, severity: Severity, starts: Date?, ends: Date?) {
        self.id = id
        self.name = name
        self.severity = severity
        self.starts = starts
        self.ends = ends
    }

    /// Whether it still counts at a moment. One with no end holds as long as its report does.
    public func holds(at date: Date) -> Bool {
        ends.map { $0 > date } ?? true
    }
}

/// api.weather.gov: free, no key, no account, the United States only. It is sent the same rounded coordinate as
/// Open-Meteo and nothing else. A rounded point can sit just outside a small storm's outline, so this never replaces
/// the phone's own emergency alerts.
enum NationalWeather {
    static let host = "api.weather.gov"

    static func url(latitude: Double, longitude: Double) -> URL? {
        var parts = URLComponents(string: "https://\(host)/alerts/active")
        parts?.queryItems = [
            .init(name: "point", value: String(format: "%.1f,%.1f", OpenMeteoSource.rounded(latitude),
                                               OpenMeteoSource.rounded(longitude))),
        ]
        return parts?.url
    }

    private struct Response: Decodable {
        struct Feature: Decodable {
            struct Properties: Decodable {
                let id: String
                let event: String
                let status: String?
                let messageType: String?
                let severity: String?
                let onset: String?
                let ends: String?
                let expires: String?
            }

            let properties: Properties
        }

        let features: [Feature]
    }

    /// The real ones, worst first, one of each name.
    static func parse(_ data: Data) -> [OfficialAlert]? {
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        let formatter = ISO8601DateFormatter()
        var seen = Set<String>()
        return response.features.map(\.properties)
            .filter { ($0.status ?? "Actual") == "Actual" && $0.messageType != "Cancel" }
            .map { one in
                OfficialAlert(id: one.id, name: one.event.prefix(1) + one.event.dropFirst().lowercased(),
                              severity: severity(one.severity), starts: one.onset.flatMap(formatter.date),
                              ends: (one.ends ?? one.expires).flatMap(formatter.date))
            }
            .sorted { $0.severity > $1.severity }
            .filter { seen.insert($0.name).inserted }
    }

    private static func severity(_ word: String?) -> OfficialAlert.Severity {
        switch word {
        case "Extreme": .extreme
        case "Severe": .severe
        case "Moderate": .moderate
        case "Minor": .minor
        default: .unknown
        }
    }
}
