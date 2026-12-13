import XCTest
@testable import OpenPride

@MainActor
final class SessionWipeTests: XCTestCase {
    private var service = ""

    override func setUp() {
        super.setUp()
        service = "run.openpride.app.tests.\(UUID().uuidString)"
        MockURLProtocol.reset()
    }
    override func tearDown() {
        KeychainStore(service: service).removeAll()
        super.tearDown()
    }

    func testKeychainRoundTripAndRemoveAll() {
        let kc = KeychainStore(service: service)
        kc.set("v1", for: "a")
        kc.set("v2", for: "b")
        XCTAssertEqual(kc.string(for: "a"), "v1")
        kc.set("v3", for: "a")
        XCTAssertEqual(kc.string(for: "a"), "v3")
        kc.removeAll()
        XCTAssertNil(kc.string(for: "a"))
        XCTAssertNil(kc.string(for: "b"))
    }

    func testSignInThenSignOutWipesKeychainAndMemberState() async throws {
        let me = String(data: try fixture("me"), encoding: .utf8)!
        MockURLProtocol.stub("/api/v1/auth/login", headers: ["Set-Cookie": "__Host-op_session=raw-xyz; Path=/; HttpOnly; Secure"], json: me)
        MockURLProtocol.stub("/api/v1/auth/logout", headers: ["Set-Cookie": "__Host-op_session=; Path=/; Expires=Thu, 01 Jan 1970 00:00:00 GMT"], json: #"{"ok":true}"#)

        let kc = KeychainStore(service: service)
        let app = AppModel(environment: .dev, store: kc, configuration: MockURLProtocol.configuration())
        try await app.signIn(email: "ana@example.com", password: "pw")
        XCTAssertTrue(app.isSignedIn)
        XCTAssertEqual(kc.string(for: SessionCredentials.cookieKey), "raw-xyz")
        XCTAssertEqual(kc.string(for: SessionCredentials.csrfKey), "csrf-token-abc")

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("op-test-export-\(UUID().uuidString).json")
        try Data("{}".utf8).write(to: tmp)
        app.privateTempFiles.append(tmp)
        app.navigate(.route(.saved))
        let epoch = app.sessionEpoch

        await app.signOut()

        let logout = try XCTUnwrap(MockURLProtocol.recorded().first { $0.url?.path == "/api/v1/auth/logout" })
        XCTAssertEqual(logout.value(forHTTPHeaderField: "X-CSRF-Token"), "csrf-token-abc", "logout is CSRF-protected")
        XCTAssertEqual(logout.value(forHTTPHeaderField: "Cookie"), "__Host-op_session=raw-xyz")

        XCTAssertFalse(app.isSignedIn)
        XCTAssertNil(kc.string(for: SessionCredentials.cookieKey))
        XCTAssertNil(kc.string(for: SessionCredentials.csrfKey))
        XCTAssertNil(kc.string(for: SessionCredentials.cookieNameKey))
        XCTAssertFalse(app.credentials.hasSession)
        XCTAssertFalse(FileManager.default.fileExists(atPath: tmp.path), "private temp files are deleted")
        XCTAssertTrue(app.myLifePath.isEmpty)
        XCTAssertGreaterThan(app.sessionEpoch, epoch)

        // Subsequent requests carry no session.
        let req = try app.api.makeRequest(.get, "/api/v1/me/home")
        XCTAssertNil(req.value(forHTTPHeaderField: "Cookie"))
    }

    func testSignOutWipesEvenWhenServerUnreachable() async throws {
        let kc = KeychainStore(service: service)
        let creds = SessionCredentials(store: kc)
        creds.saveCookie(name: "__Host-op_session", value: "stale")
        creds.saveCSRF("t")
        MockURLProtocol.stub("/api/v1/auth/logout", status: 500, json: #"{"error":"internal"}"#)
        let app = AppModel(environment: .dev, store: kc, configuration: MockURLProtocol.configuration())
        await app.signOut()
        XCTAssertNil(kc.string(for: SessionCredentials.cookieKey))
        XCTAssertNil(kc.string(for: SessionCredentials.csrfKey))
    }

    /// Cold launch with a stored session: screens keyed on `sessionEpoch` (Home) must reload as signed in.
    func testRestoringStoredSessionBumpsSessionEpoch() async throws {
        let kc = KeychainStore(service: service)
        let creds = SessionCredentials(store: kc)
        creds.saveCookie(name: "__Host-op_session", value: "stored")
        MockURLProtocol.stub("/api/v1/me", json: String(data: try fixture("me"), encoding: .utf8)!)
        let app = AppModel(environment: .dev, store: kc, configuration: MockURLProtocol.configuration())
        let epoch = app.sessionEpoch
        await app.restore()
        XCTAssertTrue(app.isSignedIn)
        XCTAssertGreaterThan(app.sessionEpoch, epoch)
    }
}
