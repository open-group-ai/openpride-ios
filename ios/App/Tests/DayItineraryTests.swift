import XCTest
@testable import OpenPride

/// Day-of next stop / offline view logic (OP-EVO-2026-12-08-01), mirroring packages/shared dayPlan tests.
final class DayItineraryTests: XCTestCase {
    private func iso(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    private func item(_ id: String, start: String?, end: String? = nil, tz: String? = nil,
                      status: String? = nil, continuity: String? = nil) throws -> PlanItem {
        var o: [String: Any] = ["id": id, "kind": "event", "title": "Stop \(id)"]
        if let start { o["starts_at"] = start }
        if let end { o["ends_at"] = end }
        if let tz { o["timezone"] = tz }
        if let status { o["event_status"] = status }
        if let continuity { o["continuity"] = ["state": continuity] }
        return try OPJSON.decoder().decode(PlanItem.self, from: JSONSerialization.data(withJSONObject: o))
    }

    func testNightRollsOverAtFiveLocal() {
        XCTAssertEqual(DayItinerary.night(of: iso("2026-06-27T22:00:00Z"), tz: "Europe/Lisbon"), "2026-06-27")
        // 01:30 Lisbon (UTC+1) on the 28th still belongs to the night of the 27th.
        XCTAssertEqual(DayItinerary.night(of: iso("2026-06-28T00:30:00Z"), tz: "Europe/Lisbon"), "2026-06-27")
        XCTAssertEqual(DayItinerary.night(of: iso("2026-06-28T04:30:00Z"), tz: "Europe/Lisbon"), "2026-06-28")
        // Same instant, different zone: Tokyo is already the next afternoon.
        XCTAssertEqual(DayItinerary.night(of: iso("2026-06-28T00:30:00Z"), tz: "Asia/Tokyo"), "2026-06-28")
    }

    func testNightAcrossDSTChange() {
        // Europe/Lisbon springs forward 2026-03-29 01:00 UTC; 02:30 local (01:30Z) is the night of the 28th.
        XCTAssertEqual(DayItinerary.night(of: iso("2026-03-29T01:30:00Z"), tz: "Europe/Lisbon"), "2026-03-28")
        // Falls back 2026-10-25 02:00 local; 04:30 local (04:30Z) still the night of the 24th, 05:30 the 25th.
        XCTAssertEqual(DayItinerary.night(of: iso("2026-10-25T04:30:00Z"), tz: "Europe/Lisbon"), "2026-10-24")
        XCTAssertEqual(DayItinerary.night(of: iso("2026-10-25T05:30:00Z"), tz: "Europe/Lisbon"), "2026-10-25")
    }

    func testStatusesAndOrdering() throws {
        let items = [
            try item("c", start: "2026-06-27T23:00:00Z"),
            try item("a", start: "2026-06-27T19:00:00Z", end: "2026-06-27T20:00:00Z"),
            try item("b", start: "2026-06-27T21:00:00Z"),
            try item("x", start: "2026-06-27T22:00:00Z", status: "cancelled"),
            try item("y", start: "2026-06-27T22:30:00Z", continuity: "unavailable"),
            try item("u", start: nil),
        ]
        let s = DayItinerary.stops(items, planTimeZone: "Europe/Lisbon", now: iso("2026-06-27T21:30:00Z"))
        XCTAssertEqual(s.map(\.id), ["a", "b", "x", "y", "c", "u"])
        XCTAssertEqual(s.map(\.status), [.past, .now, .cancelled, .cancelled, .next, .untimed])
        XCTAssertEqual(s[1].end, iso("2026-06-27T23:00:00Z"), "missing end defaults to two hours")
        XCTAssertEqual(s.first?.timeZone, "Europe/Lisbon")
        XCTAssertNil(s.last?.night)
    }

    func testItemZoneOverridesPlanZone() throws {
        let s = DayItinerary.stops([try item("t", start: "2026-06-28T00:30:00Z", tz: "Asia/Tokyo")],
                                   planTimeZone: "Europe/Lisbon", now: iso("2026-06-27T00:00:00Z"))
        XCTAssertEqual(s[0].timeZone, "Asia/Tokyo")
        XCTAssertEqual(s[0].night, "2026-06-28")
        XCTAssertEqual(s[0].status, .next)
    }

    func testOfflineExpiry() throws {
        let checked = iso("2026-06-27T18:00:00Z")
        let s = DayItinerary.stops([try item("a", start: "2026-06-27T22:00:00Z", end: "2026-06-28T02:00:00Z")],
                                   planTimeZone: "Europe/Lisbon", now: checked)
        XCTAssertTrue(DayItinerary.offlineUsable(stops: s, checkedAt: checked, now: iso("2026-06-28T07:59:00Z")))
        XCTAssertFalse(DayItinerary.offlineUsable(stops: s, checkedAt: checked, now: iso("2026-06-28T08:00:00Z")))
        XCTAssertFalse(DayItinerary.offlineUsable(stops: s, checkedAt: checked, now: iso("2026-06-27T17:50:00Z")),
                       "clock earlier than the server check counts as expired")
        XCTAssertFalse(DayItinerary.offlineUsable(stops: s, checkedAt: nil, now: checked))
        let far = DayItinerary.stops([try item("f", start: "2026-07-05T22:00:00Z")], planTimeZone: nil, now: checked)
        XCTAssertFalse(DayItinerary.offlineUsable(stops: far, checkedAt: checked, now: iso("2026-06-29T18:01:00Z")),
                       "capped at 48 h after the check")
    }

    func testDirectionsURLIsDestinationOnly() {
        let u = DayItinerary.directionsURL(venue: " Praça do Comércio ", city: "Lisboa")!
        let c = URLComponents(url: u, resolvingAgainstBaseURL: false)!
        XCTAssertEqual(c.host, "maps.apple.com")
        XCTAssertEqual(c.queryItems, [URLQueryItem(name: "daddr", value: "Praça do Comércio, Lisboa")])
        XCTAssertNil(DayItinerary.directionsURL(venue: nil, city: " "))
    }
}
