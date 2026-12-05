import XCTest
@testable import OpenPride

final class APIClientTests: XCTestCase {
    private func client(cookie: String? = nil, csrf: String? = nil, env: AppEnvironment = .dev) -> APIClient {
        let creds = SessionCredentials(store: MemorySecretStore())
        if let cookie { creds.saveCookie(name: "__Host-op_session", value: cookie) }
        creds.saveCSRF(csrf)
        let c = APIClient(environment: env, credentials: creds)
        c.preferredLocale = { "pt-PT" }
        return c
    }

    func testGetHasNoCSRFOrOriginButCarriesCookie() throws {
        let req = try client(cookie: "raw-session", csrf: "tok").makeRequest(.get, "/api/v1/events", query: ["city": "Lisboa", "free": "true", "q": ""])
        XCTAssertEqual(req.httpMethod, "GET")
        XCTAssertEqual(req.url?.absoluteString, "https://dev.openpride.run/api/v1/events?city=Lisboa&free=true")
        XCTAssertNil(req.value(forHTTPHeaderField: "X-CSRF-Token"))
        XCTAssertNil(req.value(forHTTPHeaderField: "Origin"))
        XCTAssertEqual(req.value(forHTTPHeaderField: "Cookie"), "__Host-op_session=raw-session")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Accept-Language"), "pt-PT")
        XCTAssertNil(req.httpBody)
    }

    func testPostCarriesCSRFAndOriginOfAPIHost() throws {
        let prod = try client(cookie: "s", csrf: "csrf-123", env: .production).makeRequest(.post, "/api/v1/posts/abc/react")
        XCTAssertEqual(prod.value(forHTTPHeaderField: "X-CSRF-Token"), "csrf-123")
        XCTAssertEqual(prod.value(forHTTPHeaderField: "Origin"), "https://openpride.run")
        XCTAssertEqual(prod.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(prod.httpBody, Data("{}".utf8))
        let dev = try client(cookie: "s", csrf: "x").makeRequest(.delete, "/api/v1/me/saved/event/1")
        XCTAssertEqual(dev.value(forHTTPHeaderField: "Origin"), "https://dev.openpride.run")
        XCTAssertEqual(dev.value(forHTTPHeaderField: "X-CSRF-Token"), "x")
    }

    func testSignedOutRequestsHaveNoCookie() throws {
        let req = try client().makeRequest(.post, "/api/v1/concierge", body: ConciergeBody(message: "hi", runId: nil, locale: "pt-PT", city: nil))
        XCTAssertNil(req.value(forHTTPHeaderField: "Cookie"))
        XCTAssertNil(req.value(forHTTPHeaderField: "X-CSRF-Token"))
        let json = try XCTUnwrap(req.httpBody.flatMap { String(data: $0, encoding: .utf8) })
        XCTAssertEqual(json, #"{"locale":"pt-PT","message":"hi"}"#, "nil runId must be omitted, not null")
    }

    func testRSVPSendsIdempotencyKeyAndStatus() throws {
        let c = client(cookie: "s", csrf: "t")
        let req = try c.makeRequest(.post, "/api/v1/events/e1/rsvp", body: RSVPBody(status: "going"), idempotencyKey: "key-1")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Idempotency-Key"), "key-1")
        XCTAssertEqual(String(data: req.httpBody!, encoding: .utf8), #"{"status":"going"}"#)
        XCTAssertNotEqual(APIClient.newIdempotencyKey(), APIClient.newIdempotencyKey())
        XCTAssertLessThanOrEqual(APIClient.newIdempotencyKey().count, 80)
    }

    func testSignupBodyAcceptsTerms() throws {
        let req = try client().makeRequest(.post, "/api/v1/auth/signup", body: SignupBody(email: "a@b.pt", password: "0123456789", displayName: "A", acceptTerms: true))
        let obj = try JSONSerialization.jsonObject(with: req.httpBody!) as? [String: Any]
        XCTAssertEqual(obj?["acceptTerms"] as? Bool, true)
        XCTAssertEqual(obj?["displayName"] as? String, "A")
    }

    func testErrorMapping() {
        func map(_ status: Int, _ body: String) -> APIError? {
            let r = HTTPURLResponse(url: URL(string: "https://x")!, statusCode: status, httpVersion: nil, headerFields: nil)!
            do { try APIClient.check(r, Data(body.utf8)); return nil } catch { return error as? APIError }
        }
        XCTAssertNil(map(200, "{}"))
        XCTAssertEqual(map(401, #"{"error":"unauthorized"}"#), .unauthorized)
        XCTAssertEqual(map(403, #"{"error":"csrf"}"#), .forbidden("csrf"))
        XCTAssertEqual(map(409, #"{"error":"external_provider"}"#), .conflict("external_provider"))
        XCTAssertEqual(map(429, #"{"error":"rate_limited"}"#), .rateLimited)
        XCTAssertEqual(map(404, ""), .notFound)
        XCTAssertEqual(map(503, #"{"error":"unavailable"}"#), .server(503, "unavailable"))
    }

    func testLoginStoresSessionCookieFromSetCookie() async throws {
        MockURLProtocol.reset()
        MockURLProtocol.stub("/api/v1/auth/login", headers: ["Set-Cookie": "__Host-op_session=raw-abc; Path=/; HttpOnly; Secure; SameSite=Lax"],
                             json: String(data: try fixture("me"), encoding: .utf8)!)
        let creds = SessionCredentials(store: MemorySecretStore())
        let c = APIClient(environment: .dev, credentials: creds, configuration: MockURLProtocol.configuration())
        let r = try await c.login(email: "ana@example.com", password: "pw")
        XCTAssertEqual(r.csrf, "csrf-token-abc")
        XCTAssertEqual(creds.cookieValue, "raw-abc")
        XCTAssertEqual(creds.cookieName, "__Host-op_session")
        let sent = try XCTUnwrap(MockURLProtocol.recorded().last)
        XCTAssertEqual(sent.value(forHTTPHeaderField: "Origin"), "https://dev.openpride.run")
    }
}
