import XCTest
@testable import OpenPride

final class PrivateSearchTests: XCTestCase {
    func testCoarseIntentAndExplicitOnlineScope() throws {
        let intent = try OPJSON.decoder().decode(JSONValue.self, from: Data(#"{"city":"Porto","categories":["culture"],"budget_max":12.5,"accessible":true,"q":"private"}"#.utf8))
        let draft = try XCTUnwrap(WatchScope.suggested(intent: intent, resolved: nil))
        XCTAssertEqual(draft.maxCost, 12.5)
        XCTAssertEqual(draft.category, "culture")
        XCTAssertEqual(Set(draft.fields.keys), ["windowDays", "city", "category", "attend", "free", "maxCost"])
        let remote = JSONValue.object(["attend": .string("online")])
        XCTAssertNil(WatchScope.suggested(intent: intent, resolved: remote))
        XCTAssertEqual(WatchScope.suggested(intent: nil, resolved: remote)?.fields["city"], .null)
        XCTAssertNil(WatchScope.suggested(intent: .object(["city": .string("Porto"), "categories": .array([.string("culture"), .string("arts")])]), resolved: nil))
    }

    func testSeriesNoticeScopeAndCancellation() throws {
        let key = "s0123456789abcdef0123"
        XCTAssertEqual(SeriesUpdate.reference(.object(["seriesId": .string(key)])), key)
        for invalid in ["../other", key + "/dates", "short", "s0123456789abcdef012Z"] {
            XCTAssertNil(SeriesUpdate.reference(.object(["seriesId": .string(invalid)])))
        }
        let row = try OPJSON.decoder().decode(SeriesUpdate.self, from: Data(#"{"id":"1","title":"Workshop","slug":"workshop","starts_at":"2027-03-28T10:00:00Z","status":"cancelled","all_day":false}"#.utf8))
        XCTAssertEqual(row.status, "cancelled")
        XCTAssertEqual(row.allDay, false)
    }

    func testRetryKeyAndExplicitClearing() {
        var attempt = WatchAttempt()
        var scope = WatchScope(city: "Porto", maxCost: 5)
        let first = attempt.identifier(for: scope.fields)
        XCTAssertEqual(first, attempt.identifier(for: scope.fields))
        scope.free = true
        XCTAssertEqual(scope.fields["maxCost"], .null)
        XCTAssertNotEqual(first, attempt.identifier(for: scope.fields))
    }
}
