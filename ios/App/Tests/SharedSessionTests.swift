import XCTest
@testable import OpenPride

/// The Share Extension reads the session from a mirrored store in a shared Keychain access group.
/// Sign-in writes reach both stores; sign-out leaves nothing in either.
final class SharedSessionTests: XCTestCase {
    private let keys = [SessionCredentials.cookieKey, SessionCredentials.cookieNameKey, SessionCredentials.csrfKey]

    func testMirrorCatchesUpWithAnExistingSessionAndFollowsWrites() {
        let primary = MemorySecretStore(), mirror = MemorySecretStore()
        SessionCredentials(store: primary).saveCookie(name: "__Host-op_session", value: "before")
        let creds = SessionCredentials(store: MirroredSecretStore(primary: primary, mirror: mirror, keys: keys))
        XCTAssertEqual(mirror.string(for: SessionCredentials.cookieKey), "before", "a session saved before sharing is mirrored")

        creds.saveCookie(name: "__Host-op_session", value: "after")
        creds.saveCSRF("csrf-1")
        let shared = SessionCredentials(store: mirror)
        XCTAssertEqual(shared.cookieValue, "after")
        XCTAssertEqual(shared.cookieName, "__Host-op_session")
        XCTAssertEqual(shared.csrf, "csrf-1")
    }

    func testWipeClearsTheSharedCopyToo() {
        let primary = MemorySecretStore(), mirror = MemorySecretStore()
        let creds = SessionCredentials(store: MirroredSecretStore(primary: primary, mirror: mirror, keys: keys))
        creds.saveCookie(name: "__Host-op_session", value: "s")
        creds.saveCSRF("c")
        creds.wipe()
        XCTAssertFalse(SessionCredentials(store: mirror).hasSession)
        XCTAssertNil(mirror.string(for: SessionCredentials.csrfKey))
        XCTAssertFalse(creds.hasSession)
    }

    func testMirrorDropsAStaleSharedSessionWhenTheAppIsSignedOut() {
        let primary = MemorySecretStore(), mirror = MemorySecretStore()
        mirror.set("stale", for: SessionCredentials.cookieKey)
        _ = MirroredSecretStore(primary: primary, mirror: mirror, keys: keys)
        XCTAssertNil(mirror.string(for: SessionCredentials.cookieKey))
    }

    func testNoSharingWithoutAConfiguredGroup() {
        // The unit-test host is the Debug app; Release leaves OPSharedKeychainGroup empty.
        XCTAssertNil(SharedSession.accessGroup(bundle: Bundle(for: Self.self)))
    }

    // MARK: Share Extension request and result

    func testShareRequestUsesTheSharedSessionAndIosSurface() throws {
        let creds = SessionCredentials(store: MemorySecretStore())
        XCTAssertNil(ShareCapture.createRequest(link: "https://a.org/e", environment: .dev, credentials: creds), "no session, no request")
        creds.saveCookie(name: "__Host-op_session", value: "s1")
        creds.saveCSRF("c1")
        let req = try XCTUnwrap(ShareCapture.createRequest(link: "https://a.org/e?x=1", environment: .dev, credentials: creds))
        XCTAssertEqual(req.url?.absoluteString, "https://dev.openpride.run/api/v1/me/inbox")
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Cookie"), "__Host-op_session=s1")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Origin"), "https://dev.openpride.run")
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-CSRF-Token"), "c1")
        let body = try JSONDecoder().decode([String:String].self, from: XCTUnwrap(req.httpBody))
        XCTAssertEqual(body["kind"], "link")
        XCTAssertEqual(body["value"], "https://a.org/e?x=1")
        XCTAssertNotNil(UUID(uuidString: body["idempotencyKey"] ?? ""))
        for kind in ["poster", "invite"] {
            let request = try XCTUnwrap(ShareCapture.inboxRequest(kind: kind, value: "abc", environment: .dev, credentials: creds))
            XCTAssertEqual(request.url?.path, kind == "poster" ? "/api/v1/me/inbox/poster" : "/api/v1/me/inbox")
        }
    }

    func testShareLinkFromSharedText() {
        XCTAssertEqual(ShareCapture.link(from: [nil, "Vem! https://openpride.run/events/community-picnic."]), "https://openpride.run/events/community-picnic")
        for host in ["dev", "staging", "qa"] {
            XCTAssertNil(ShareCapture.link(from: ["https://\(host).openpride.run/events/demo-community-picnic"]))
        }
        XCTAssertNil(ShareCapture.link(from: ["http://plain.org/e", "no link"]))
    }

    func testShareOutcomes() {
        let matched = #"{"capture":{"state":"matched","host":"dev.openpride.run","draft":null,"event":{"title":"Demo: Community picnic","starts_at":"2027-06-20T10:00:00.000Z","timezone":"Europe/Lisbon"}},"removed":[],"resumed":true}"#
        XCTAssertEqual(ShareCapture.outcome(status: 200, data: Data(matched.utf8)),
                       .saved(.init(state: "matched", title: "Demo: Community picnic", host: "dev.openpride.run", startsAt: "2027-06-20T10:00:00.000Z", timezone: "Europe/Lisbon", resumed: true)))
        let draft = #"{"capture":{"state":"draft","host":"tickets.example.org","draft":{"title":"","starts_at":null},"event":null},"resumed":false}"#
        XCTAssertEqual(ShareCapture.outcome(status: 201, data: Data(draft.utf8)),
                       .saved(.init(state: "draft", title: nil, host: "tickets.example.org", startsAt: nil, resumed: false)))
        XCTAssertEqual(ShareCapture.outcome(status: 401, data: Data(#"{"error":"auth_required"}"#.utf8)), .signInNeeded)
        XCTAssertEqual(ShareCapture.outcome(status: 403, data: Data(#"{"error":"csrf"}"#.utf8)), .signInNeeded)
        XCTAssertEqual(ShareCapture.outcome(status: 400, data: Data(#"{"error":"private_url"}"#.utf8)), .failed(code: "private_url"))
        XCTAssertEqual(ShareCapture.outcome(status: 502, data: Data("<html>".utf8)), .failed(code: nil))
    }
}
