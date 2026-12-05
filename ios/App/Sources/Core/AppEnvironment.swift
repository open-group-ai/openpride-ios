import Foundation

/// Which OpenPride backend the app talks to. Debug → dev, Release → production
/// (`OPEnvironment` in Info.plist). Launch argument `-OPEnvironment production|dev`
/// or `-OPBaseURL https://…` overrides it for testing. Test data never goes to production.
struct AppEnvironment: Equatable, Sendable {
    let name: String
    let baseURL: URL

    static let production = AppEnvironment(name: "production", baseURL: URL(string: "https://openpride.run")!)
    static let dev = AppEnvironment(name: "dev", baseURL: URL(string: "https://dev.openpride.run")!)

    static func current(bundle: Bundle = .main, defaults: UserDefaults = .standard) -> AppEnvironment {
        if let custom = defaults.string(forKey: "OPBaseURL"), let url = URL(string: custom), url.scheme == "https" {
            return AppEnvironment(name: "custom", baseURL: url)
        }
        let raw = defaults.string(forKey: "OPEnvironment") ?? (bundle.object(forInfoDictionaryKey: "OPEnvironment") as? String) ?? "production"
        return raw == "dev" ? .dev : .production
    }

    /// `scheme://host[:port]` — sent as the `Origin` header so the API's CSRF origin check passes.
    var origin: String {
        var s = "\(baseURL.scheme ?? "https")://\(baseURL.host ?? "openpride.run")"
        if let port = baseURL.port { s += ":\(port)" }
        return s
    }

    /// Public web page on the same host (privacy, terms, canonical share links).
    func web(_ path: String) -> URL {
        baseURL.appendingPathComponent(path.hasPrefix("/") ? String(path.dropFirst()) : path)
    }
}
