import Foundation
import Security

/// What the app stores for the widget: my shifts from last week to two weeks ahead. Compiled into the app and the widget.
/// Kept in a shared keychain group (TEAMID.com.swapecito.app.shared): unlike an App Group, it needs nothing registered
/// with Apple, so the TestFlight workflow can sign with just the App Store Connect API key.
enum SharedWeek {
    static let service = "com.swapecito.app.week"
    static let account = "week"
    /// TEAMID.com.swapecito.app.shared, from Info.plist (SharedKeychainGroup = $(SHARED_KEYCHAIN_GROUP))
    static var accessGroup: String? {
        guard let g = Bundle.main.object(forInfoDictionaryKey: "SharedKeychainGroup") as? String,
              !g.isEmpty, !g.hasPrefix(".") else { return nil }
        return g
    }

    private static func query() -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service, kSecAttrAccount as String: account]
        if let g = accessGroup { q[kSecAttrAccessGroup as String] = g }
        return q
    }

    @discardableResult static func save(_ data: Data) -> OSStatus {
        let attrs: [String: Any] = [kSecValueData as String: data,
                                    kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        var st = SecItemUpdate(query() as CFDictionary, attrs as CFDictionary)
        if st == errSecItemNotFound { st = SecItemAdd(query().merging(attrs) { $1 } as CFDictionary, nil) }
        return st
    }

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
        var q = query()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(Payload.self, from: data)
    }
}
