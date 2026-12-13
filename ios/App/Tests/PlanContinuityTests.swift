import XCTest
#if canImport(OpenPride)
@testable import OpenPride
#endif

final class PlanContinuityTests: XCTestCase {
    func testHistory() throws {
        var filter = HistoryFilter(category: "plans", planId: "p", unread: true)
        XCTAssertEqual(filter.query.compactMapValues { $0 }, ["category":"plans", "planId":"p", "unread":"1"])
        filter.category = "safety"
        filter.unread = false
        XCTAssertEqual(filter.query.compactMapValues { $0 }, ["category":"safety"])
    }

    func testQuiet() throws {
        let prefs = try OPJSON.decoder().decode(QuietPreferences.self, from: Data(#"{"digest":"weekly","reminders":true,"eventChanges":false}"#.utf8))
        let patch = try XCTUnwrap(prefs.patch(start: nil, end: nil)["notificationPrefs"])
        XCTAssertEqual(patch["quietStart"], .null)
        XCTAssertEqual(patch["quietEnd"], .null)
        XCTAssertEqual(patch["digest"], .string("weekly"))
        XCTAssertEqual(patch["reminders"], .bool(true))
        XCTAssertEqual(patch["eventChanges"], .bool(false))
    }

    func testPreview() throws {
        let json = #"{"id":"abc","digest":"hash","proposal":{"plan_id":"p","base_revision":3,"buffer":null,"conflicts_after":[["a","b"]],"removals":[],"replacements":[{"item_id":"a","from_event_id":"x","to_event_id":"y","to_title":"New","to_starts_at":"2027-06-01T15:00:00Z"}]}}"#
        func parse(_ raw: String) throws -> SwapPreview {
            try OPJSON.decoder().decode(SwapPreview.self, from: Data(raw.utf8))
        }
        let value = try parse(json)
        XCTAssertTrue(value.matches(plan: "p", revision: 3, item: "a", from: "x", to: "y"))
        XCTAssertFalse(value.matches(plan: "p", revision: 4, item: "a", from: "x", to: "y"))
        XCTAssertFalse(value.matches(plan: "p", revision: 3, item: "a", from: "x", to: "z"))
        let extra = try parse(json.replacingOccurrences(of: "[]", with: #"[{"item_id":"b"}]"#))
        XCTAssertFalse(extra.matches(plan: "p", revision: 3, item: "a", from: "x", to: "y"))
        XCTAssertEqual(value.confirmation.idempotencyKey, try parse(json).confirmation.idempotencyKey)
        XCTAssertEqual(value.confirmation.expectedRevision, 3)
        XCTAssertEqual(value.confirmation.digest, "hash")
    }
}
