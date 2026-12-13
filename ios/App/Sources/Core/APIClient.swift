import Foundation

enum APIError: Error, Equatable, Sendable {
    case offline
    case unauthorized
    case forbidden(String)
    case notFound
    case rateLimited
    case conflict(String)
    case invalid(String)
    case server(Int, String?)
    case decoding(String)
    case transport(String)

    /// Machine code from `{error: code}` when the server sent one.
    var code: String? {
        switch self {
        case .forbidden(let c), .conflict(let c), .invalid(let c): return c
        case .server(_, let c): return c
        case .unauthorized: return "unauthorized"
        case .notFound: return "not_found"
        case .rateLimited: return "rate_limited"
        default: return nil
        }
    }
}

enum HTTPMethod: String, Sendable { case get = "GET", post = "POST", put = "PUT", patch = "PATCH", delete = "DELETE" }

/// HTTP client for the OpenPride API.
///
/// - Uses an ephemeral `URLSession` with no cookie storage and no URL cache: the session cookie is
///   attached by hand from the Keychain, so signing out leaves nothing behind on disk.
/// - Every non-GET request carries `X-CSRF-Token` (when signed in) and `Origin` matching the API host.
final class APIClient: @unchecked Sendable {
    let environment: AppEnvironment
    let credentials: SessionCredentials
    private var session: URLSession
    private let configuration: URLSessionConfiguration
    var preferredLocale: () -> String = { L10n.apiLocale }

    static func ephemeralConfiguration() -> URLSessionConfiguration {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 25
        c.waitsForConnectivity = false
        return c
    }

    init(environment: AppEnvironment, credentials: SessionCredentials, configuration: URLSessionConfiguration = APIClient.ephemeralConfiguration()) {
        self.environment = environment
        self.credentials = credentials
        self.configuration = configuration
        self.session = URLSession(configuration: configuration)
    }

    // MARK: Request building

    func makeRequest(_ method: HTTPMethod, _ path: String, query: [String: String?] = [:], body: Encodable? = nil,
                     idempotencyKey: String? = nil) throws -> URLRequest {
        var comps = URLComponents(url: environment.baseURL, resolvingAgainstBaseURL: false)!
        comps.path = path.hasPrefix("/") ? path : "/" + path
        let items = query.compactMap { k, v in v.flatMap { $0.isEmpty ? nil : URLQueryItem(name: k, value: $0) } }
            .sorted { $0.name < $1.name }
        if !items.isEmpty { comps.queryItems = items }
        guard let url = comps.url else { throw APIError.invalid("bad_url") }
        var req = URLRequest(url: url)
        req.httpMethod = method.rawValue
        req.httpShouldHandleCookies = false
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(preferredLocale(), forHTTPHeaderField: "Accept-Language")
        // The app never sends the member's location; the API must not require or infer one (spec §3).
        req.setValue("optional", forHTTPHeaderField: "x-op-geo")
        if let cookie = credentials.cookieValue, !cookie.isEmpty {
            req.setValue("\(credentials.cookieName)=\(cookie)", forHTTPHeaderField: "Cookie")
        }
        if method != .get {
            req.setValue(environment.origin, forHTTPHeaderField: "Origin")
            if let csrf = credentials.csrf { req.setValue(csrf, forHTTPHeaderField: "X-CSRF-Token") }
        }
        if let idempotencyKey { req.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key") }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try OPJSON.encoder().encode(AnyEncodable(body))
        } else if method != .get && method != .delete {
            // Fastify rejects an empty body with a JSON content type; send `{}` for bodiless writes.
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = Data("{}".utf8)
        }
        return req
    }

    // MARK: Sending

    func send<T: Decodable>(_ method: HTTPMethod, _ path: String, query: [String: String?] = [:], body: Encodable? = nil,
                            idempotencyKey: String? = nil, as type: T.Type = T.self) async throws -> T {
        let req = try makeRequest(method, path, query: query, body: body, idempotencyKey: idempotencyKey)
        let (data, http) = try await perform(req)
        captureSessionCookie(from: http)
        try Self.check(http, data)
        do { return try OPJSON.decoder().decode(T.self, from: data) }
        catch { throw APIError.decoding(String(describing: error)) }
    }

    @discardableResult
    func sendIgnoringBody(_ method: HTTPMethod, _ path: String, body: Encodable? = nil) async throws -> Int {
        let req = try makeRequest(method, path, body: body)
        let (data, http) = try await perform(req)
        captureSessionCookie(from: http)
        try Self.check(http, data)
        return http.statusCode
    }

    func rawData(_ req: URLRequest) async throws -> (Data, HTTPURLResponse) { try await perform(req) }

    private func perform(_ req: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw APIError.transport("no_http") }
            return (data, http)
        } catch let e as URLError {
            switch e.code {
            case .cancelled: throw CancellationError()
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .timedOut:
                throw APIError.offline
            default: throw APIError.transport(e.localizedDescription)
            }
        }
    }

    static func check(_ http: HTTPURLResponse, _ data: Data) throws {
        guard !(200..<300).contains(http.statusCode) else { return }
        let code = (try? JSONDecoder().decode(APIErrorBody.self, from: data))?.error
        switch http.statusCode {
        case 401: throw APIError.unauthorized
        case 403: throw APIError.forbidden(code ?? "forbidden")
        case 404: throw APIError.notFound
        case 409: throw APIError.conflict(code ?? "conflict")
        case 400, 422: throw APIError.invalid(code ?? "invalid")
        case 429: throw APIError.rateLimited
        default: throw APIError.server(http.statusCode, code)
        }
    }

    /// Stores the `Set-Cookie` session value (login/signup) or wipes it when the server clears it.
    func captureSessionCookie(from http: HTTPURLResponse) {
        guard let url = http.url else { return }
        var fields: [String: String] = [:]
        for (k, v) in http.allHeaderFields { if let k = k as? String, let v = v as? String { fields[k] = v } }
        guard fields.keys.contains(where: { $0.lowercased() == "set-cookie" }) else { return }
        for cookie in HTTPCookie.cookies(withResponseHeaderFields: fields, for: url)
        where SessionCredentials.acceptedCookieNames.contains(cookie.name) {
            if cookie.value.isEmpty || (cookie.expiresDate.map { $0 < Date() } ?? false) {
                credentials.wipe()
            } else {
                credentials.saveCookie(name: cookie.name, value: cookie.value)
            }
        }
    }

    /// Drops in-flight connections and any transient state of the underlying session.
    func resetTransport() async {
        await session.reset()
        session.invalidateAndCancel()
        session = URLSession(configuration: configuration)
    }

    static func newIdempotencyKey() -> String { UUID().uuidString.lowercased() }
}

struct AnyEncodable: Encodable {
    let value: Encodable
    init(_ value: Encodable) { self.value = value }
    func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
}
