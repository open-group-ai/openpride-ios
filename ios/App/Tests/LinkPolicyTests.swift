import XCTest
@testable import OpenPride

/// Link policy v1: the Swift port must classify the shared vectors (`Fixtures/linkPolicy.vectors.json`, a verbatim
/// copy of `packages/shared/src/linkPolicy.vectors.json`) exactly like the web/API reference.
final class LinkPolicyTests: XCTestCase {
    private struct Vectors: Decodable {
        struct URLVector: Decodable {
            let url: String
            let expected: String
            enum CodingKeys: String, CodingKey { case url, expected = "class" }
        }
        struct TextVector: Decodable {
            let text: String
            let isPrivate: Bool
            enum CodingKeys: String, CodingKey { case text, isPrivate = "private" }
        }
        let version: Int
        let urls: [URLVector]
        let text: [TextVector]
    }

    private func vectors() throws -> Vectors {
        try JSONDecoder().decode(Vectors.self, from: fixture("linkPolicy.vectors"))
    }

    override func setUp() { MockURLProtocol.reset() }

    func testVectorsMatchThePolicyVersion() throws {
        let v = try vectors()
        XCTAssertEqual(v.version, LinkPolicy.version)
        XCTAssertFalse(v.urls.isEmpty)
        XCTAssertFalse(v.text.isEmpty)
    }

    func testEveryURLVector() throws {
        for v in try vectors().urls {
            XCTAssertEqual(LinkPolicy.classifyLink(v.url).linkClass.rawValue, v.expected, v.url)
        }
    }

    func testEveryTextVector() throws {
        for v in try vectors().text {
            XCTAssertEqual(LinkPolicy.findPrivateAccess(v.text) != nil, v.isPrivate, v.text)
        }
    }

    func testReasonsAndHelpers() {
        XCTAssertEqual(LinkPolicy.classifyLink("https://zoom.us/j/00000000000"), LinkVerdict(.privateAccess, .meetingLink))
        XCTAssertEqual(LinkPolicy.classifyLink("https://user:secret@organizer.example-pride.org/event"), LinkVerdict(.privateAccess, .userinfo))
        XCTAssertEqual(LinkPolicy.classifyLink("https://organizer.example-pride.org/event?passcode=000000"), LinkVerdict(.privateAccess, .credential))
        XCTAssertEqual(LinkPolicy.classifyLink("https://www.google.com/url?q=https%3A%2F%2Fzoom.us%2Fj%2F00000000000"), LinkVerdict(.privateAccess, .nestedMeetingLink))
        XCTAssertEqual(LinkPolicy.classifyLink("https://bit.ly/synthetic000"), LinkVerdict(.ambiguous, .shortener))
        XCTAssertEqual(LinkPolicy.classifyLink("https://zoom.us/"), LinkVerdict(.ambiguous, .conferenceHost))
        XCTAssertEqual(LinkPolicy.classifyLink("http://organizer.example-pride.org/event"), LinkVerdict(.invalid, .notHttps))
        XCTAssertEqual(LinkPolicy.classifyLink(nil), LinkVerdict(.invalid, .invalidURL))
        XCTAssertEqual(LinkPolicy.classifyLink("https://zoom.us/webinar/register/WN_synthetic000"), LinkVerdict(.publicRegistration, nil))
        XCTAssertTrue(LinkPolicy.isPublicLink("https://lisboa-pride-example.pt/events/book-club"))
        XCTAssertTrue(LinkPolicy.isPublicLink("https://zoom.us/webinar/register/WN_synthetic000"))
        XCTAssertFalse(LinkPolicy.isPublicLink("https://meet.google.com/aaa-bbbb-ccc"))
        XCTAssertEqual(LinkPolicy.findPrivateAccess("Meeting ID: 000 0000 0000"), .meetingPasscode)
        XCTAssertNil(LinkPolicy.findPrivateAccess(nil))
        XCTAssertNil(LinkPolicy.findPrivateAccess(""))
    }

    func testCaptureRefusalCodes() {
        XCTAssertEqual(LinkPolicy.captureRefusal("https://meet.google.com/aaa-bbbb-ccc"), "meeting_link")
        XCTAssertEqual(LinkPolicy.captureRefusal("  https://teams.live.com/meet/0000000000000 "), "meeting_link")
        XCTAssertEqual(LinkPolicy.captureRefusal("https://tinyurl.com/synthetic000"), "meeting_link")
        XCTAssertEqual(LinkPolicy.captureRefusal("Join https://zoom.us/j/00000000000 Passcode: 123456"), "meeting_link")
        XCTAssertEqual(LinkPolicy.captureRefusal("https://organizer.example-pride.org/event#pwd=synthetic"), "private_url")
        XCTAssertNil(LinkPolicy.captureRefusal("https://lisboa-pride-example.pt/events/book-club"))
        XCTAssertNil(LinkPolicy.captureRefusal("https://zoom.us/webinar/register/WN_synthetic000"))
        XCTAssertEqual(LinkPolicy.captureRefusal("http://organizer.example-pride.org/event"), "invalid_url")
        for host in ["service.onion", "localhost.localdomain", "router.home.arpa", "dev.openpride.run"] {
            XCTAssertEqual(LinkPolicy.captureRefusal("https://\(host)/event"), "private_url")
        }
    }

    @MainActor
    func testCaptureCheckRefusesARoomLinkWithoutCallingTheAPI() async {
        let creds = SessionCredentials(store: MemorySecretStore())
        creds.saveCookie(name: "__Host-op_session", value: "s")
        creds.saveCSRF("csrf")
        let api = APIClient(environment: .dev, credentials: creds, configuration: MockURLProtocol.configuration())
        let model = CaptureModel(input: "https://us06web.zoom.us/j/00000000000?pwd=synthetic")
        await model.runCheck(api)
        XCTAssertEqual(model.error, .invalid("meeting_link"))
        XCTAssertNil(model.check)
        XCTAssertTrue(MockURLProtocol.recorded().isEmpty)
        XCTAssertNotEqual(InlineError.text(.invalid("meeting_link")), "error.meeting_link")
    }
}
