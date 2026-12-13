import XCTest
@testable import OpenPride

/// Ways to attend: tolerant decoding of `event.attendance_options`, the private choice API (409 stale path),
/// display rules and localized labels. Synthetic data only.
final class AttendanceTests: XCTestCase {
    private let eventId = "00000000-0000-4000-8000-000000000001"

    override func setUp() { MockURLProtocol.reset() }

    private func decodeEvent(_ extra: String) throws -> Event {
        let json = #"{"event":{"id":"e1","slug":"s","title":"T","timezone":"Europe/Lisbon","# + extra + #"}}"#
        return try OPJSON.decoder().decode(EventDetailResponse.self, from: Data(json.utf8)).event
    }

    private func api() -> APIClient {
        let creds = SessionCredentials(store: MemorySecretStore())
        creds.saveCookie(name: "__Host-op_session", value: "s")
        creds.saveCSRF("csrf")
        return APIClient(environment: .dev, credentials: creds, configuration: MockURLProtocol.configuration())
    }

    private static func body(of req: URLRequest) -> String? {
        if let d = req.httpBody { return String(data: d, encoding: .utf8) }
        guard let s = req.httpBodyStream else { return nil }
        s.open(); defer { s.close() }
        var data = Data(); var buf = [UInt8](repeating: 0, count: 4096)
        while s.hasBytesAvailable { let n = s.read(&buf, maxLength: buf.count); if n <= 0 { break }; data.append(buf, count: n) }
        return String(data: data, encoding: .utf8)
    }

    private static let choiceJSON = #"""
    {"choice":{"mode":"online","revision":3,"updated_at":"2026-12-09T10:00:00.000Z",
     "option":{"mode":"online","registration":"required","status":"full","price_status":"free"},
     "withdrawn":false,
     "changes":[{"field":"status","from":"scheduled","to":"full"},{"field":"cost_min","from":null,"to":12.5},
                {"field":"accessibility","from":["captions"],"to":[]},{"field":"action_url","from":"https://www.host.example/a","to":"https://host.example/b"}]}}
    """#

    // MARK: Decoding

    func testHybridEventDecodesOptionsAndWithdrawn() throws {
        let e = try decodeEvent(#"""
        "format":"hybrid",
        "attendance_options":[
          {"mode":"in_person","registration":"walk_in","action_url":null,"cutoff_at":null,"cutoff_tz":null,"status":"scheduled",
           "price_status":"paid","cost_min":"8.50","currency":"eur","language":"pt","accessibility":["step_free"],"access_note":"  Lift at the side  ",
           "checked_at":"2026-12-01T10:00:00.000Z","revision":2,"updated_at":"2026-12-01T10:00:00.000Z"},
          {"mode":"online","registration":"required","action_url":"https://lisboa-pride-example.pt/events/book-club","cutoff_at":"2026-12-12T18:00:00.000Z",
           "cutoff_tz":"Europe/Lisbon","status":"closed","price_status":"unknown","cost_min":null,"currency":null,"language":"en","accessibility":[],
           "access_note":null,"checked_at":null,"revision":1,"updated_at":"2026-12-01T10:00:00.000Z"}
        ],
        "withdrawn_options":[{"mode":"online","withdrawn_at":"2026-12-05T10:00:00.000Z"}]
        """#)
        XCTAssertEqual(e.attendFormat, .hybrid)
        XCTAssertEqual(e.attendOptions.map(\.mode), [.inPerson, .online])
        let ip = e.attendOptions[0]
        XCTAssertEqual(ip.registration, .walkIn)
        XCTAssertEqual(ip.priceStatus, .paid)
        XCTAssertEqual(ip.costMin, 8.5, "numeric columns arrive as strings")
        XCTAssertEqual(ip.currency, "EUR")
        XCTAssertEqual(ip.accessibility, ["step_free"])
        XCTAssertEqual(ip.accessNote, "Lift at the side")
        XCTAssertNil(ip.hostPage)
        let on = e.attendOptions[1]
        XCTAssertEqual(on.status, .closed)
        XCTAssertEqual(on.hostPage?.absoluteString, "https://lisboa-pride-example.pt/events/book-club")
        XCTAssertEqual(e.withdrawn.map(\.mode), [.online])
    }

    func testMissingOrMalformedBlocksNeverFailTheEvent() throws {
        let plain = try decodeEvent(#""venue_name":"Casa""#)
        XCTAssertEqual(plain.attendFormat, .unknown)
        XCTAssertTrue(plain.attendOptions.isEmpty)
        XCTAssertTrue(plain.withdrawn.isEmpty)
        let bad = try decodeEvent(#""format":"teleport","attendance_options":"x","withdrawn_options":{"mode":"online"}"#)
        XCTAssertEqual(bad.attendFormat, .unknown)
        XCTAssertTrue(bad.attendOptions.isEmpty)
        XCTAssertTrue(bad.withdrawn.isEmpty)
    }

    func testUnknownModesAreSkippedAndUnknownStatusIsNeverOpen() throws {
        let e = try decodeEvent(#"""
        "format":"online","attendance_options":[
          {"mode":"hologram","status":"scheduled"}, 42, {"status":"scheduled"},
          {"mode":"online","status":"waitlisted","registration":"maybe","price_status":"bartered"},
          {"mode":"online","status":"cancelled"}
        ]
        """#)
        XCTAssertEqual(e.attendOptions.count, 1, "unknown/missing modes skipped, first of a duplicate kept")
        let o = try XCTUnwrap(e.attendOptions.first)
        XCTAssertEqual(o.status, .closed)
        XCTAssertEqual(o.registration, .unknown)
        XCTAssertEqual(o.priceStatus, .unknown)
        XCTAssertEqual(AttendOptionStatus(raw: nil), .scheduled)
    }

    func testOnlyPublicHttpsHostPagesAreKept() {
        XCTAssertNil(AttendOption.hostPageOnly("https://us06web.zoom.us/j/00000000000?pwd=synthetic"), "meeting room")
        XCTAssertNil(AttendOption.hostPageOnly("https://meet.google.com/aaa-bbbb-ccc"))
        XCTAssertNil(AttendOption.hostPageOnly("https://bit.ly/synthetic000"), "shortener is unprovable")
        XCTAssertNil(AttendOption.hostPageOnly("http://organizer.example-pride.org/event"), "https only")
        XCTAssertNil(AttendOption.hostPageOnly("javascript:alert(1)"))
        XCTAssertNil(AttendOption.hostPageOnly("https://organizer.example-pride.org/event?passcode=000000"))
        XCTAssertEqual(AttendOption.hostPageOnly("https://zoom.us/webinar/register/WN_synthetic000"), "https://zoom.us/webinar/register/WN_synthetic000")
        XCTAssertNil(AttendOption(mode: .online, actionUrl: "https://lisboa-pride-example.pt/e", status: .cancelled).hostPage,
                     "a cancelled option never links out")
    }

    func testChoiceDecodesChangesAsScalarsAndIsRedacted() throws {
        let c = try XCTUnwrap(try OPJSON.decoder().decode(AttendChoiceResponse.self, from: Data(Self.choiceJSON.utf8)).choice)
        XCTAssertEqual(c.mode, .online)
        XCTAssertEqual(c.revision, 3)
        XCTAssertEqual(c.option?.status, .full)
        XCTAssertEqual(c.changes, [
            OptionChange(field: "status", from: "scheduled", to: "full"),
            OptionChange(field: "cost_min", from: nil, to: "12.5"),
            OptionChange(field: "accessibility", from: "captions", to: nil),
            OptionChange(field: "action_url", from: "https://www.host.example/a", to: "https://host.example/b"),
        ])
        XCTAssertFalse(String(describing: c).contains("online"), "the choice never reaches logs")
        XCTAssertNil(try OPJSON.decoder().decode(AttendChoiceResponse.self, from: Data(#"{"choice":null}"#.utf8)).choice)
    }

    // MARK: API

    func testGetChoiceSendsGeoOptionalAndSession() async throws {
        MockURLProtocol.stub("/api/v1/me/event-options/\(eventId)", json: Self.choiceJSON)
        let c = try await api().eventChoice(eventId: eventId)
        XCTAssertEqual(c?.revision, 3)
        let req = try XCTUnwrap(MockURLProtocol.recorded().last)
        XCTAssertEqual(req.httpMethod, "GET")
        XCTAssertEqual(req.value(forHTTPHeaderField: "x-op-geo"), "optional")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Cookie"), "__Host-op_session=s")
    }

    func testEveryRequestSendsGeoOptional() throws {
        let req = try api().makeRequest(.post, "/api/v1/captures")
        XCTAssertEqual(req.value(forHTTPHeaderField: "x-op-geo"), "optional")
    }

    func testPutSendsModeAndRevision() async throws {
        MockURLProtocol.stub("/api/v1/me/event-options/\(eventId)", json: Self.choiceJSON)
        let r = try await api().setEventChoice(eventId: eventId, mode: .online, current: AttendChoice(mode: .inPerson, revision: 2))
        guard case .saved(let c) = r else { return XCTFail("expected saved, got \(r)") }
        XCTAssertEqual(c?.revision, 3)
        let req = try XCTUnwrap(MockURLProtocol.recorded().last)
        XCTAssertEqual(req.httpMethod, "PUT")
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-CSRF-Token"), "csrf")
        XCTAssertEqual(Self.body(of: req), #"{"mode":"online","revision":2}"#)
    }

    func testFirstPutOmitsRevision() async throws {
        MockURLProtocol.stub("/api/v1/me/event-options/\(eventId)", json: Self.choiceJSON)
        _ = try await api().setEventChoice(eventId: eventId, mode: .inPerson, current: nil)
        XCTAssertEqual(Self.body(of: try XCTUnwrap(MockURLProtocol.recorded().last)), #"{"mode":"in_person"}"#)
    }

    func testStaleConflictReturnsTheServerCopy() async throws {
        let stale = #"{"error":"stale","choice":{"mode":"online","revision":5,"changes":[]}}"#
        MockURLProtocol.stub("/api/v1/me/event-options/\(eventId)", status: 409, json: stale)
        let r = try await api().setEventChoice(eventId: eventId, mode: .inPerson, current: AttendChoice(mode: .online, revision: 4))
        XCTAssertEqual(r, .stale(AttendChoice(mode: .online, revision: 5)))
        let cleared = try await api().clearEventChoice(eventId: eventId, current: AttendChoice(mode: .online, revision: 4))
        XCTAssertEqual(cleared, .stale(AttendChoice(mode: .online, revision: 5)))
    }

    func testStaleConflictWithNoChoiceLeft() async throws {
        MockURLProtocol.stub("/api/v1/me/event-options/\(eventId)", status: 409, json: #"{"error":"stale","choice":null}"#)
        let r = try await api().setEventChoice(eventId: eventId, mode: .inPerson, current: AttendChoice(mode: .online, revision: 4))
        XCTAssertEqual(r, .stale(nil))
    }

    @MainActor
    func testOtherConflictsAndUnavailableOptionsThrow() async {
        MockURLProtocol.stub("/api/v1/me/event-options/\(eventId)", status: 409, json: #"{"error":"conflict"}"#)
        do { _ = try await api().setEventChoice(eventId: eventId, mode: .online, current: nil); XCTFail("expected throw") }
        catch { XCTAssertEqual(error as? APIError, .conflict("conflict")) }
        MockURLProtocol.stub("/api/v1/me/event-options/\(eventId)", status: 422, json: #"{"error":"option_unavailable"}"#)
        do { _ = try await api().setEventChoice(eventId: eventId, mode: .online, current: nil); XCTFail("expected throw") }
        catch {
            XCTAssertEqual(error as? APIError, .invalid("option_unavailable"))
            XCTAssertEqual(InlineError.text(.invalid("option_unavailable")), L("error.option_unavailable"))
            XCTAssertNotEqual(L("error.option_unavailable"), "error.option_unavailable")
        }
        MockURLProtocol.stub("/api/v1/me/event-options/\(eventId)", status: 422, json: #"{"error":"option_cancelled"}"#)
        do { _ = try await api().setEventChoice(eventId: eventId, mode: .online, current: nil); XCTFail("expected throw") }
        catch { XCTAssertEqual(error as? APIError, .invalid("option_cancelled")) }
    }

    func testDeleteSendsRevisionQuery() async throws {
        MockURLProtocol.stub("/api/v1/me/event-options/\(eventId)", json: #"{"choice":null}"#)
        let r = try await api().clearEventChoice(eventId: eventId, current: AttendChoice(mode: .online, revision: 7))
        XCTAssertEqual(r, .saved(nil))
        let req = try XCTUnwrap(MockURLProtocol.recorded().last)
        XCTAssertEqual(req.httpMethod, "DELETE")
        XCTAssertEqual(req.url?.query, "revision=7")
    }

    // MARK: Rules and labels

    func testPanelAndPickerRules() {
        let ip = AttendOption(mode: .inPerson), on = AttendOption(mode: .online, status: .cancelled)
        let w = [WithdrawnOption(mode: .online, withdrawnAt: nil)]
        XCTAssertFalse(AttendRules.showPanel(format: .unknown, options: [ip], withdrawn: []))
        XCTAssertFalse(AttendRules.showPanel(format: .inPerson, options: [], withdrawn: []))
        XCTAssertTrue(AttendRules.showPanel(format: .inPerson, options: [], withdrawn: w), "a withdrawn option is always said")
        XCTAssertTrue(AttendRules.showPanel(format: .online, options: [on], withdrawn: []))
        XCTAssertTrue(AttendRules.showPicker(signedIn: true, format: .hybrid, options: [ip, on], choice: nil))
        XCTAssertFalse(AttendRules.showPicker(signedIn: false, format: .hybrid, options: [ip, on], choice: nil))
        XCTAssertFalse(AttendRules.showPicker(signedIn: true, format: .inPerson, options: [ip], choice: nil))
        XCTAssertTrue(AttendRules.showPicker(signedIn: true, format: .inPerson, options: [ip], choice: AttendChoice(mode: .inPerson, revision: 1)))
        XCTAssertEqual(AttendRules.pickable([ip, on], choice: nil).map(\.mode), [.inPerson])
        XCTAssertEqual(AttendRules.pickable([ip, on], choice: AttendChoice(mode: .online, revision: 1)).map(\.mode), [.inPerson, .online])
    }

    func testPriceLabels() {
        let en = Locale(identifier: "en_US")
        XCTAssertEqual(AttendRules.price(AttendOption(mode: .online, priceStatus: .unknown), locale: en), L("attend.priceUnknown"), "unknown is never free")
        XCTAssertEqual(AttendRules.price(AttendOption(mode: .online, priceStatus: .free), locale: en), L("attend.free"))
        XCTAssertEqual(AttendRules.price(AttendOption(mode: .online, priceStatus: .paid), locale: en), L("attend.paid"))
        let amount = AttendRules.price(AttendOption(mode: .online, priceStatus: .paid, costMin: 12, currency: "EUR"), locale: en)
        XCTAssertTrue(amount.contains("€12"), amount)
        XCTAssertNotEqual(amount, L("attend.paid"))
    }

    func testCutoffIsShownInTheEventZone() throws {
        let o = AttendOption(mode: .online, cutoffAt: "2026-12-12T18:00:00.000Z", cutoffTz: "Not/AZone")
        XCTAssertEqual(AttendRules.cutoffZone(o, eventTz: "America/New_York"), "America/New_York", "an invalid option zone falls back to the event's")
        let text = try XCTUnwrap(AttendRules.cutoff(o, eventTz: "America/New_York"))
        let expected = L10n.dateTime(OPJSON.date("2026-12-12T18:00:00.000Z"), tz: "America/New_York")
        XCTAssertTrue(text.contains(expected), text)
        XCTAssertTrue(text.contains("America/New_York"), text)
        XCTAssertNil(AttendRules.cutoff(AttendOption(mode: .online), eventTz: "Europe/Lisbon"))
    }

    func testLanguageAndFacts() {
        let en = Locale(identifier: "en")
        XCTAssertEqual(AttendRules.language("pt", locale: en), "Portuguese")
        XCTAssertEqual(AttendRules.language("es", locale: Locale(identifier: "es")), "Español")
        XCTAssertNil(AttendRules.language("  ", locale: en))
        let facts = AttendRules.facts(AttendOption(mode: .inPerson, registration: .walkIn, priceStatus: .free, language: "pt"), locale: en)
        XCTAssertEqual(facts, [L("attend.reg.walk_in"), L("attend.free"), "Portuguese"].joined(separator: " · "))
    }

    func testChangeLinesAreLocalizedAndPagesShowOnlyTheirHost() {
        XCTAssertEqual(AttendRules.changeValue(field: "status", "full", zone: nil), L("attend.status.full"))
        XCTAssertEqual(AttendRules.changeValue(field: "status", nil, zone: nil), L("attend.none"))
        XCTAssertEqual(AttendRules.changeValue(field: "registration", "walk_in", zone: nil), L("attend.reg.walk_in"))
        XCTAssertEqual(AttendRules.changeValue(field: "price_status", "unknown", zone: nil), L("attend.priceUnknown"))
        XCTAssertEqual(AttendRules.changeValue(field: "action_url", "https://www.host.example/path?x=1", zone: nil), "host.example")
        XCTAssertEqual(AttendRules.changeValue(field: "cutoff_at", "2026-12-12T18:00:00.000Z", zone: "Europe/Lisbon"),
                       L10n.dateTime(OPJSON.date("2026-12-12T18:00:00.000Z"), tz: "Europe/Lisbon"))
        let line = AttendRules.changeLine(OptionChange(field: "status", from: "scheduled", to: "closed"), zone: nil)
        XCTAssertEqual(line, "\(L("attend.field.status")): \(L("attend.status.scheduled")) → \(L("attend.status.closed"))")
    }

    /// Every key the section uses exists in pt-PT, en and es (the app's three localizations).
    func testStringsAreLocalizedInAllThreeLanguages() throws {
        let keys = [
            "attend.title", "attend.hostHint", "attend.hostPage", "attend.myChoice", "attend.clear", "attend.privateHint", "attend.stale",
            "attend.changed", "attend.none", "attend.free", "attend.paid", "attend.priceUnknown",
            "attend.fromPrice %@", "attend.cutoff %@", "attend.cutoffZone %@ %@", "attend.choiceGone %@", "attend.changeLine %@ %@ %@",
            "error.option_unavailable", "error.option_cancelled",
        ] + EventFormat.allCases.map(\.labelKey) + AttendMode.allCases.flatMap { [$0.labelKey, $0.chooseKey, $0.withdrawnKey] }
          + AttendRegistration.allCases.map(\.labelKey) + AttendOptionStatus.allCases.compactMap(\.badgeKey)
          + ["removed", "withdrawn", "scheduled"].map { "attend.status.\($0)" }
          + ["status", "registration", "cutoff_at", "action_url", "price_status", "currency", "language", "x"].map(AttendRules.changeFieldKey)
        let app = Bundle(for: AppModel.self)
        for lang in ["pt-PT", "en", "es"] {
            let path = try XCTUnwrap(app.path(forResource: lang, ofType: "lproj"), "missing \(lang).lproj")
            let bundle = try XCTUnwrap(Bundle(path: path))
            for k in keys {
                XCTAssertNotEqual(bundle.localizedString(forKey: k, value: "§missing§", table: nil), "§missing§", "\(lang): \(k)")
            }
        }
        let en = try XCTUnwrap(app.path(forResource: "en", ofType: "lproj").flatMap(Bundle.init(path:)))
        XCTAssertEqual(en.localizedString(forKey: "attend.privateHint", value: nil, table: nil).hasPrefix("Saved privately — only you see this"), true)
        XCTAssertEqual(en.localizedString(forKey: "attend.status.closed", value: nil, table: nil), "Registration closed")
        XCTAssertEqual(en.localizedString(forKey: "attend.withdrawn.online", value: nil, table: nil), "Online option withdrawn by the host")
    }
}
