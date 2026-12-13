import XCTest
@testable import OpenPride

/// "Before you go" (OP-IOS-016): tolerant decoding of `event.practical`, status mapping, links and copy.
final class PracticalTests: XCTestCase {
    private func decodeEvent(practical: String) throws -> Event {
        let json = #"{"event":{"id":"e1","slug":"s","title":"T","practical":"# + practical + #"}}"#
        return try OPJSON.decoder().decode(EventDetailResponse.self, from: Data(json.utf8)).event
    }

    func testLiveDevEventDecodesVenueOnlyAndUnknown() throws {
        let r = try OPJSON.decoder().decode(EventDetailResponse.self, from: fixture("event_practical"))
        let p = try XCTUnwrap(r.event.practical)
        XCTAssertEqual(p.fields.map(\.field), PracticalFieldKind.allCases)
        XCTAssertEqual(p.fields.map(\.status), [.venueOnly, .venueOnly, .unknown, .unknown, .unknown, .unknown])
        XCTAssertEqual(p.fields[0].venue?.evidence, "Demo data: venue accessibility statement")
        XCTAssertEqual(p.fields[0].venue?.checkedAt, "2026-11-20")
        XCTAssertTrue(p.fields[0].showsVenueClaim)
        XCTAssertNil(p.fields[2].venue)
        XCTAssertEqual(p.nextAction, PracticalNextAction(kind: .organizer, url: "/organizations/demo-collective"))
        XCTAssertEqual(p.uncertainCount, 6)
    }

    func testMissingOrNullPracticalHidesSection() throws {
        let missing = #"{"event":{"id":"e1","slug":"s","title":"T"}}"#
        XCTAssertNil(try OPJSON.decoder().decode(EventDetailResponse.self, from: Data(missing.utf8)).event.practical)
        XCTAssertNil(try decodeEvent(practical: "null").practical)
    }

    func testMalformedPracticalNeverFailsTheEvent() throws {
        XCTAssertEqual(try decodeEvent(practical: #""on""#).practical?.isEmpty, true)
        XCTAssertEqual(try decodeEvent(practical: #"{"fields":"x","nextAction":7}"#).practical?.isEmpty, true)
        XCTAssertNil(try decodeEvent(practical: #"{"fields":[]}"#).practical?.nextAction)
    }

    func testUnknownFieldsAreSkippedAndUnknownStatusesAreUnknown() throws {
        let p = try XCTUnwrap(decodeEvent(practical: #"""
        {"fields":[
          {"field":"hearing_loop","status":"confirmed"},
          {"status":"confirmed"},
          {"field":"captions","status":"maybe_later","value":"yes"},
          {"field":"seating"},
          {"field":"step_free","status":"confirmed","note":"  ","sourceLabel":"Organiser","observedAt":"2026-12-01T10:00:00.000Z"},
          {"field":"step_free","status":"not_available"},
          42
        ],"nextAction":{"kind":"teleport","url":"/x"}}
        """#).practical)
        XCTAssertEqual(p.fields.map(\.field), [.captions, .seating, .stepFree], "unknown/missing fields skipped, first of a duplicate kept")
        XCTAssertEqual(p.fields.map(\.status), [.unknown, .unknown, .confirmed])
        XCTAssertNil(p.fields[2].note, "blank notes are dropped")
        XCTAssertTrue(p.fields[2].hasSourceLine)
        XCTAssertNil(p.nextAction, "unknown action kinds give no link")
    }

    func testStatusMapping() {
        XCTAssertEqual(PracticalStatus(raw: "confirmed"), .confirmed)
        XCTAssertEqual(PracticalStatus(raw: "partial"), .partial)
        XCTAssertEqual(PracticalStatus(raw: "not_available"), .notAvailable)
        XCTAssertEqual(PracticalStatus(raw: "venue_only"), .venueOnly)
        XCTAssertEqual(PracticalStatus(raw: "stale"), .stale)
        XCTAssertEqual(PracticalStatus(raw: "conflicting"), .conflicting)
        XCTAssertEqual(PracticalStatus(raw: "unknown"), .unknown)
        XCTAssertEqual(PracticalStatus(raw: "CONFIRMED"), .unknown, "never guessed as confirmed")
        XCTAssertEqual(PracticalStatus(raw: nil), .unknown)
        XCTAssertEqual(PracticalStatus.allCases.filter(\.isSettled), [.confirmed, .partial, .notAvailable])
        // Every status has its own icon-independent text.
        let labels = PracticalStatus.allCases.map { L($0.labelKey) }
        XCTAssertEqual(Set(labels).count, labels.count)
        for l in labels { XCTAssertFalse(l.hasPrefix("practical."), "missing localized string \(l)") }
        for f in PracticalFieldKind.allCases { XCTAssertFalse(L(f.labelKey).hasPrefix("practical."), "missing \(f)") }
    }

    func testUncertainCountMatchesTheWeb() {
        let settled = PracticalSummary(fields: [
            .init(field: .stepFree, status: .confirmed), .init(field: .seating, status: .partial),
            .init(field: .captions, status: .notAvailable),
        ], nextAction: nil)
        XCTAssertEqual(settled.uncertainCount, 0)
        XCTAssertEqual(PracticalSummary.preview.uncertainCount, 3)
    }

    func testSourceLinksOpenOnlyOverHttps() {
        func f(_ url: String?) -> PracticalFieldSummary { .init(field: .captions, status: .confirmed, sourceUrl: url) }
        XCTAssertEqual(f("https://example.org/a").sourceLink?.absoluteString, "https://example.org/a")
        XCTAssertNil(f("http://example.org/a").sourceLink)
        XCTAssertNil(f("javascript:alert(1)").sourceLink)
        XCTAssertNil(f("/events/x").sourceLink)
        XCTAssertNil(f("https://").sourceLink)
        XCTAssertNil(f(nil).sourceLink)
    }

    func testNextActionResolution() {
        XCTAssertEqual(PracticalNextAction(kind: .source, url: "https://tickets.example/e").resolvedURL()?.absoluteString, "https://tickets.example/e")
        XCTAssertNil(PracticalNextAction(kind: .source, url: "http://tickets.example/e").resolvedURL())
        XCTAssertNil(PracticalNextAction(kind: .source, url: "/organizations/x").resolvedURL())
        XCTAssertEqual(PracticalNextAction(kind: .organizer, url: "/organizations/demo-collective").resolvedURL()?.absoluteString,
                       "https://openpride.run/organizations/demo-collective")
        XCTAssertEqual(PracticalNextAction(kind: .support, url: "/support?topic=practical").resolvedURL()?.absoluteString,
                       "https://openpride.run/support?topic=practical")
        XCTAssertNil(PracticalNextAction(kind: .organizer, url: "//evil.example/x").resolvedURL())
        XCTAssertNil(PracticalNextAction(kind: .organizer, url: "https://evil.example/x").resolvedURL())
        XCTAssertNil(PracticalNextAction(kind: .support, url: "support").resolvedURL())
        // The organiser page opens natively.
        let url = PracticalNextAction(kind: .organizer, url: "/organizations/demo-collective").resolvedURL()!
        XCTAssertEqual(DeepLinks.resolve(url), .route(.organization("demo-collective")))
    }

    func testRowTextIncludesSourceDateAndVenueEvidence() {
        let en = Locale(identifier: "en_GB")
        let confirmed = BeforeYouGoRow.lines(PracticalSummary.preview.fields[0], locale: en).map(\.text)
        XCTAssertEqual(confirmed.count, 4)
        XCTAssertEqual(confirmed[0], L("practical.field.step_free"))
        XCTAssertEqual(confirmed[1], L("practical.status.confirmed"))
        XCTAssertEqual(confirmed[2], "Lift to the first floor.")
        XCTAssertTrue(confirmed[3].contains("Organiser") && confirmed[3].contains("2026"), confirmed[3])

        let venue = BeforeYouGoRow.lines(PracticalSummary.preview.fields[1], locale: en).map(\.text)
        XCTAssertEqual(venue[1], L("practical.status.venue_only"))
        XCTAssertTrue(venue[2].contains("Venue accessibility statement"), venue[2])
        XCTAssertTrue(venue[2].contains("20") && venue[2].contains("2026"), "checked date shown (no UTC shift): \(venue[2])")

        let noEvidence = PracticalFieldSummary(field: .seating, status: .unknown, venue: PracticalVenue(value: true, evidence: nil, checkedAt: nil))
        XCTAssertEqual(BeforeYouGoRow.lines(noEvidence).last?.text, L("practical.venueClaimNoEvidence"))

        let confirmedWithVenue = PracticalFieldSummary(field: .seating, status: .confirmed, venue: PracticalVenue(value: true, evidence: "x", checkedAt: nil))
        XCTAssertEqual(BeforeYouGoRow.lines(confirmedWithVenue).count, 2, "event evidence wins; no venue line once confirmed")
    }

    func testPlainDaysDoNotShiftAcrossZones() throws {
        let d = try XCTUnwrap(Practical.date("2026-11-20"))
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        XCTAssertEqual(cal.dateComponents([.year, .month, .day], from: d), DateComponents(year: 2026, month: 11, day: 20))
        XCTAssertNil(Practical.date("not a date"))
        XCTAssertNotNil(Practical.date("2026-12-01T10:00:00.000Z"))
    }
}
