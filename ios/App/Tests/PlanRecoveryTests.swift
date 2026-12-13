import XCTest
@testable import OpenPride

/// OP-EVO-2026-12-08-01 §2.3: change-recovery payloads decode from the API shape, and changed values render safely.
final class PlanRecoveryTests: XCTestCase {
    func testDecodesChangesAndReceipts() throws {
        let changes = Data(#"{"plan_revision":4,"changes":[{"item_id":"i1","event_id":"e1","title":"Party","status":"published","from_revision":1,"to_revision":3,"changed_at":"2026-12-08T10:00:00.000Z","changes":[{"field":"venue_name","before":"A","after":"B"},{"field":"cost","before":0,"after":12.5},{"field":"location","before":null,"after":null}],"source_url":"https://example.org/s","source_kind":"organizer"}],"checked_at":"2026-12-08T10:01:00.000Z"}"#.utf8)
        let c = try OPJSON.decoder().decode(PlanChangesResponse.self, from: changes).changes
        XCTAssertEqual(c.count, 1)
        XCTAssertEqual(c[0].fromRevision, 1); XCTAssertEqual(c[0].toRevision, 3)
        XCTAssertEqual(PlanRecoverySection.value("venue_name", c[0].changes[0].after), "B")
        XCTAssertEqual(PlanRecoverySection.value("cost", c[0].changes[1].after), "12.5")
        XCTAssertEqual(PlanRecoverySection.value("cost", c[0].changes[1].before), "0")
        XCTAssertEqual(PlanRecoverySection.value("location", c[0].changes[2].after), L("recovery.unknown"))
        let receipts = Data(#"{"receipts":[{"recovery_id":"r1","plan_id":"p1","plan_revision":5,"previous_revision":4,"confirmed_at":"2026-12-08T10:05:00.000Z","buffer":{"from":15,"to":20},"replaced":[{"item_id":"i1","from_title":"Party","to_event_id":"e2","to_title":"Other party","to_starts_at":"2026-12-08T22:00:00.000Z","to_venue_name":"C","source_url":null}],"removed_item_ids":[],"removed_titles":[null],"conflicts_after":0,"digest_prefix":"abcd","calendar_url":"https://x/c.ics"}]}"#.utf8)
        let r = try OPJSON.decoder().decode(PlanRecoveryReceiptsResponse.self, from: receipts).receipts
        XCTAssertEqual(r.first?.planRevision, 5)
        XCTAssertEqual(r.first?.buffer, PlanRecoveryBuffer(from: 15, to: 20))
        XCTAssertEqual(r.first?.replaced.first?.toTitle, "Other party")
        XCTAssertEqual(r.first?.removedTitles, [nil])
    }

    func testStringsExistInAllLocales() throws {
        for k in ["recovery.since", "recovery.markSeen", "recovery.onWeb", "recovery.receipts", "recovery.revisions", "recovery.receiptLine", "recovery.buffer", "recovery.removed", "recovery.field.venue_name"] {
            XCTAssertNotEqual(L(k), k, k)
        }
    }
}
