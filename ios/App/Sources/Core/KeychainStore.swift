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
    init(service: String = "run.openpride.app.session") { self.service = service }

    private func base(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: key]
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
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        SecItemDelete(q as CFDictionary)
    }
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
