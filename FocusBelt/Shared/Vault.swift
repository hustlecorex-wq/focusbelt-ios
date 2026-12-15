import Foundation
import ManagedSettings
import Security

/// Storage shared by the app and its three extensions (lock screen, lock screen buttons, Safari).
/// It lives in a keychain group, not an App Group: a keychain group needs nothing registered on the
/// App ID, so signing on the build machine stays one step (same choice as Tick and Morning Focus).
/// Every value is a small JSON blob.
enum Vault {
    private static let service = "com.mikolas.focusbelt"

    private static var accessGroup: String? {
        guard let prefix = Bundle.main.object(forInfoDictionaryKey: "AppIdentifierPrefix") as? String, !prefix.isEmpty else { return nil }
        return prefix + "com.mikolas.focusbelt.shared"
    }

    private static func query(_ key: String) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        if let g = accessGroup { q[kSecAttrAccessGroup as String] = g }
        return q
    }

    static func load<T: Decodable>(_ key: String, as type: T.Type) -> T? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ key: String, _ value: T?) {
        let q = query(key)
        guard let value, let data = try? JSONEncoder().encode(value) else {
            SecItemDelete(q as CFDictionary)
            return
        }
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let status = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var add = q
            add.merge(attrs) { _, new in new }
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    // MARK: - Typed values

    /// What the blocker does on instagram.com (DMs tab and Safari).
    static var rules: WebRules {
        get { load("rules", as: WebRules.self) ?? WebRules() }
        set { save("rules", newValue) }
    }

    static var strict: Strict {
        get { load("strict", as: Strict.self) ?? Strict() }
        set { save("strict", newValue) }
    }

    /// Whether the picked apps (Instagram first of all) are locked.
    static var lockOn: Bool {
        get { load("lockOn", as: Bool.self) ?? false }
        set { save("lockOn", newValue) }
    }

    /// The permanent no-delete rule, separate from strict mode's end date. Only ever set, never
    /// cleared by the app.
    static var uninstallLock: Bool {
        get { load("uninstallLock", as: Bool.self) ?? false }
        set { save("uninstallLock", newValue) }
    }

    static var stats: Stats {
        get { load("stats", as: Stats.self) ?? Stats() }
        set { save("stats", newValue) }
    }

    /// The last time the Safari extension asked for the rules. Proof it is switched on.
    static var safariSeenAt: Date? {
        get { load("safariSeenAt", as: Date.self) }
        set { save("safariSeenAt", newValue) }
    }

    /// The WhatsApp gate: rules, today's count, the people, and whether it is open right now.
    static var waGate: WAGate {
        get { load("waGate", as: WAGate.self) ?? WAGate() }
        set { save("waGate", newValue) }
    }

    /// WhatsApp's Screen Time tokens, picked once in the app. The lock screen, its buttons and the
    /// monitor read them here.
    static var waTokens: Set<ApplicationToken> {
        get { load("waTokens", as: Set<ApplicationToken>.self) ?? [] }
        set { save("waTokens", newValue.isEmpty ? nil : newValue) }
    }

    /// Counts one block. Called from the app, the Safari extension and the lock screen.
    static func record(_ what: String, at now: Date = Date()) {
        var s = stats
        s.add(what, at: now)
        stats = s
    }
}
