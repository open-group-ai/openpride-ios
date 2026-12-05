import XCTest
@testable import OpenPride

final class DecodingTests: XCTestCase {
    func testEventsDecodeWithNumericStringsDemoAndExternalSource() throws {
        let r = try OPJSON.decoder().decode(EventsResponse.self, from: fixture("events"))
        XCTAssertEqual(r.events.count, 2)
        let march = r.events[0]
        XCTAssertEqual(march.slug, "lisbon-pride-march-2027")
        XCTAssertEqual(march.isDemo, true)
        XCTAssertEqual(march.familyFriendly, true)
        XCTAssertFalse(march.isExternal)
        XCTAssertEqual(march.goingCount, 12)
        XCTAssertNotNil(march.startDate, "fractional ISO dates parse")
        let party = r.events[1]
        XCTAssertTrue(party.isExternal)
        XCTAssertEqual(party.sourceKind, "openparty")
        XCTAssertEqual(party.costMin?.value, 8)
        XCTAssertEqual(party.costMax?.value, 12.5)
        XCTAssertNotNil(party.startDate, "offset ISO dates parse")
        XCTAssertNil(party.endDate)
    }

    func testConciergeDecodesActionsMissingAndBasicMode() throws {
        let r = try OPJSON.decoder().decode(ConciergeResponse.self, from: fixture("concierge"))
        XCTAssertEqual(r.runId, "0b6e3f9a-2c1d-4e5f-8a7b-9c0d1e2f3a4b")
        XCTAssertFalse(r.ai)
        XCTAssertEqual(r.missing, ["budget"])
        XCTAssertEqual(r.events.first?.isDemo, true)
        XCTAssertEqual(r.proposedActions.map(\.type), ["save_event", "create_plan", "create_event_draft"])
        XCTAssertEqual(r.proposedActions[0].eventId, "5f0c7a4e-1b7a-4a39-9d55-0b6a8c1d2e01")
        XCTAssertEqual(r.proposedActions[1].eventIds?.count, 1)
        XCTAssertEqual(r.proposedActions[1].startsOn, "2027-06-18")
        XCTAssertTrue(r.proposedActions[1].isExecutable)
        XCTAssertFalse(r.proposedActions[2].isExecutable, "event drafts are never executed from the app")
        XCTAssertEqual(r.signedIn, true)
    }

    func testReceiptDecodesPerActionResults() throws {
        let r = try OPJSON.decoder().decode(ConciergeReceipt.self, from: fixture("receipt"))
        XCTAssertEqual(r.results.count, 3)
        XCTAssertEqual(r.results[0].ok, true)
        XCTAssertEqual(r.results[0].detail?["title"]?.stringValue, "Marcha")
        XCTAssertEqual(r.results[1].ok, false)
        XCTAssertEqual(r.results[1].detail?["error"]?.stringValue, "external_provider")
        XCTAssertEqual(r.results[1].detail?["status"], .null)
        XCTAssertEqual(r.results[2].detail?["items"]?.stringValue, "1")
        XCTAssertNotNil(OPJSON.date(r.executedAt))
    }

    func testMeDecodesVisibilityAndCSRF() throws {
        let r = try OPJSON.decoder().decode(AuthResponse.self, from: fixture("me"))
        XCTAssertEqual(r.csrf, "csrf-token-abc")
        let u = try XCTUnwrap(r.user)
        XCTAssertEqual(u.displayName, "Ana")
        XCTAssertEqual(u.unreadNotifications, 2)
        XCTAssertEqual(u.visibility?.level("chosen_name"), "private")
        XCTAssertEqual(u.visibility?.level("pronouns"), "public")
        XCTAssertEqual(u.visibility?.level("bio"), "members", "unset fields default to members")
    }

    func testProfilePatchSendsSnakeCaseVisibilityKeys() throws {
        let p = ProfilePatch(displayName: "Ana", visibility: ["chosen_name": "private"])
        let s = String(data: try OPJSON.encoder().encode(p), encoding: .utf8)!
        XCTAssertEqual(s, #"{"displayName":"Ana","visibility":{"chosen_name":"private"}}"#)
    }
}
