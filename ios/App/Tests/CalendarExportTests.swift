import EventKit
import XCTest
@testable import OpenPride

/// The event → EKEvent mapping is pure and tested here. Granting calendar permission is not
/// possible from unit tests, so `CalendarWriter` (the EventKit save path) is verified manually.
final class CalendarExportTests: XCTestCase {
    private let web: (String) -> URL = AppEnvironment.dev.web

    private func event(_ json: String) throws -> Event {
        try OPJSON.decoder().decode(Event.self, from: Data(json.utf8))
    }

    func testEventMapsTitleTimesTimeZoneLocationURLAndNotes() throws {
        let e = try event(#"""
        {"id":"e1","slug":"lisbon-pride-march","title":"Lisbon Pride March","summary":"  March from Marquês to Ribeira.  ",
         "starts_at":"2027-06-19T15:00:00.000Z","ends_at":"2027-06-19T19:30:00Z","timezone":"Europe/Lisbon",
         "venue_name":"Praça do Marquês","city":"Lisboa","country":"PT","org_name":"ILGA Portugal"}
        """#)
        let f = try XCTUnwrap(CalendarExport.fields(for: e, webURL: web))
        XCTAssertEqual(f.title, "Lisbon Pride March")
        XCTAssertEqual(f.startDate, ISO8601DateFormatter().date(from: "2027-06-19T15:00:00Z"))
        XCTAssertEqual(f.endDate, ISO8601DateFormatter().date(from: "2027-06-19T19:30:00Z"))
        XCTAssertEqual(f.timeZone?.identifier, "Europe/Lisbon")
        // 15:00 UTC is 16:00 in Lisbon in June (WEST, UTC+1).
        var cal = Calendar(identifier: .gregorian); cal.timeZone = try XCTUnwrap(f.timeZone)
        XCTAssertEqual(cal.component(.hour, from: f.startDate), 16)
        XCTAssertEqual(f.location, "Praça do Marquês, Lisboa, PT")
        XCTAssertEqual(f.url?.absoluteString, "https://dev.openpride.run/events/lisbon-pride-march")
        XCTAssertEqual(f.notes, "March from Marquês to Ribeira.\n\nILGA Portugal")
    }

    func testEventWithoutEndOrZoneGetsDefaultDurationAndNoZone() throws {
        let e = try event(#"{"id":"e2","slug":"s","title":"Drag Brunch","starts_at":"2027-01-10T12:00:00Z","timezone":"Not/AZone","description":"Long text"}"#)
        let f = try XCTUnwrap(CalendarExport.fields(for: e, webURL: web))
        XCTAssertEqual(f.endDate.timeIntervalSince(f.startDate), CalendarExport.defaultDuration)
        XCTAssertNil(f.timeZone, "an unknown zone id is dropped, not guessed")
        XCTAssertNil(f.location)
        XCTAssertEqual(f.notes, "Long text", "description is used when there is no summary")
    }

    func testEndBeforeStartFallsBackToDefaultDuration() throws {
        let e = try event(#"{"id":"e3","slug":"s","title":"T","starts_at":"2027-01-10T12:00:00Z","ends_at":"2027-01-10T11:00:00Z"}"#)
        let f = try XCTUnwrap(CalendarExport.fields(for: e, webURL: web))
        XCTAssertEqual(f.endDate, f.startDate.addingTimeInterval(CalendarExport.defaultDuration))
    }

    func testRevealedPrivateAddressIsIncludedAndUntimedEventIsSkipped() throws {
        let e = try event(#"{"id":"e4","slug":"s","title":"T","starts_at":"2027-01-10T12:00:00Z","venue_name":"Casa","address_private":"Rua A 1","city":"Porto"}"#)
        XCTAssertEqual(CalendarExport.fields(for: e, webURL: web)?.location, "Casa, Rua A 1, Porto")
        let untimed = try event(#"{"id":"e5","slug":"s","title":"T"}"#)
        XCTAssertNil(CalendarExport.fields(for: untimed, webURL: web))
    }

    func testPlanItemsMapEventsAndPlacesAndSkipUntimedNotes() throws {
        let items = try OPJSON.decoder().decode([PlanItem].self, from: Data(#"""
        [{"id":"i1","kind":"event","title":"Pride Picnic","slug":"pride-picnic","event_starts_at":"2027-06-20T10:00:00Z","venue_name":"Parque","city":"Lisboa","note":"Bring snacks"},
         {"id":"i2","kind":"place","title":"Café Rosa","slug":"cafe-rosa","starts_at":"2027-06-20T15:00:00Z","ends_at":"2027-06-20T16:00:00Z","place_address":"Rua B 2"},
         {"id":"i3","kind":"note","note":"Meet at metro"}]
        """#.utf8))
        let f = items.compactMap { CalendarExport.fields(for: $0, webURL: web) }
        XCTAssertEqual(f.count, 2)
        XCTAssertEqual(f[0].title, "Pride Picnic")
        XCTAssertEqual(f[0].url?.absoluteString, "https://dev.openpride.run/events/pride-picnic")
        XCTAssertEqual(f[0].location, "Parque, Lisboa")
        XCTAssertNil(f[0].notes, "plan notes never go to a third-party calendar")
        XCTAssertEqual(f[1].url?.absoluteString, "https://dev.openpride.run/places/cafe-rosa")
        XCTAssertEqual(f[1].endDate.timeIntervalSince(f[1].startDate), 3600)
        XCTAssertEqual(f[1].location, "Rua B 2")
    }

    func testPlanItemsUseEventZoneSkipCancelledAndKeyReruns() throws {
        let items = try OPJSON.decoder().decode([PlanItem].self, from: Data(#"""
        [{"id":"a","kind":"event","title":"Tokyo","event_starts_at":"2027-06-20T10:00:00Z","timezone":"Asia/Tokyo"},
         {"id":"b","kind":"place","title":"Bar","starts_at":"2027-06-20T20:00:00Z"},
         {"id":"c","kind":"event","title":"Gone","event_starts_at":"2027-06-20T21:00:00Z","event_status":"cancelled"},
         {"id":"d","kind":"event","title":"Moved","event_starts_at":"2027-06-20T22:00:00Z","continuity":{"state":"unavailable"}}]
        """#.utf8))
        let f = items.compactMap { CalendarExport.fields(for: $0, planTimeZone: "Europe/Lisbon", webURL: web) }
        XCTAssertEqual(f.map(\.title), ["Tokyo", "Bar"])
        XCTAssertEqual(f[0].timeZone?.identifier, "Asia/Tokyo")
        XCTAssertEqual(f[1].timeZone?.identifier, "Europe/Lisbon")
        let k1 = CalendarWriter.key(planId: "p", item: items[0])
        XCTAssertEqual(k1, CalendarWriter.key(planId: "p", item: items[0]))
        XCTAssertNotEqual(k1, CalendarWriter.key(planId: "p", item: items[1]))
    }

    func testApplyWritesEveryFieldOntoEKEvent() throws {
        let f = CalendarEventFields(title: "T", startDate: Date(timeIntervalSince1970: 1_800_000_000),
                                    endDate: Date(timeIntervalSince1970: 1_800_003_600), timeZone: TimeZone(identifier: "America/Sao_Paulo"),
                                    location: "L", url: URL(string: "https://openpride.run/events/x"), notes: "N")
        // Creating an unsaved EKEvent needs no calendar permission.
        let ev = EKEvent(eventStore: EKEventStore())
        CalendarExport.apply(f, to: ev)
        XCTAssertEqual(ev.title, "T")
        XCTAssertEqual(ev.startDate, f.startDate)
        XCTAssertEqual(ev.endDate, f.endDate)
        XCTAssertEqual(ev.timeZone?.identifier, "America/Sao_Paulo")
        XCTAssertEqual(ev.location, "L")
        XCTAssertEqual(ev.url, f.url)
        XCTAssertEqual(ev.notes, "N")
    }
}
