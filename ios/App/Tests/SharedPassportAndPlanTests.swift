import XCTest
@testable import OpenPride

/// OP-IOS-002 (shared Passport links) and OP-IOS-003 (add to plan) against stubbed API responses.
final class SharedPassportAndPlanTests: XCTestCase {
    private let token = "AbCdEfGhIjKlMnOpQrStUv_-12"

    override func setUp() { MockURLProtocol.reset() }

    private func client() -> APIClient {
        let creds = SessionCredentials(store: MemorySecretStore())
        creds.saveCookie(name: "__Host-op_session", value: "s")
        creds.saveCSRF("csrf")
        return APIClient(environment: .dev, credentials: creds, configuration: MockURLProtocol.configuration())
    }

    func testSharedPassportLinksResolveOnBothHostsAndScheme() {
        XCTAssertEqual(DeepLinks.resolve(URL(string: "https://openpride.run/passport/shared/\(token)")!), .route(.passportShared(token)))
        XCTAssertEqual(DeepLinks.resolve(URL(string: "https://dev.openpride.run/en/passport/shared/\(token)")!), .route(.passportShared(token)))
        XCTAssertEqual(DeepLinks.resolve(URL(string: "openpride://passport/shared/\(token)")!), .route(.passportShared(token)))
        XCTAssertNil(DeepLinks.resolve(URL(string: "https://openpride.run/passport/shared/")!))
        XCTAssertNil(DeepLinks.resolve(URL(string: "https://openpride.run/passport/shared/..%2Fadmin")!))
        XCTAssertNil(DeepLinks.resolve(URL(string: "https://openpride.run/passport/other")!))
        XCTAssertEqual(DeepLinks.resolve(URL(string: "https://openpride.run/passport")!), .route(.passport))
        XCTAssertEqual(DeepLink.route(.passportShared(token)).tab, .myLife)
    }

    func testSharedPassportEntryDecodesWithPublicRef() async throws {
        MockURLProtocol.stub("/api/v1/passport/shared/\(token)", json: #"""
        {"entry":{"kind":"checkin_self","ref_kind":"place","title":"Café Rosa","body":"Lovely","occurred_on":"2026-12-04",
         "attestation":"self_reported","shared_at":"2026-12-05T10:00:00Z","ref":{"kind":"place","id":"p1","slug":"cafe-rosa","name":"Café Rosa"}}}
        """#)
        let e = try await client().sharedPassportEntry(token: token)
        XCTAssertEqual(e.title, "Café Rosa")
        XCTAssertTrue(e.isSelfReported)
        XCTAssertEqual(e.ref?.name, "Café Rosa")
        XCTAssertEqual(e.refRoute, .place("cafe-rosa"))
        XCTAssertEqual(MockURLProtocol.recorded().first?.httpMethod, "GET")
    }

    func testSharedPassportPrivateRefStaysHidden() throws {
        let e = try OPJSON.decoder().decode(SharedPassportResponse.self, from: Data(#"{"entry":{"kind":"note","ref_kind":"plan","title":"Weekend","body":"","occurred_on":null,"attestation":"self_reported","shared_at":null,"ref":null}}"#.utf8)).entry
        XCTAssertNil(e.ref)
        XCTAssertNil(e.refRoute)
    }

    func testRevokedOrExpiredSharedLinkIsNotFound() async {
        MockURLProtocol.stub("/api/v1/passport/shared/\(token)", status: 404, json: #"{"error":"not_found"}"#)
        do { _ = try await client().sharedPassportEntry(token: token); XCTFail("expected not found") }
        catch { XCTAssertEqual(error as? APIError, .notFound) }
    }

    func testAddToPlanPostsKindAndRefIdAndReturnsCreatedId() async throws {
        MockURLProtocol.stub("/api/v1/plans/p1/items", status: 201, json: #"{"id":"item-9"}"#)
        let id = try await client().addPlanItem(planId: "p1", kind: "event", refId: "0b6e3f9a-2c1d-4e5f-8a7b-9c0d1e2f3a4b")
        XCTAssertEqual(id, "item-9")
        let req = try XCTUnwrap(MockURLProtocol.recorded().first)
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-CSRF-Token"), "csrf")
        let body = try XCTUnwrap(Self.body(of: req))
        XCTAssertEqual(body, #"{"kind":"event","note":"","refId":"0b6e3f9a-2c1d-4e5f-8a7b-9c0d1e2f3a4b"}"#)
    }

    func testAddToPlanSurfacesServerErrors() async {
        MockURLProtocol.stub("/api/v1/plans/p1/items", status: 409, json: #"{"error":"plan_full"}"#)
        do { try await client().addPlanItem(planId: "p1", kind: "place", refId: "x"); XCTFail("expected conflict") }
        catch {
            XCTAssertEqual(error as? APIError, .conflict("plan_full"))
            XCTAssertEqual(InlineError.text(.conflict("plan_full")), L("error.plan_full"))
        }
    }

    private static func body(of req: URLRequest) -> String? {
        if let d = req.httpBody { return String(data: d, encoding: .utf8) }
        guard let s = req.httpBodyStream else { return nil }
        s.open(); defer { s.close() }
        var data = Data(); var buf = [UInt8](repeating: 0, count: 4096)
        while s.hasBytesAvailable { let n = s.read(&buf, maxLength: buf.count); if n <= 0 { break }; data.append(buf, count: n) }
        return String(data: data, encoding: .utf8)
    }
}
