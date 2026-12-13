import Foundation
import Security

/// Minimal key/value secret storage. The app uses the Keychain; tests can inject memory.
protocol SecretStore: AnyObject {
    func string(for key: String) -> String?
    func set(_ value: String?, for key: String)
    func removeAll()
}

/// Generic-password Keychain items under one service, readable only while the device is unlocked
/// and never synced or migrated to another device.
final class KeychainStore: SecretStore {
    let service: String
    /// Keychain access group shared with the Share Extension (Debug/simulator only for now); nil = the app's own.
    let accessGroup: String?
    init(service: String = "run.openpride.app.session", accessGroup: String? = nil) {
        self.service = service
        self.accessGroup = accessGroup
    }

    private func base(_ key: String) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: key]
        if let accessGroup { q[kSecAttrAccessGroup as String] = accessGroup }
        return q
    }

    func string(for key: String) -> String? {
        var q = base(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func set(_ value: String?, for key: String) {
        SecItemDelete(base(key) as CFDictionary)
        guard let value, let data = value.data(using: .utf8) else { return }
        var q = base(key)
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    /// Deletes every item of this service (session cookie, CSRF token, anything added later).
    func removeAll() {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        if let accessGroup { q[kSecAttrAccessGroup as String] = accessGroup }
        SecItemDelete(q as CFDictionary)
    }
}

/// The session as the Share Extension reads it: same keys, its own service, in the shared access group.
enum SharedSession {
    static let service = "run.openpride.shared.session"
    /// `OPSharedKeychainGroup` in Info.plist; empty (Release today) means no sharing.
    static func accessGroup(bundle: Bundle = .main) -> String? {
        (bundle.object(forInfoDictionaryKey: "OPSharedKeychainGroup") as? String)?
            .trimmingCharacters(in: .whitespaces).nilIfEmptyString
    }
    /// The app's store: its private Keychain items, mirrored into the shared group when one is configured.
    static func appStore(bundle: Bundle = .main) -> SecretStore {
        let primary = KeychainStore()
        guard let group = accessGroup(bundle: bundle) else { return primary }
        return MirroredSecretStore(primary: primary, mirror: KeychainStore(service: service, accessGroup: group),
                                   keys: [SessionCredentials.cookieKey, SessionCredentials.cookieNameKey, SessionCredentials.csrfKey])
    }
}

/// Writes go to both stores, reads come from the primary, wiping clears both. On creation the mirror
/// catches up with a session saved before sharing existed.
final class MirroredSecretStore: SecretStore {
    let primary: SecretStore
    let mirror: SecretStore
    init(primary: SecretStore, mirror: SecretStore, keys: [String]) {
        self.primary = primary
        self.mirror = mirror
        for k in keys where mirror.string(for: k) != primary.string(for: k) { mirror.set(primary.string(for: k), for: k) }
    }
    func string(for key: String) -> String? { primary.string(for: key) }
    func set(_ value: String?, for key: String) { primary.set(value, for: key); mirror.set(value, for: key) }
    func removeAll() { primary.removeAll(); mirror.removeAll() }
}

private extension String {
    var nilIfEmptyString: String? { isEmpty ? nil : self }
}

final class MemorySecretStore: SecretStore {
    private var values: [String: String] = [:]
    private let lock = NSLock()
    func string(for key: String) -> String? { lock.lock(); defer { lock.unlock() }; return values[key] }
    func set(_ value: String?, for key: String) { lock.lock(); values[key] = value; lock.unlock() }
    func removeAll() { lock.lock(); values.removeAll(); lock.unlock() }
}

/// The signed-in session: the `__Host-op_session` cookie value plus the per-session CSRF token.
/// Lives only in the Keychain; `wipe()` removes everything on sign-out or account deletion.
final class SessionCredentials: @unchecked Sendable {
    static let cookieKey = "session_cookie"
    static let cookieNameKey = "session_cookie_name"
    static let csrfKey = "csrf"
    static let defaultCookieName = "__Host-op_session"
    static let acceptedCookieNames = ["__Host-op_session", "op_session"]

    private let store: SecretStore
    init(store: SecretStore) { self.store = store }

    var cookieValue: String? { store.string(for: Self.cookieKey) }
    var cookieName: String { store.string(for: Self.cookieNameKey) ?? Self.defaultCookieName }
    var csrf: String? { store.string(for: Self.csrfKey) }
    var hasSession: Bool { cookieValue?.isEmpty == false }

    func saveCookie(name: String, value: String) {
        store.set(name, for: Self.cookieNameKey)
        store.set(value, for: Self.cookieKey)
    }
    func saveCSRF(_ token: String?) { store.set(token, for: Self.csrfKey) }

    func wipe() {
        store.set(nil, for: Self.cookieKey)
        store.set(nil, for: Self.cookieNameKey)
        store.set(nil, for: Self.csrfKey)
        store.removeAll()
    }
}
