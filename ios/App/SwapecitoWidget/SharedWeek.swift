import Foundation

/// What the app stores for the widget: my shifts from last week to two weeks ahead. Compiled into the app and the widget.
enum SharedWeek {
    static let appGroup = "group.com.swapecito.app"
    static let key = "week"

    struct Shift: Codable, Hashable {
        let day: String      // yyyy-MM-dd in the room's time zone
        let start: Double    // ms since 1970
        let end: Double
        let room: String
        let icon: String
        let req: Bool        // I asked to swap or sell it

        var startDate: Date { Date(timeIntervalSince1970: start / 1000) }
        var endDate: Date { Date(timeIntervalSince1970: end / 1000) }
    }

    struct Payload: Codable {
        let v: Int
        let lang: String
        let signedIn: Bool
        let shifts: [Shift]
        let updated: Double?
    }

    static func load() -> Payload? {
        guard let data = UserDefaults(suiteName: appGroup)?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Payload.self, from: data)
    }
}
