import XCTest
@testable import OpenPride

/// Fixtures are trimmed responses captured from https://dev.openpride.run (demo data);
/// invite tokens are synthetic.
final class CityGraphDecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ t: T.Type, _ name: String) throws -> T { try OPJSON.decoder().decode(T.self, from: fixture(name)) }

    func testCityHubDecodesQualityFreshnessAndProvenance() throws {
        let h = try decode(CityHubResponse.self, "city_hub")
        XCTAssertEqual(h.city.slug, "lisboa")
        XCTAssertEqual(h.city.launchStatus, "development")
        XCTAssertEqual(h.quality?.score, 71)
        XCTAssertEqual(h.quality?.meetsMinimumDensity, false)
        XCTAssertEqual(h.quality?.minimumListings, 25)
        XCTAssertEqual(h.freshness?.stale, 1)
        XCTAssertEqual(h.counts?.places, 7)
        XCTAssertEqual(h.thisWeek.first?.isDemo, true)
        XCTAssertEqual(h.notes?["safety"], "no_safety_claims")
        let hall = try XCTUnwrap(h.places.first { $0.slug == "demo-riverside-hall" })
        XCTAssertEqual(hall.provenance?.trustStatus, "source_verified")
        XCTAssertEqual(hall.accessibilityFacts.map(\.normalizedFeature), ["accessibletoilet", "stepfree"])
        XCTAssertTrue(hall.accessibilityFacts.allSatisfy { $0.value && $0.evidence != nil && $0.checkedAt != nil })
        let gallery = try XCTUnwrap(h.places.first { $0.slug == "demo-spectrum-gallery" })
        XCTAssertEqual(gallery.provenance?.freshness, "stale")
        XCTAssertTrue(gallery.accessibilityFacts.isEmpty, "empty accessibility object means no evidence")
        XCTAssertNotNil(h.organizations.first?.provenance)
        XCTAssertEqual(h.resources.first?.provenance?.canonicalUrl, "https://casa-qui.pt/")
    }

    func testPlaceDetailDecodesNeighboursAndCity() throws {
        let d = try decode(PlaceDetailResponse.self, "place")
        XCTAssertEqual(d.place.slug, "demo-arco-books")
        XCTAssertEqual(d.place.citySlug, "lisboa")
        XCTAssertEqual(d.place.queerOwned, true)
        XCTAssertEqual(d.place.provenance?.license, "CC0 (synthetic)")
        XCTAssertNotNil(OPJSON.date(d.place.provenance?.nextReviewAt))
        XCTAssertEqual(d.neighbours?.map(\.rel), ["located_in", "public_nearby"])
        XCTAssertEqual(d.notes?["openingHours"], "not_verified")
    }

    func testPassportEntryIsSelfReported() throws {
        let p = try decode(PassportResponse.self, "passport")
        XCTAssertTrue(p.settings.enabled)
        XCTAssertFalse(p.settings.paused)
        XCTAssertNil(p.settings.retentionDays)
        let e = try XCTUnwrap(p.entries.first)
        XCTAssertEqual(e.kind, "checkin_self")
        XCTAssertTrue(e.isSelfReportedCheckIn)
        XCTAssertEqual(e.attestation, "self_reported")
        XCTAssertEqual(e.refKind, "place")
        XCTAssertEqual(e.occurredOn, "2026-12-04")
    }

    func testPassportSettingsBodyEncodesNullRetentionOnlyWhenAsked() throws {
        let keep = String(data: try OPJSON.encoder().encode(PassportSettingsBody(enabled: nil, paused: true, retentionDays: nil, sendRetention: false)), encoding: .utf8)
        XCTAssertEqual(keep, #"{"paused":true}"#)
        let forever = String(data: try OPJSON.encoder().encode(PassportSettingsBody(enabled: nil, paused: nil, retentionDays: nil, sendRetention: true)), encoding: .utf8)
        XCTAssertEqual(forever, #"{"retentionDays":null}"#)
    }

    func testPlanDetailDecodesItemsVotesHiddenMembersAndInvites() throws {
        let d = try decode(PlanDetailResponse.self, "plan_detail")
        XCTAssertEqual(d.role, "owner")
        XCTAssertEqual(d.plan.byAssistant, true)
        XCTAssertEqual(d.plan.endsOn, "2026-12-06")
        XCTAssertEqual(d.items.count, 2)
        XCTAssertEqual(d.items[0].kind, "place")
        XCTAssertEqual(d.items[0].displayTitle, "Demo: Arco Books")
        XCTAssertEqual(d.items[0].addedByMe, true)
        XCTAssertNil(d.items[0].myVote)
        XCTAssertEqual(d.items[1].myVote, 1)
        XCTAssertEqual(d.items[1].score, 1)
        XCTAssertEqual(d.members.first?.isOwner, true)
        XCTAssertEqual(d.members.first?.isSelf, true)
        let hidden = d.members[1]
        XCTAssertNil(hidden.displayName, "participants who hide their profile arrive without a name")
        XCTAssertNil(hidden.status)
        XCTAssertEqual(d.invites?.first?.state, "ok")
        XCTAssertEqual(d.invites?.first?.maxUses, 10)
    }

    func testWorkflowRunAwaitingConfirmationWithProposals() throws {
        let r = try decode(WorkflowRunResponse.self, "workflow_run").run
        XCTAssertEqual(r.workflow, "plan_with_friends")
        XCTAssertTrue(r.awaitingConfirmation)
        XCTAssertFalse(r.canResume)
        XCTAssertEqual(r.output?.outcome, "proposed")
        XCTAssertEqual(r.output?.proposals?.map(\.tool), ["plans.create_private", "plans.create_invite_link"])
        XCTAssertEqual(r.output?.proposals?.map(\.seq), [3, 4])
        XCTAssertEqual(r.output?.proposals?.first?.requiresConfirmation, true)
        XCTAssertEqual(r.steps?.filter { $0.requiresConfirmation == true }.count, 2)
        XCTAssertEqual(r.output?.findings?.field("city")?.field("launch_status")?.stringValue, "development")
        XCTAssertEqual(r.output?.findings?.field("places")?.arrayValue?.count, 1)
        XCTAssertEqual(r.confirmDigest, "3f2a9c0d1e5b7a64c8d2f0e1b3a59d7c6e4f2a1b0c9d8e7f6a5b4c3d2e1f0a9b")
    }

    /// B3: the confirmation sends back the digest of exactly what was shown (camelCase body keys, sorted).
    func testWorkflowConfirmBodyCarriesDigest() throws {
        let body = try String(decoding: OPJSON.encoder().encode(WorkflowConfirmBody(steps: [3], digest: "abc")), as: UTF8.self)
        XCTAssertEqual(body, #"{"digest":"abc","steps":[3]}"#)
        let none = try String(decoding: OPJSON.encoder().encode(WorkflowConfirmBody(steps: nil, digest: nil)), as: UTF8.self)
        XCTAssertEqual(none, "{}")
    }

    func testWorkflowReceiptVerifiesEachActionAndHidesSecrets() throws {
        let resp = try decode(WorkflowRunResponse.self, "workflow_receipt")
        let rc = try XCTUnwrap(resp.run.receipt)
        XCTAssertEqual(resp.run.state, "completed")
        XCTAssertEqual(rc.final, "completed")
        XCTAssertEqual(rc.authorization?.method, "explicit_member_confirmation")
        XCTAssertEqual(rc.actions.map(\.tool), ["plans.create_private", "plans.create_invite_link"])
        XCTAssertTrue(rc.actions.allSatisfy { $0.verification?.ok == true })
        XCTAssertEqual(rc.actions[1].result?.field("token")?.stringValue, "[returned_once]", "the receipt never stores the invite token")
        let once = try XCTUnwrap(resp.returnedOnce?.field("4"))
        XCTAssertTrue(once.field("url")?.stringValue?.hasPrefix("https://") == true)
        let planId = rc.actions[0].result?.field("plan_id")?.stringValue ?? rc.actions[0].result?.field("planId")?.stringValue
        XCTAssertNotNil(planId)
    }

    func testCitiesResponseKeepsLegacyCitiesAndAddsHubs() throws {
        let json = #"{"cities":[{"city":"Lisboa","country":"PT","events":4}],"hubs":[{"id":"c1","slug":"lisboa","name":"Lisboa","country":"PT","launch_status":"development","is_demo":false,"places":7,"upcoming_events":4}]}"#
        let r = try OPJSON.decoder().decode(CitiesResponse.self, from: Data(json.utf8))
        XCTAssertEqual(r.cities.first?.events, 4)
        XCTAssertEqual(r.hubs?.first?.upcomingEvents, 4)
        XCTAssertEqual(r.hubs?.first?.launchStatus, "development")
    }
}

final class PlanInviteDeepLinkTests: XCTestCase {
    private func r(_ s: String) -> DeepLink? { DeepLinks.resolve(URL(string: s)!) }
    private let token = "v200WE5K7PDw0WlqT0cxfYS2BjkaVYXV"

    func testPlanInviteUniversalAndCustomSchemeLinks() {
        XCTAssertEqual(r("https://openpride.run/plan-invites/\(token)"), .route(.planInvite(token)))
        XCTAssertEqual(r("https://dev.openpride.run/plan-invites/\(token)"), .route(.planInvite(token)))
        XCTAssertEqual(r("https://openpride.run/plans/join/\(token)"), .route(.planInvite(token)), "path the API currently mints")
        XCTAssertEqual(r("openpride://plan-invites/\(token)"), .route(.planInvite(token)))
        XCTAssertEqual(r("openpride:///plan-invites/\(token)"), .route(.planInvite(token)))
        XCTAssertEqual(r("https://openpride.run/en/plan-invites/\(token)?utm=x"), .route(.planInvite(token)))
        XCTAssertEqual(DeepLink.route(.planInvite(token)).tab, .myLife)
    }

    func testPlanInviteRejectsUnsafeOrMissingTokens() {
        XCTAssertNil(r("https://openpride.run/plan-invites/"))
        XCTAssertNil(r("https://openpride.run/plan-invites/a%2Fb"))
        XCTAssertNil(r("https://openpride.run/plans/join"))
        XCTAssertNil(r("https://evil.example/plan-invites/\(token)"))
    }

    func testCityPlacePassportPlanAndWorkflowLinks() {
        XCTAssertEqual(r("https://openpride.run/cities"), .route(.cities))
        XCTAssertEqual(r("https://openpride.run/cities/lisboa"), .route(.city("lisboa")))
        XCTAssertEqual(r("openpride://places/demo-arco-books"), .route(.place("demo-arco-books")))
        XCTAssertEqual(r("openpride://me/passport"), .route(.passport))
        XCTAssertEqual(r("https://openpride.run/me/plans/f7cf5e32-f8fc-4815-a83d-b3ac34b4480b"), .route(.plan("f7cf5e32-f8fc-4815-a83d-b3ac34b4480b")))
        XCTAssertEqual(r("openpride://me/plans"), .route(.plans))
        XCTAssertEqual(r("openpride://concierge/workflows"), .route(.workflows))
        XCTAssertEqual(r("openpride://concierge"), .concierge)
        XCTAssertEqual(r("openpride://me"), .tab(.myLife))
        XCTAssertEqual(DeepLink.route(.place("x")).tab, .discover)
    }

    @MainActor func testOpeningInviteLinkSelectsMyLifeAndPushesInvite() {
        let app = AppModel(environment: .dev, store: MemorySecretStore(), configuration: MockURLProtocol.configuration())
        XCTAssertTrue(app.open(URL(string: "https://openpride.run/plan-invites/\(token)")!))
        XCTAssertEqual(app.selectedTab, .myLife)
        XCTAssertEqual(app.myLifePath.count, 1)
    }
}
