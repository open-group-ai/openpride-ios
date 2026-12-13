import Foundation

struct HistoryFilter: Equatable {
    static let categories = ["all", "plans", "events", "community", "safety"]
    var category = "all"
    var planId = ""
    var unread = false
    var query: [String: String?] {
        ["category": category, "planId": category == "plans" && !planId.isEmpty ? planId : nil,
         "unread": unread ? "1" : nil]
    }
}

struct HistoryPlan: Decodable, Identifiable {
    let id, title: String
}

struct PlanAlternative: Decodable, Identifiable {
    let id, title, startsAt, slug: String
    let venueName, city: String?
    let why: [String]
}

struct PlanSwap: Encodable {
    struct Choice: Encodable { let itemId, eventId: String }
    let replacements: [Choice]
}

struct SwapConfirmation: Encodable {
    let digest: String
    let expectedRevision: Int
    let idempotencyKey: String
}

struct SwapPreview: Decodable {
    struct Change: Decodable {
        let itemId, fromEventId, toEventId, toTitle, toStartsAt: String
        let toVenueName, toCity, sourceUrl: String?
    }
    struct Proposal: Decodable {
        let planId: String
        let baseRevision: Int
        let buffer: [String: Int]?
        let replacements: [Change]
        let removals: [Removal]
        let conflictsAfter: [[String]]
        struct Removal: Decodable { let itemId: String }
    }
    let id, digest: String
    let proposal: Proposal
    // One retry key per displayed preview. Never reconstruct it on a confirm tap.
    var confirmation: SwapConfirmation {
        SwapConfirmation(digest: digest, expectedRevision: proposal.baseRevision, idempotencyKey: "ios-" + id)
    }
    func matches(plan: String, revision: Int, item: String, from: String, to: String) -> Bool {
        guard proposal.planId == plan, proposal.baseRevision == revision, proposal.buffer == nil,
              proposal.removals.isEmpty, proposal.replacements.count == 1,
              let r = proposal.replacements.first else { return false }
        return r.itemId == item && r.fromEventId == from && r.toEventId == to && from != to
    }
}

struct QuietPreferences: Decodable {
    let quietStart, quietEnd, digest: String?
    let reminders, eventChanges: Bool?
    func patch(start: String?, end: String?) -> [String: JSONValue] {
        ["notificationPrefs": .object([
            "quietStart": start.map(JSONValue.string) ?? .null,
            "quietEnd": end.map(JSONValue.string) ?? .null,
            "digest": .string(digest ?? "off"), "reminders": .bool(reminders ?? false),
            "eventChanges": .bool(eventChanges ?? true)
        ])]
    }
}
