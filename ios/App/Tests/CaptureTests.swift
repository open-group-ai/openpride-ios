import XCTest
@testable import OpenPride

/// OP-EVO-2026-12-07-01: capture contract v1 models, state → next action, deep links and the
/// confirm/revision behaviour against stubbed API responses.
final class CaptureTests: XCTestCase {
    private let id = "0b6e3f9a-2c1d-4e5f-8a7b-9c0d1e2f3a4b"
    private let token = "AbCdEfGhIjKlMnOpQrStUv_-12"

    override func setUp() { MockURLProtocol.reset() }

    private func client() -> APIClient {
        let creds = SessionCredentials(store: MemorySecretStore())
        creds.saveCookie(name: "__Host-op_session", value: "s")
        creds.saveCSRF("csrf")
        return APIClient(environment: .dev, credentials: creds, configuration: MockURLProtocol.configuration())
    }

    private func captureJSON(state: String = "draft", revision: Int = 1, evidence: String? = nil, draft: String? = nil, event: String = "null") -> String {
        let d = draft ?? #"{"title":"Queer Film Night","starts_at":"2027-06-20T21:00","ends_at":null,"timezone":"Europe/Lisbon","venue":null,"address":null,"city":null,"is_free":null,"price":"8","currency":"EUR","availability":null,"accessibility":null,"cancelled":false,"notes":""}"#
        let ev = evidence ?? #"[{"field":"title","source":"jsonld","value":"Queer Film Night"},{"field":"starts_at","source":"jsonld","value":"2027-06-20T21:00"},{"field":"price","source":"jsonld","value":"8"}]"#
        return #"{"id":"\#(id)","contract_version":1,"url":"https://tickets.example.org/e/42","host":"tickets.example.org","state":"\#(state)","revision":\#(revision),"draft":\#(d),"missing":["venue","availability","accessibility"],"evidence":\#(ev),"event":\#(event),"receipt":null,"expires_at":"2026-12-20T10:00:00.000Z","created_at":"2026-12-06T10:00:00.000Z","updated_at":"2026-12-06T10:00:00.000Z"}"#
    }

    private func decode(_ json: String) throws -> Capture { try OPJSON.decoder().decode(Capture.self, from: Data(json.utf8)) }

    private static let eventJSON = #"{"id":"e1","slug":"lisbon-pride-2027","title":"Lisbon Pride 2027","starts_at":"2027-06-19T14:00:00.000Z","ends_at":null,"timezone":"Europe/Lisbon","venue_name":"Praça do Comércio","city":"Lisboa","is_free":true,"cost_min":"0.00","currency":"EUR","status":"published","cancel_reason":null,"source_url":"https://example.org/pride","source_kind":"organizer","ticket_url":null,"last_verified_at":"2026-12-01T09:00:00.000Z","revision":3,"updated_at":"2026-12-01T09:00:00.000Z"}"#

    // MARK: Decoding

    func testDecodesCheckPreviewWithMatchAndRemovedTracking() throws {
        let json = #"{"contract_version":1,"url":"https://example.org/pride","host":"example.org","removed":["utm_source","fbclid"],"event":\#(Self.eventJSON),"match":"source_url"}"#
        let c = try OPJSON.decoder().decode(CaptureCheck.self, from: Data(json.utf8))
        XCTAssertEqual(c.url, "https://example.org/pride")
        XCTAssertEqual(c.removed, ["utm_source", "fbclid"])
        XCTAssertEqual(c.event?.slug, "lisbon-pride-2027")
        XCTAssertEqual(c.event?.venueName, "Praça do Comércio")
        XCTAssertEqual(c.event?.costMin?.value, 0)
        XCTAssertEqual(c.match, "source_url")
        XCTAssertFalse(c.event?.isCancelled ?? true)
    }

    func testDecodesDraftCaptureAndKeepsUnknownFieldsNil() throws {
        let c = try decode(captureJSON())
        XCTAssertEqual(c.state, .draft)
        XCTAssertEqual(c.revision, 1)
        XCTAssertEqual(c.fields.title, "Queer Film Night")
        XCTAssertEqual(c.fields.startsAt, "2027-06-20T21:00")
        XCTAssertNil(c.fields.venue)
        XCTAssertNil(c.fields.isFree)
        XCTAssertEqual(c.evidence?.count, 3)
        XCTAssertTrue(c.isEditable)
    }

    func testUnknownStateDecodesTolerantlyAsManualFlow() throws {
        let c = try decode(captureJSON(state: "something_new"))
        XCTAssertEqual(c.state, .unknown)
        XCTAssertEqual(CaptureFlow.nextAction(check: nil, capture: c, signedIn: true), .fillManually)
    }

    func testDecodesConfirmReceipt() throws {
        let r = try OPJSON.decoder().decode(CaptureConfirmResponse.self, from: Data(#"{"receipt":{"plan_id":"p1","item_id":"i1","kind":"note","confirmed_at":"2026-12-06T10:05:00.000Z","contract_version":1},"replayed":false}"#.utf8))
        XCTAssertEqual(r.receipt.planId, "p1")
        XCTAssertEqual(r.receipt.kind, "note")
        XCTAssertEqual(r.replayed, false)
    }

    // MARK: State → next action

    func testNextActionPerState() throws {
        let check = try OPJSON.decoder().decode(CaptureCheck.self, from: Data(#"{"url":"https://a.org/e","host":"a.org","removed":[],"event":null}"#.utf8))
        XCTAssertEqual(CaptureFlow.nextAction(check: nil, capture: nil, signedIn: false), .enterLink)
        XCTAssertEqual(CaptureFlow.nextAction(check: check, capture: nil, signedIn: false), .signInToSave)
        XCTAssertEqual(CaptureFlow.nextAction(check: check, capture: nil, signedIn: true), .createCapture)
        XCTAssertEqual(CaptureFlow.nextAction(check: check, capture: try decode(captureJSON(state: "matched", event: Self.eventJSON)), signedIn: true), .addMatchedToPlan)
        XCTAssertEqual(CaptureFlow.nextAction(check: nil, capture: try decode(captureJSON(state: "draft")), signedIn: true), .completeDraft)
        XCTAssertEqual(CaptureFlow.nextAction(check: nil, capture: try decode(captureJSON(state: "manual")), signedIn: true), .fillManually)
        let receipt = CaptureReceipt(planId: "p1", itemId: "i1", kind: "event", confirmedAt: nil, contractVersion: 1)
        XCTAssertEqual(CaptureFlow.nextAction(check: nil, capture: try decode(captureJSON()).confirmed(receipt), signedIn: true), .viewReceipt)
    }

    func testFieldOriginsNeverClaimUnknownValues() throws {
        let c = try decode(captureJSON(evidence: #"[{"field":"title","source":"jsonld","value":"x"},{"field":"venue","source":"member","value":"edited"}]"#,
                                       draft: #"{"title":"Queer Film Night","starts_at":null,"timezone":null,"venue":"Cinema São Jorge","notes":""}"#))
        XCTAssertEqual(CaptureFlow.origin(of: "title", in: c), .page)
        XCTAssertEqual(CaptureFlow.origin(of: "venue", in: c), .member)
        XCTAssertEqual(CaptureFlow.origin(of: "starts_at", in: c), .unknown)
        XCTAssertEqual(CaptureFlow.origin(of: "timezone", in: c), .unknown)
        XCTAssertEqual(CaptureFlow.fromPage(c), ["title"])
        // A save sends unknown fields as null and the server logs that as a member edit: still "unknown".
        let saved = try decode(captureJSON(evidence: #"[{"field":"title","source":"member","value":"QA"},{"field":"starts_at","source":"member","value":null}]"#,
                                           draft: #"{"title":"QA","starts_at":null,"timezone":null,"venue":null,"notes":""}"#))
        XCTAssertEqual(CaptureFlow.origin(of: "title", in: saved), .member)
        XCTAssertEqual(CaptureFlow.origin(of: "starts_at", in: saved), .unknown)
    }

    func testMissingOrderAndConfirmEligibility() throws {
        let c = try decode(captureJSON())
        XCTAssertEqual(CaptureFlow.missing(c), ["venue", "availability", "accessibility"])
        XCTAssertTrue(CaptureFlow.canConfirm(c, hasUnsavedEdits: false))
        XCTAssertFalse(CaptureFlow.canConfirm(c, hasUnsavedEdits: true), "unsaved edits must be saved first")
        let untitled = try decode(captureJSON(state: "manual", draft: #"{"title":null,"notes":""}"#))
        XCTAssertFalse(CaptureFlow.canConfirm(untitled, hasUnsavedEdits: false), "a manual capture needs a title")
        XCTAssertTrue(CaptureFlow.canConfirm(try decode(captureJSON(state: "matched", event: Self.eventJSON)), hasUnsavedEdits: false))
        let cancelled = Self.eventJSON.replacingOccurrences(of: "published", with: "cancelled")
        XCTAssertFalse(CaptureFlow.canConfirm(try decode(captureJSON(state: "matched", event: cancelled)), hasUnsavedEdits: false))
        XCTAssertFalse(CaptureFlow.canConfirm(try decode(captureJSON(state: "matched")), hasUnsavedEdits: false))
    }

    func testDraftTimesRoundTripInTheEventZone() throws {
        let d = try XCTUnwrap(CaptureFlow.date(fromDraft: "2027-06-20T21:00", timezone: "Europe/Lisbon"))
        XCTAssertEqual(d.timeIntervalSince1970, 1813521600, "21:00 Lisbon summer time is 20:00 UTC")
        XCTAssertEqual(CaptureFlow.draftString(from: d, timezone: "Europe/Lisbon"), "2027-06-20T21:00")
        XCTAssertEqual(CaptureFlow.date(fromDraft: "2027-06-20T20:00:00Z", timezone: nil), d)
        XCTAssertNil(CaptureFlow.date(fromDraft: nil, timezone: "Europe/Lisbon"))
    }

    func testPatchBodyUsesServerKeysAndSendsNullForUnknown() throws {
        let body = CapturePatch(revision: 2, title: "Night", startsAt: nil, timezone: nil, venue: "Cinema", notes: "")
        let json = String(data: try OPJSON.encoder().encode(body), encoding: .utf8)
        XCTAssertEqual(json, #"{"notes":"","revision":2,"starts_at":null,"timezone":null,"title":"Night","venue":"Cinema"}"#)
        let untitled = CapturePatch(revision: 2, title: nil, startsAt: "2027-06-20T21:00", timezone: "Europe/Lisbon", venue: nil, notes: "x")
        XCTAssertFalse(String(data: try OPJSON.encoder().encode(untitled), encoding: .utf8)!.contains("title"), "an empty title is never sent")
    }

    // MARK: Deep links

    func testCaptureDeepLinks() {
        let r = { (s: String) in DeepLinks.resolve(URL(string: s)!) }
        XCTAssertEqual(r("https://openpride.run/capture?url=https%3A%2F%2Fexample.org%2Fe%3Futm_source%3Dx"), .route(.capture("https://example.org/e?utm_source=x")))
        XCTAssertEqual(r("https://dev.openpride.run/en/capture?text=Look%20https%3A%2F%2Fexample.org%2Fe%21"), .route(.capture("https://example.org/e")))
        XCTAssertEqual(r("openpride://capture?url=https%3A%2F%2Fexample.org%2Fe"), .route(.capture("https://example.org/e")))
        XCTAssertEqual(r("https://openpride.run/capture"), .route(.capture(nil)))
        XCTAssertEqual(r("https://openpride.run/capture?url=http%3A%2F%2Fexample.org"), .route(.capture(nil)), "only https links are prefilled")
        XCTAssertEqual(r("https://openpride.run/capture/r/\(token)"), .route(.captureResume(token)))
        XCTAssertEqual(r("openpride://capture/r/\(token)"), .route(.captureResume(token)))
        XCTAssertNil(r("https://openpride.run/capture/r/short"))
        XCTAssertNil(r("https://openpride.run/capture/r/..%2F..%2Fadmin"))
        XCTAssertNil(r("https://openpride.run/capture/other"))
        XCTAssertEqual(DeepLink.route(.capture(nil)).tab, .home)
        XCTAssertEqual(DeepLink.route(.captureResume(token)).tab, .home)
    }

    func testConciergeSaveLinkSuggestionIsTolerant() throws {
        func decode(_ extra: String) throws -> ConciergeResponse {
            try OPJSON.decoder().decode(ConciergeResponse.self, from: Data(#"{"reply":"ok","ai":true,"events":[],"resources":[],"news":[],"proposedActions":[],"missing":[]\#(extra)}"#.utf8))
        }
        XCTAssertEqual(try decode(#","suggestedWorkflow":"save_link","suggestedInput":{"url":"https://example.org/e","when":"2027-06-20"}"#).suggestedCaptureURL, "https://example.org/e")
        XCTAssertNil(try decode(#","suggestedWorkflow":"save_link","suggestedInput":"weird""#).suggestedCaptureURL)
        XCTAssertNil(try decode(#","suggestedWorkflow":"night_out","suggestedInput":{"url":"https://example.org/e"}"#).suggestedCaptureURL)
        XCTAssertNil(try decode("").suggestedCaptureURL)
    }

    // MARK: Model against the API

    @MainActor
    func testConfirmRetryReusesTheSameIdempotencyKey() async throws {
        let api = client()
        MockURLProtocol.stub("/api/v1/captures/\(id)", json: #"{"capture":\#(captureJSON())}"#)
        var keys = 0
        let model = CaptureModel(makeKey: { keys += 1; return "key-attempt-\(keys)" })
        await model.open(id: id, api)
        XCTAssertNotNil(model.capture)

        MockURLProtocol.stub("/api/v1/captures/\(id)/confirm", status: 503, json: #"{"error":"unavailable"}"#)
        await model.confirm(target: .existing("11111111-2222-3333-4444-555555555555"), newPlanTitle: "", defaultTitle: "My plan", api)
        XCTAssertNotNil(model.error)
        XCTAssertEqual(model.confirmKey, "key-attempt-1")

        MockURLProtocol.stub("/api/v1/captures/\(id)/confirm", status: 201, json: #"{"receipt":{"plan_id":"11111111-2222-3333-4444-555555555555","item_id":"i1","kind":"note","confirmed_at":"2026-12-06T10:05:00.000Z"},"replayed":false}"#)
        await model.confirm(target: .existing("11111111-2222-3333-4444-555555555555"), newPlanTitle: "", defaultTitle: "My plan", api)
        XCTAssertEqual(model.capture?.state, .confirmed)
        XCTAssertEqual(model.capture?.receipt?.planId, "11111111-2222-3333-4444-555555555555")
        XCTAssertNil(model.confirmKey)
        XCTAssertEqual(keys, 1, "one key per confirm attempt")

        let bodies = MockURLProtocol.recorded().filter { $0.url?.path.hasSuffix("/confirm") == true }.compactMap(Self.body(of:))
        XCTAssertEqual(bodies.count, 2)
        XCTAssertTrue(bodies.allSatisfy { $0.contains(#""idempotencyKey":"key-attempt-1""#) && $0.contains(#""revision":1"#) })
        XCTAssertFalse(bodies[0].contains("newPlanTitle"))
    }

    @MainActor
    func testStaleConfirmRefreshesAndTellsTheMember() async throws {
        let api = client()
        MockURLProtocol.stub("/api/v1/captures/\(id)", json: #"{"capture":\#(captureJSON(revision: 1))}"#)
        let model = CaptureModel(makeKey: { "k-\(UUID().uuidString.prefix(8))" })
        await model.open(id: id, api)
        MockURLProtocol.stub("/api/v1/captures/\(id)/confirm", status: 409, json: #"{"error":"stale","capture":\#(captureJSON(revision: 3))}"#)
        await model.confirm(target: .new, newPlanTitle: "", defaultTitle: "My plan", api)
        XCTAssertEqual(model.capture?.revision, 3)
        XCTAssertNotEqual(model.capture?.state, .confirmed)
        XCTAssertNotNil(model.notice)
        XCTAssertNil(model.error)
        XCTAssertNil(model.confirmKey, "the next confirm is a new attempt for the new revision")
        let body = try XCTUnwrap(MockURLProtocol.recorded().last.flatMap(Self.body(of:)))
        XCTAssertTrue(body.contains(#""newPlanTitle":"Queer Film Night""#), "new plan defaults to the draft title")
    }

    @MainActor
    func testAlreadyConfirmedShowsTheStoredReceipt() async throws {
        let api = client()
        MockURLProtocol.stub("/api/v1/captures/\(id)", json: #"{"capture":\#(captureJSON())}"#)
        let model = CaptureModel()
        await model.open(id: id, api)
        MockURLProtocol.stub("/api/v1/captures/\(id)/confirm", status: 409, json: #"{"error":"already_confirmed","receipt":{"plan_id":"p9","item_id":"i9","kind":"note","confirmed_at":"2026-12-06T10:05:00.000Z"}}"#)
        await model.confirm(target: .new, newPlanTitle: "Weekend", defaultTitle: "My plan", api)
        XCTAssertEqual(model.capture?.state, .confirmed)
        XCTAssertEqual(model.capture?.receipt?.planId, "p9")
        XCTAssertEqual(model.nextAction(signedIn: true), .viewReceipt)
    }

    @MainActor
    func testStalePatchKeepsEventFactsAndNotifies() async throws {
        let api = client()
        MockURLProtocol.stub("/api/v1/captures/\(id)", json: #"{"capture":\#(captureJSON())}"#)
        let model = CaptureModel()
        await model.open(id: id, api)
        MockURLProtocol.stub("/api/v1/captures/\(id)", status: 409, json: #"{"error":"stale","capture":\#(captureJSON(revision: 2))}"#)
        let ok = await model.save(CapturePatch(revision: 1, title: "X", startsAt: nil, timezone: nil, venue: nil, notes: ""), api)
        XCTAssertFalse(ok)
        XCTAssertEqual(model.capture?.revision, 2)
        XCTAssertNotNil(model.notice)
        let patch = try XCTUnwrap(MockURLProtocol.recorded().last)
        XCTAssertEqual(patch.httpMethod, "PATCH")
        XCTAssertEqual(patch.value(forHTTPHeaderField: "X-CSRF-Token"), "csrf")
    }

    @MainActor
    func testGuestCheckSendsOnlyTheLinkAndCreateUsesIosSurface() async throws {
        let api = client()
        MockURLProtocol.stub("/api/v1/captures/check", json: #"{"contract_version":1,"url":"https://a.org/e","host":"a.org","removed":["utm_source"],"event":null,"match":null}"#)
        MockURLProtocol.stub("/api/v1/captures", status: 201, json: #"{"capture":\#(captureJSON(state: "manual")),"removed":["utm_source"],"resumed":false}"#)
        let model = CaptureModel(input: "  https://a.org/e?utm_source=x  ")
        await model.runCheck(api)
        XCTAssertEqual(model.check?.removed, ["utm_source"])
        XCTAssertEqual(model.nextAction(signedIn: false), .signInToSave)
        await model.createCapture(api)
        XCTAssertEqual(model.nextAction(signedIn: true), .fillManually)
        let reqs = MockURLProtocol.recorded()
        XCTAssertEqual(reqs.count, 2)
        XCTAssertEqual(Self.body(of: reqs[0]), #"{"url":"https:\/\/a.org\/e?utm_source=x"}"#)
        XCTAssertEqual(Self.body(of: reqs[1]), #"{"surface":"ios","url":"https:\/\/a.org\/e"}"#, "the cleaned link is what gets saved")
    }

    func testSharedLinkExtraction() {
        XCTAssertEqual(CaptureFlow.sharedLink(["Join us! https://example.org/e/1)."]), "https://example.org/e/1")
        XCTAssertEqual(CaptureFlow.sharedLink([nil, "no link", "https://b.org/x"]), "https://b.org/x")
        XCTAssertNil(CaptureFlow.sharedLink(["http://insecure.org/e"]))
        XCTAssertNil(CaptureFlow.sharedLink(["https://localhost.localdomain/e"]))
        XCTAssertNil(CaptureFlow.sharedLink(["https://127.0.0.1/e"]))
        XCTAssertTrue(CaptureFlow.isResumeToken(token))
        XCTAssertFalse(CaptureFlow.isResumeToken("ção_ção_ção_ção_ção_ção"))
    }

    // MARK: Continue on another device

    private var handoffJSON: String {
        #"{"token":"\#(token)","url":"https://dev.openpride.run/capture/r/\#(token)","expires_at":"2026-12-06T10:30:00.000Z"}"#
    }

    func testDecodesHandoffLinkAndExpiry() throws {
        let h = try OPJSON.decoder().decode(CaptureHandoff.self, from: Data(handoffJSON.utf8))
        XCTAssertEqual(h.token, token)
        XCTAssertEqual(h.link?.path, "/capture/r/\(token)")
        XCTAssertEqual(h.expiry, Date(timeIntervalSince1970: 1_796_553_000))
        XCTAssertFalse(h.isExpired(now: Date(timeIntervalSince1970: 1_796_552_999)))
        XCTAssertTrue(h.isExpired(now: Date(timeIntervalSince1970: 1_796_553_000)))
        // The link resolves back to the in-app resume route.
        XCTAssertEqual(DeepLinks.resolve(h.link!), .route(.captureResume(token)))
    }

    @MainActor
    func testHandoffCreatesLinkThenStopSharingRevokesIt() async throws {
        let api = client()
        MockURLProtocol.stub("/api/v1/captures/\(id)", json: #"{"capture":\#(captureJSON(state: "matched"))}"#)
        let model = CaptureModel()
        await model.open(id: id, api)
        XCTAssertTrue(model.canHandOff)

        MockURLProtocol.stub("/api/v1/captures/\(id)/handoff", json: handoffJSON)
        await model.startHandoff(api)
        XCTAssertNil(model.error)
        XCTAssertEqual(model.handoff?.url, "https://dev.openpride.run/capture/r/\(token)")

        MockURLProtocol.stub("/api/v1/captures/\(id)/handoff", status: 204, json: "")
        await model.stopHandoff(api)
        XCTAssertNil(model.error)
        XCTAssertNil(model.handoff)

        let calls = MockURLProtocol.recorded().filter { $0.url?.path.hasSuffix("/handoff") == true }
        XCTAssertEqual(calls.map(\.httpMethod), ["POST", "DELETE"])
        XCTAssertTrue(calls.allSatisfy { $0.value(forHTTPHeaderField: "X-CSRF-Token") == "csrf" }, "writes carry the CSRF token")
        XCTAssertEqual(Self.body(of: calls[0]), "{}", "the handoff request carries no data (an empty JSON object)")
    }

    @MainActor
    func testHandoffOnlyForMatchedOrDraftCaptures() async throws {
        let api = client()
        for (state, allowed) in [("matched", true), ("draft", true), ("manual", false), ("confirmed", false)] {
            MockURLProtocol.reset()
            MockURLProtocol.stub("/api/v1/captures/\(id)", json: #"{"capture":\#(captureJSON(state: state))}"#)
            MockURLProtocol.stub("/api/v1/captures/\(id)/handoff", json: handoffJSON)
            let model = CaptureModel()
            await model.open(id: id, api)
            XCTAssertEqual(model.canHandOff, allowed, state)
            await model.startHandoff(api)
            XCTAssertEqual(model.handoff != nil, allowed, state)
            XCTAssertEqual(MockURLProtocol.recorded().contains { $0.url?.path.hasSuffix("/handoff") == true }, allowed, state)
        }
    }

    @MainActor
    func testHandoffIsClearedByConfirmAndAlreadyRevokedStopIsNotAnError() async throws {
        let api = client()
        MockURLProtocol.stub("/api/v1/captures/\(id)", json: #"{"capture":\#(captureJSON())}"#)
        MockURLProtocol.stub("/api/v1/captures/\(id)/handoff", json: handoffJSON)
        let model = CaptureModel(makeKey: { "k1" })
        await model.open(id: id, api)
        await model.startHandoff(api)
        XCTAssertNotNil(model.handoff)

        // Revoked elsewhere (or a newer link replaced it): DELETE answers 404; the link is gone either way.
        MockURLProtocol.stub("/api/v1/captures/\(id)/handoff", status: 404, json: #"{"error":"not_found"}"#)
        await model.stopHandoff(api)
        XCTAssertNil(model.handoff)
        XCTAssertNil(model.error)

        MockURLProtocol.stub("/api/v1/captures/\(id)/handoff", json: handoffJSON)
        await model.startHandoff(api)
        MockURLProtocol.stub("/api/v1/captures/\(id)/confirm", status: 201, json: #"{"receipt":{"plan_id":"p1","item_id":"i1","kind":"note","confirmed_at":"2026-12-06T10:05:00.000Z"},"replayed":false}"#)
        await model.confirm(target: .existing("p1"), newPlanTitle: "", defaultTitle: "Plan", api)
        XCTAssertEqual(model.capture?.state, .confirmed)
        XCTAssertNil(model.handoff, "confirming revokes the resume link server-side")
        XCTAssertFalse(model.canHandOff)
    }

    @MainActor
    func testHandoffFailureKeepsNoLinkAndShowsTheError() async throws {
        let api = client()
        MockURLProtocol.stub("/api/v1/captures/\(id)", json: #"{"capture":\#(captureJSON())}"#)
        MockURLProtocol.stub("/api/v1/captures/\(id)/handoff", status: 410, json: #"{"error":"expired"}"#)
        let model = CaptureModel()
        await model.open(id: id, api)
        await model.startHandoff(api)
        XCTAssertNil(model.handoff)
        XCTAssertEqual(model.error?.code, "expired")
    }

    private static func body(of req: URLRequest) -> String? {
        if let d = req.httpBody { return String(data: d, encoding: .utf8) }
        guard let s = req.httpBodyStream else { return nil }
        s.open(); defer { s.close() }
        var data = Data(); var buf = [UInt8](repeating: 0, count: 4096)
        while s.hasBytesAvailable { let n = s.read(&buf, maxLength: buf.count); if n <= 0 { break }; data.append(buf, count: n) }
        return String(data: data, encoding: .utf8)
    }
}
