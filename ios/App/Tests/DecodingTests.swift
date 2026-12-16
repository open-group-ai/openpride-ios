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

    func testOutingStopOrderAndDistance() throws {
        let data = Data(#"""
        {"reply":"ok","ai":false,"events":[
            {"id":"a","slug":"a","title":"A","status":"published","directionsAvailable":true},
            {"id":"b","slug":"b","title":"B","status":"published","directionsAvailable":true,
             "gapMinutes":45,"leg":{"straightLineKm":3},"forecast":{"temperature":17,"precipitation":25},"metro":{"station":"Centro"}}
        ],"resources":[],"news":[],"proposedActions":[],"missing":[]}
        """#.utf8)
        let response = try OPJSON.decoder().decode(ConciergeResponse.self, from: data)
        XCTAssertTrue(response.supportsPlan(["a", "b"]))
        XCTAssertFalse(response.supportsPlan(["b", "a"]))
        var first = try XCTUnwrap(response.events.first)
        let last = try XCTUnwrap(response.events.last)
        XCTAssertEqual(last.distance(after: first), 3)
        XCTAssertEqual(last.forecast?.temperature, 17)
        XCTAssertEqual(last.metro?.station, "Centro")
        first.directionsAvailable = false
        XCTAssertNil(last.distance(after: first))
    }

    func testOutingRequiresPublishedRealSources() throws {
        let original = String(decoding: try fixture("concierge"), as: UTF8.self)
        func supports(_ status: String, demo: Bool) throws -> Bool {
            let json = original.replacingOccurrences(of: #""is_demo":true"#, with: #""is_demo":\#(demo),"status":"\#(status)""#)
            let r = try OPJSON.decoder().decode(ConciergeResponse.self, from: Data(json.utf8))
            let id = try XCTUnwrap(r.events.first?.id)
            XCTAssertFalse(r.supportsPlan([id, id]))
            XCTAssertFalse(r.supportsPlan([id, "missing"]))
            return r.supportsPlan([id])
        }
        XCTAssertTrue(try supports("published", demo: false))
        XCTAssertFalse(try supports("published", demo: true))
        XCTAssertFalse(try supports("cancelled", demo: false))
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

    func testConfirmedPlanShortcut() throws {
        let id = "c983435e-75aa-43b4-b53c-70ba9f720421"
        func result(_ action: String, _ ok: Bool, _ value: String) throws -> ReceiptResult {
            let data = Data(#"{"ok":\#(ok),"action":"\#(action)","detail":{"planId":"\#(value)"}}"#.utf8)
            return try OPJSON.decoder().decode(ReceiptResult.self, from: data)
        }
        XCTAssertEqual(try result("create_plan", true, id).savedPlanID, id)
        XCTAssertNil(try result("create_plan", false, id).savedPlanID)
        XCTAssertNil(try result("save_event", true, id).savedPlanID)
        XCTAssertNil(try result("create_plan", true, "../").savedPlanID)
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

    @MainActor func testEventDetailDecodesVolunteerCapStaleAndAlsoListedBy() throws {
        let json = #"""
        {"event":{"id":"e1","slug":"arraial","title":"Arraial","status":"published","source_kind":"organizer",
          "volunteer_shift_cap":2,"stale_unlisted":true,
          "also_listed_by":[{"name":"Agenda LX","url":"https://agendalx.pt/e/1","last_seen_at":"2027-06-01T10:00:00.000Z"},
                            {"name":"Flyer","url":null,"last_seen_at":null}]},
         "viewer":{"rsvp":null,"is_organizer":false,"saved":false},"waitlist":0,
         "volunteerRoles":[{"id":"r1","title":"Bar","description":null,"shift_start":"2027-06-12T18:00:00.000Z",
           "shift_end":"2027-06-12T22:00:00.000Z","slots":4,"filled":4,"mine":true}]}
        """#
        let d = try OPJSON.decoder().decode(EventDetailResponse.self, from: Data(json.utf8))
        XCTAssertEqual(d.event.volunteerShiftCap, 2)
        XCTAssertEqual(d.event.staleUnlisted, true)
        XCTAssertEqual(d.event.alsoListedBy?.count, 2)
        XCTAssertEqual(d.event.alsoListedBy?[0].url, "https://agendalx.pt/e/1")
        XCTAssertNotNil(d.event.alsoListedBy?[0].lastSeenAt)
        XCTAssertNil(d.event.alsoListedBy?[1].url)
        XCTAssertEqual(d.volunteerRoles?.first?.mine, true)
        XCTAssertEqual(EventDetailScreen.volunteerNote(d.event), Lf("event.volunteerCap %lld", 2))

        let plain = try OPJSON.decoder().decode(EventsResponse.self, from: fixture("events")).events[0]
        XCTAssertNil(plain.volunteerShiftCap)
        XCTAssertNil(plain.staleUnlisted)
        XCTAssertNil(plain.alsoListedBy)
        XCTAssertEqual(EventDetailScreen.volunteerNote(plain), L("event.volunteerNoOverlap"))
    }

    func testOrgInvitesDecode() throws {
        let json = #"""
        {"invites":[{"id":"i1","role":"volunteer_lead","created_at":"2027-05-01T10:00:00.000Z","expires_at":"2027-05-15T10:00:00.000Z",
          "org_id":"o1","org_name":"Casa Arco-Íris","org_slug":"casa-arco-iris","invited_by":"Rita"}]}
        """#
        let r = try OPJSON.decoder().decode(OrgInvitesResponse.self, from: Data(json.utf8))
        let inv = try XCTUnwrap(r.invites.first)
        XCTAssertEqual(inv.role, "volunteer_lead")
        XCTAssertEqual(inv.orgName, "Casa Arco-Íris")
        XCTAssertEqual(inv.orgSlug, "casa-arco-iris")
        XCTAssertEqual(inv.invitedBy, "Rita")
        XCTAssertNotNil(OPJSON.date(inv.expiresAt))
        XCTAssertEqual(OrgInvite.roleLabel("volunteer_lead"), L("org.role.volunteer_lead"))
        let action = try OPJSON.decoder().decode(OrgInviteActionResponse.self, from: Data(#"{"ok":true,"orgId":"o1"}"#.utf8))
        XCTAssertEqual(action.orgId, "o1")
    }

    func testBlocksDecodeOneRowPerKind() throws {
        let json = #"{"blocks":[{"id":"u1","kind":"block","display_name":"Sam"},{"id":"u1","kind":"mute","display_name":"Sam"}]}"#
        let r = try OPJSON.decoder().decode(BlocksResponse.self, from: Data(json.utf8))
        XCTAssertEqual(r.blocks.map(\.kind), ["block", "mute"])
        XCTAssertEqual(r.blocks[0].displayName, "Sam")
        XCTAssertEqual(Set(r.blocks.map(\.rowId)).count, 2, "the same person blocked and muted needs two distinct rows")
    }

    func testNotificationsDecodeNumericIds() throws {
        // Shape returned by GET /api/v1/me/notifications on dev: a numeric serial id.
        let json = #"{"notifications":[{"id":30,"kind":"org.invited","payload":{"role":"editor","orgId":"o1","title":"Casa"},"read_at":null,"created_at":"2026-12-06T05:51:35.166Z"}]}"#
        let r = try OPJSON.decoder().decode(NotificationsResponse.self, from: Data(json.utf8))
        XCTAssertEqual(r.notifications.map(\.id), ["30"])
        XCTAssertNil(r.notifications[0].readAt)
        XCTAssertEqual(r.notifications[0].createdAt, "2026-12-06T05:51:35.166Z")
    }

    @MainActor func testNewNotificationKindsUsePayload() throws {
        func n(_ kind: String, _ payload: String) throws -> AppNotification {
            try OPJSON.decoder().decode(AppNotification.self, from: Data(#"{"id":"n","kind":"\#(kind)","payload":\#(payload)}"#.utf8))
        }
        XCTAssertEqual(NotificationsScreen.text(try n("volunteer.message", #"{"title":"Arraial","body":"Chega às 17h"}"#)),
                       Lf("notif.volunteer.message %@ %@", "Arraial", "Chega às 17h"))
        XCTAssertEqual(NotificationsScreen.text(try n("volunteer.shift_changed", #"{"title":"Arraial"}"#)),
                       Lf("notif.volunteer.shift_changed %@", "Arraial"))
        XCTAssertEqual(NotificationsScreen.text(try n("org.invited", #"{"title":"Casa","role":"editor"}"#)),
                       Lf("notif.org.invited %@ %@", "Casa", L("org.role.editor")))
        XCTAssertEqual(NotificationsScreen.text(try n("org.invite_accepted", #"{"from":"Rita","role":"admin"}"#)),
                       Lf("notif.org.invite_accepted %@ %@", "Rita", L("org.role.admin")))
        XCTAssertTrue(NotificationsScreen.text(try n("org.invited", #"{"title":"Casa","role":"editor"}"#)).contains("Casa"))
    }
}
