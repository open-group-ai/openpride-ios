import XCTest
@testable import OpenPride

/// Event times must render in the event's own time zone (as on the web), not the device zone.
final class EventTimeZoneTests: XCTestCase {
    func testDateTimeUsesEventTimeZone() {
        let d = ISO8601DateFormatter().date(from: "2026-12-08T21:00:00Z")!
        let lisbon = L10n.dateTime(d, tz: "Europe/Lisbon")
        let tokyo = L10n.dateTime(d, tz: "Asia/Tokyo")
        // Locale-independent: Lisbon and London share UTC+0 in December; Tokyo is UTC+9 (next day).
        XCTAssertEqual(lisbon, L10n.dateTime(d, tz: "Europe/London"))
        XCTAssertNotEqual(lisbon, tokyo)
    }
    func testInvalidZoneFallsBackToDevice() {
        let d = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(L10n.dateTime(d, tz: "Not/AZone"), L10n.dateTime(d))
        XCTAssertEqual(L10n.time(d, tz: nil), d.formatted(date: .omitted, time: .shortened))
    }
}
