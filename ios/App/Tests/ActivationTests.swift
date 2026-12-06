import UIKit
import XCTest
@testable import OpenPride

/// Topic follows, "For you", optional onboarding and poster/PDF intake (web release f898640).
final class ActivationTests: XCTestCase {
    @MainActor private func mockClient() -> APIClient {
        let creds = SessionCredentials(store: MemorySecretStore())
        creds.saveCookie(name: "__Host-op_session", value: "s")
        creds.saveCSRF("tok")
        MockURLProtocol.reset()
        return APIClient(environment: .dev, credentials: creds, configuration: MockURLProtocol.configuration())
    }

    // MARK: Decoding

    func testFollowsDecode() throws {
        let json = #"""
        {"cities":[{"slug":"lisboa","name":"Lisboa"}],"categories":["arts","pride"],
         "organizations":[{"id":"o1","slug":"casa-arco-iris","name":"Casa Arco-Íris"}]}
        """#
        let f = try OPJSON.decoder().decode(FollowsResponse.self, from: Data(json.utf8))
        XCTAssertEqual(f.cities, [FollowedCity(slug: "lisboa", name: "Lisboa")])
        XCTAssertEqual(f.categories, ["arts", "pride"])
        XCTAssertEqual(f.organizations.first?.slug, "casa-arco-iris")
        XCTAssertFalse(f.isEmpty)
        let none = try OPJSON.decoder().decode(FollowsResponse.self, from: Data(#"{"cities":[],"categories":[],"organizations":[]}"#.utf8))
        XCTAssertTrue(none.isEmpty)
    }

    @MainActor func testHomeForYouDecodesWhyAndExplains() throws {
        let json = #"""
        {"city":"Lisboa","going":[],"saved":[],"plans":[],"followedOrgEvents":[],"groupsActivity":[],"notifications":[],
         "forYou":[{"id":"e1","slug":"arraial","title":"Arraial","category":"arts","city":"Lisboa","starts_at":"2027-06-12T18:00:00.000Z",
                    "timezone":"Europe/Lisbon","why":["org","city","category","accessible"]},
                   {"id":"e2","slug":"sem-motivo","title":"Outro","why":[]}]}
        """#
        let h = try OPJSON.decoder().decode(HomeResponse.self, from: Data(json.utf8))
        let picks = try XCTUnwrap(h.forYou)
        XCTAssertEqual(picks.count, 2)
        XCTAssertEqual(picks[0].event.slug, "arraial")
        XCTAssertEqual(picks[0].why, ["org", "city", "category", "accessible"])
        XCTAssertEqual(picks[0].explanation, [L("home.why.org"), Lf("home.why.city %@", "Lisboa"),
                                              Lf("home.why.category %@", L10n.category("arts")), L("home.why.accessible")].joined(separator: " · "))
        XCTAssertTrue(picks[0].explanation.contains("Lisboa"))
        XCTAssertFalse(L("home.why.org").hasPrefix("home."), "missing localized string")
        XCTAssertEqual(picks[1].explanation, "")

        // Older API responses without forYou still decode.
        let old = #"{"city":null,"going":[],"saved":[],"plans":[],"followedOrgEvents":[],"groupsActivity":[],"notifications":[]}"#
        XCTAssertNil(try OPJSON.decoder().decode(HomeResponse.self, from: Data(old.utf8)).forYou)
    }

    func testUserOnboardingDecodes() throws {
        let done = #"{"user":{"id":"u","display_name":"Ana","onboarding":{"done":true,"skipped":false,"role":"organizer","accessibility":["step_free"],"at":"2027-01-01T00:00:00Z"}}}"#
        let u = try XCTUnwrap(try OPJSON.decoder().decode(UserResponse.self, from: Data(done.utf8)).user)
        XCTAssertEqual(u.onboarding?.done, true)
        XCTAssertEqual(u.onboarding?.role, "organizer")
        XCTAssertEqual(u.onboarding?.accessibility, ["step_free"])
        // `{}` (column default), null and the fixture all mean "not done yet".
        let empty = try XCTUnwrap(try OPJSON.decoder().decode(UserResponse.self, from: Data(#"{"user":{"id":"u","display_name":"Ana","onboarding":{}}}"#.utf8)).user)
        XCTAssertNotEqual(empty.onboarding?.done, true)
        let fixtureUser = try XCTUnwrap(try OPJSON.decoder().decode(AuthResponse.self, from: fixture("me")).user)
        XCTAssertNil(fixtureUser.onboarding)
    }

    @MainActor func testExtractResponseDecodesEvidenceAndFlags() throws {
        let json = #"""
        {"draft":{"title":"Arraial Pride","summary":null,"category":"pride","starts_at":"2027-06-12T18:00","ends_at":null,
                  "timezone":"Europe/Lisbon","venue_name":"Largo do Intendente","city":"Lisboa","country":"PT","is_free":true,
                  "cost_min":null,"currency":null,"ticket_url":null,"accessibility":["step_free"],"age_suitability":null,"uncertain":["venue_name"]},
         "uncertain":["venue_name","country"],"missing":[],
         "evidence":{"title":"ARRAIAL PRIDE","starts_at":"12 JUN · 18H","venue_name":"Intendente"},
         "source":"pdf","file":{"kind":"pdf","pages":2}}
        """#
        let r = try OPJSON.decoder().decode(ExtractResponse.self, from: Data(json.utf8))
        XCTAssertEqual(r.draft.title, "Arraial Pride")
        XCTAssertEqual(r.quote(for: "title"), "ARRAIAL PRIDE")
        XCTAssertEqual(r.quote(for: "starts_at"), "12 JUN · 18H", "snake_case evidence keys must be found after key conversion")
        XCTAssertEqual(r.quote(for: "venue_name"), "Intendente")
        XCTAssertNil(r.quote(for: "city"))
        XCTAssertTrue(r.isUncertain("venue_name"))
        XCTAssertTrue(r.isUncertain("country"))
        XCTAssertFalse(r.isUncertain("title"))
        XCTAssertTrue(r.isMissing("summary"))
        XCTAssertFalse(r.isMissing("title"))
        XCTAssertEqual(r.value("starts_at"), "2027-06-12 18:00", "a wall-clock time without offset is shown as read")
        XCTAssertEqual(r.value("is_free"), L("intake.yes"))
        XCTAssertEqual(r.value("accessibility"), L("access.need.step_free"))
        XCTAssertEqual(r.value("category"), L10n.category("pride"))
        XCTAssertEqual(r.file?.kind, "pdf")
        XCTAssertEqual(r.file?.pages, 2)
        XCTAssertTrue(r.clipboardText.contains("Arraial Pride"))
        XCTAssertTrue(r.clipboardText.contains("\(L("intake.field.venue_name")): Largo do Intendente (\(L("intake.check")))"))
        for f in ExtractResponse.fields { XCTAssertNotEqual(L("intake.field.\(f)"), "intake.field.\(f)", "missing label for \(f)") }

        let image = try OPJSON.decoder().decode(ExtractResponse.self, from: Data(#"{"draft":{"title":null},"uncertain":["title"],"missing":["title"],"evidence":{},"source":"image","file":{"kind":"image","metadataRemoved":true}}"#.utf8))
        XCTAssertEqual(image.file?.metadataRemoved, true)
        XCTAssertTrue(image.isMissing("title"))
    }

    // MARK: API client

    @MainActor func testTopicAndOrganizationFollowPaths() async throws {
        let c = mockClient()
        MockURLProtocol.stub("/api/v1/me/follows/city/lisboa", json: #"{"following":true}"#)
        MockURLProtocol.stub("/api/v1/me/follows/category/arts", json: #"{"following":false}"#)
        MockURLProtocol.stub("/api/v1/me/follows/organization/o1", json: #"{"following":true}"#)
        let city = try await c.setTopicFollow(.city, key: "lisboa", following: true)
        XCTAssertTrue(city)
        let cat = try await c.setTopicFollow(.category, key: "arts", following: false)
        XCTAssertFalse(cat)
        let org = try await c.setFollow(orgId: "o1", following: true)
        XCTAssertTrue(org)
        _ = try await c.setTopicFollow(.category, key: "arts", following: true)
        _ = try await c.setFollow(orgId: "o1", following: false)
        let sent = MockURLProtocol.recorded().map { "\($0.httpMethod ?? "") \($0.url?.path ?? "")" }
        XCTAssertEqual(sent, ["PUT /api/v1/me/follows/city/lisboa", "DELETE /api/v1/me/follows/category/arts",
                              "PUT /api/v1/me/follows/organization/o1", "PUT /api/v1/me/follows/category/arts",
                              "DELETE /api/v1/me/follows/organization/o1"])
        XCTAssertTrue(MockURLProtocol.recorded().allSatisfy { $0.value(forHTTPHeaderField: "X-CSRF-Token") == "tok" })

        MockURLProtocol.stub("/api/v1/me/follows", json: #"{"cities":[],"categories":["arts"],"organizations":[]}"#)
        let f = try await c.follows()
        XCTAssertEqual(f.categories, ["arts"])
        XCTAssertEqual(MockURLProtocol.recorded().last?.httpMethod, "GET")
    }

    @MainActor func testOnboardingBodies() async throws {
        let enc = { (b: OnboardingBody) in String(data: try OPJSON.encoder().encode(b), encoding: .utf8) }
        XCTAssertEqual(try enc(.skip), #"{"skipped":true}"#)
        XCTAssertEqual(try enc(.choices(citySlug: "lisboa", locale: "en", categories: ["arts", "pride"], accessibility: ["step_free"], role: "organizer")),
                       #"{"accessibility":["step_free"],"categories":["arts","pride"],"citySlug":"lisboa","locale":"en","role":"organizer"}"#)
        // No city and "prefer not to say" are omitted, never sent as identity data.
        XCTAssertEqual(try enc(.choices(citySlug: "", locale: "pt-PT", categories: [], accessibility: [], role: "")),
                       #"{"accessibility":[],"categories":[],"locale":"pt-PT"}"#)

        let c = mockClient()
        MockURLProtocol.stub("/api/v1/me/onboarding", json: #"{"user":{"id":"u","display_name":"Ana","onboarding":{"done":true,"skipped":true}}}"#)
        let u = try await c.saveOnboarding(.skip)
        XCTAssertEqual(u?.onboarding?.skipped, true)
        let sent = try XCTUnwrap(MockURLProtocol.recorded().last)
        XCTAssertEqual(sent.httpMethod, "PUT")
        XCTAssertEqual(sent.url?.path, "/api/v1/me/onboarding")

        MockURLProtocol.stub("/api/v1/me/onboarding", status: 422, json: #"{"error":"unknown_city"}"#)
        do { _ = try await c.saveOnboarding(.choices(citySlug: "nowhere", locale: "en", categories: [], accessibility: [], role: nil)); XCTFail("expected unknown_city") }
        catch let e as APIError { XCTAssertEqual(InlineError.text(e), L("error.unknown_city")) }
    }

    @MainActor func testExtractBodyAndErrorMapping() async throws {
        let file = ExtractBody.File(name: "poster.jpg", mime: "image/jpeg", dataBase64: "AAEC")
        let req = try APIClient(environment: .dev, credentials: SessionCredentials(store: MemorySecretStore()))
            .makeRequest(.post, "/api/v1/organize/extract", body: ExtractBody(file: file))
        XCTAssertEqual(String(data: try XCTUnwrap(req.httpBody), encoding: .utf8),
                       #"{"file":{"data_base64":"AAEC","mime":"image\/jpeg","name":"poster.jpg"}}"#, "JSONEncoder escapes the slash; the API parses it the same")

        let c = mockClient()
        MockURLProtocol.stub("/api/v1/organize/extract", json: #"{"draft":{"title":"Arraial"},"uncertain":[],"missing":[],"evidence":{"title":"Arraial"},"source":"image","file":{"kind":"image","metadataRemoved":true}}"#)
        let r = try await c.extractEvent(file)
        XCTAssertEqual(r.draft.title, "Arraial")
        let sent = try XCTUnwrap(MockURLProtocol.recorded().last)
        XCTAssertEqual(sent.httpMethod, "POST")
        XCTAssertEqual(sent.value(forHTTPHeaderField: "X-CSRF-Token"), "tok")

        let cases: [(Int, String)] = [(429, "rate_limited"), (503, "ai_unavailable"), (400, "pdf_no_text"), (400, "unsupported_type"),
                                      (400, "type_mismatch"), (400, "file_too_large"), (400, "image_too_large"), (400, "empty_file"), (400, "corrupt_pdf")]
        for (status, code) in cases {
            MockURLProtocol.reset()
            MockURLProtocol.stub("/api/v1/organize/extract", status: status, json: #"{"error":"\#(code)"}"#)
            do {
                _ = try await c.extractEvent(file)
                XCTFail("expected \(code)")
            } catch let e as APIError {
                XCTAssertEqual(e.code, code)
                XCTAssertEqual(InlineError.text(e), L("error.\(code)"))
                XCTAssertNotEqual(InlineError.text(e), "error.\(code)", "missing localized string for \(code)")
            }
        }
    }

    // MARK: On-device preparation

    func testLargeImageIsDownscaledUnderTheLimit() throws {
        let size = CGSize(width: 4000, height: 3000)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        // Noise compresses badly, which is the worst case for the size limit.
        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            var g = SystemRandomNumberGenerator()
            for x in stride(from: 0, to: 4000, by: 16) {
                for y in stride(from: 0, to: 3000, by: 16) {
                    UIColor(red: .random(in: 0...1, using: &g), green: .random(in: 0...1, using: &g), blue: .random(in: 0...1, using: &g), alpha: 1).setFill()
                    ctx.fill(CGRect(x: x, y: y, width: 16, height: 16))
                }
            }
        }
        let data = try PosterEncoding.jpeg(from: img)
        XCTAssertLessThanOrEqual(data.count, PosterEncoding.maxImageBytes)
        XCTAssertEqual(Array(data.prefix(2)), [0xFF, 0xD8], "JPEG")
        let out = try XCTUnwrap(UIImage(data: data))
        XCTAssertLessThanOrEqual(max(out.size.width, out.size.height), PosterEncoding.maxDimension)
    }

    func testPDFChecksBeforeUpload() throws {
        XCTAssertNoThrow(try PosterEncoding.pdf(Data("%PDF-1.7\n...".utf8)))
        XCTAssertThrowsError(try PosterEncoding.pdf(Data())) { XCTAssertEqual(($0 as? APIError)?.code, "empty_file") }
        XCTAssertThrowsError(try PosterEncoding.pdf(Data("hello".utf8))) { XCTAssertEqual(($0 as? APIError)?.code, "unsupported_type") }
        var big = Data("%PDF".utf8); big.append(Data(count: PosterEncoding.maxUploadBytes))
        XCTAssertThrowsError(try PosterEncoding.pdf(big)) { XCTAssertEqual(($0 as? APIError)?.code, "file_too_large") }
    }
}
