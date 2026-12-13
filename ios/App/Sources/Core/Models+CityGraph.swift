import Foundation

// OP-EVO-2026-12-05-01 response shapes: City Graph, Pride Passport, shared plans and
// Concierge workflows (`apps/api/src/routes/{cities,passport,plans,workflows}.ts`).
// Free-form JSON (findings, receipts, accessibility evidence) stays `JSONValue`.

extension JSONValue {
    /// Object field by its API name. `.convertFromSnakeCase` also rewrites dictionary keys, so
    /// `step_free` may arrive as `stepFree`: try both spellings.
    func field(_ key: String) -> JSONValue? {
        guard case .object(let o) = self else { return nil }
        if let v = o[key] { return v }
        let parts = key.split(separator: "_")
        guard parts.count > 1 else { return nil }
        let camel = String(parts[0]) + parts.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
        return o[camel]
    }
    var objectValue: [String: JSONValue]? { if case .object(let o) = self { return o }; return nil }
    var arrayValue: [JSONValue]? { if case .array(let a) = self { return a }; return nil }
    var boolValue: Bool? { if case .bool(let b) = self { return b }; return nil }
    var doubleValue: Double? { if case .number(let n) = self { return n }; return nil }
    var isNull: Bool { if case .null = self { return true }; return false }
}

// MARK: Trust & provenance

/// Where a public record came from and how fresh it is. Never a member reputation score.
struct Provenance: Codable, Hashable, Sendable {
    let sourceProvider: String?
    let sourceId: String?
    let canonicalUrl: String?
    let attribution: String?
    let license: String?
    let trustStatus: String?
    let verifiedAt: String?
    let lastCheckedAt: String?
    let nextReviewAt: String?
    let freshness: String?

    static let trustLevels = ["source_verified", "org_claimed", "community_reported", "unverified"]
}

/// One evidence-backed accessibility attribute (`{value, evidence, checkedAt}`), keyed by feature.
struct AccessibilityFact: Hashable, Identifiable {
    let feature: String
    let value: Bool
    let evidence: String?
    let checkedAt: String?
    var id: String { feature }

    /// Parses a place `accessibility` object. Facts without a boolean value are dropped.
    static func parse(_ v: JSONValue?) -> [AccessibilityFact] {
        guard let o = v?.objectValue else { return [] }
        return o.compactMap { k, v in
            guard let b = v.field("value")?.boolValue else { return nil }
            return AccessibilityFact(feature: k, value: b, evidence: v.field("evidence")?.stringValue,
                                     checkedAt: (v.field("checked_at") ?? v.field("checkedAt"))?.stringValue)
        }.sorted { $0.feature < $1.feature }
    }
    /// `step_free` and `stepFree` both map to `stepfree` for the label lookup.
    var normalizedFeature: String { feature.replacingOccurrences(of: "_", with: "").lowercased() }
}

// MARK: Cities

struct CityHubSummary: Decodable, Hashable, Identifiable, Sendable {
    let id: String
    let slug: String
    let name: String
    let country: String?
    let timezone: String?
    let locale: String?
    let currency: String?
    let lat: Double?
    let lng: Double?
    let launchStatus: String?
    let isDemo: Bool?
    let places: Int?
    let upcomingEvents: Int?
}

struct CityInfo: Decodable, Hashable, Sendable {
    let id: String
    let slug: String
    let name: String
    let aliases: [String]?
    let country: String?
    let timezone: String?
    let locale: String?
    let currency: String?
    let lat: Double?
    let lng: Double?
    let launchStatus: String?
    let isDemo: Bool?
}

struct Neighborhood: Decodable, Hashable, Identifiable, Sendable {
    let id: String
    let slug: String?
    let name: String
    let lat: Double?
    let lng: Double?
}

struct Place: Decodable, Hashable, Identifiable, Sendable {
    let id: String
    let slug: String
    let name: String
    let kind: String?
    let description: String?
    let neighborhood: String?
    let neighborhoodSlug: String?
    let address: String?
    let lat: Double?
    let lng: Double?
    let website: String?
    let languages: [String]?
    let accessibility: JSONValue?
    let queerOwned: Bool?
    let status: String?
    let isDemo: Bool?
    let updatedAt: String?
    let provenance: Provenance?
    // Detail-only
    let cityId: String?
    let citySlug: String?
    let cityName: String?
    let timezone: String?
    let currency: String?

    var accessibilityFacts: [AccessibilityFact] { AccessibilityFact.parse(accessibility) }
}

/// Organization / resource row on a city hub: the legacy shape plus `provenance`.
struct HubOrganization: Decodable, Hashable, Identifiable, Sendable {
    let id: String
    let slug: String?
    let name: String
    let kind: String?
    let description: String?
    let city: String?
    let verification: String?
    let queerOwned: Bool?
    let isDemo: Bool?
    let provenance: Provenance?
}

struct HubResource: Decodable, Hashable, Identifiable, Sendable {
    let id: String
    let slug: String?
    let name: String
    let provider: String?
    let category: String?
    let description: String?
    let url: String?
    let geography: String?
    let languages: [String]?
    let lastVerifiedAt: String?
    let isDemo: Bool?
    let provenance: Provenance?
}

struct CityQuality: Decodable, Hashable, Sendable {
    let score: Int?
    let completeness: Double?
    let freshness: Double?
    let sourceConfidence: Double?
    let listings: Int?
    let minimumListings: Int?
    let meetsMinimumDensity: Bool?
    let basis: String?
}

struct CityFreshness: Decodable, Hashable, Sendable {
    let fresh: Int?
    let aging: Int?
    let stale: Int?
    let unknown: Int?
    let lastCheckedAt: String?
    let oldestCheckedAt: String?
}

struct CityCounts: Decodable, Hashable, Sendable {
    let events: Int?
    let places: Int?
    let organizations: Int?
    let resources: Int?
}

struct CityHubResponse: Decodable, Sendable {
    let city: CityInfo
    let neighborhoods: [Neighborhood]?
    let thisWeek: [Event]
    let free: [Event]
    let places: [Place]
    let organizations: [HubOrganization]
    let resources: [HubResource]
    let news: [NewsItem]?
    let counts: CityCounts?
    let freshness: CityFreshness?
    let quality: CityQuality?
    let notes: [String: String]?
}

struct MapPoint: Decodable, Hashable, Identifiable, Sendable {
    let kind: String          // event | place
    let id: String
    let slug: String
    let name: String
    let category: String?
    let startsAt: String?
    let lat: Double
    let lng: Double
    let isDemo: Bool?
}
struct CityMapResponse: Decodable, Sendable { let points: [MapPoint] }

struct GraphNeighbour: Decodable, Hashable, Identifiable, Sendable {
    let rel: String
    let direction: String?
    let kind: String
    let id: String
    let slug: String?
    let name: String
}

struct PlaceDetailResponse: Decodable, Sendable {
    let place: Place
    let neighbours: [GraphNeighbour]?
    let events: [Event]?
    let notes: [String: String]?
}

struct CorrectionBody: Encodable { let entityKind: String; let entityId: String; let kind: String; let body: String }
struct CorrectionResponse: Decodable { let id: String; let status: String? }

// MARK: Pride Passport

struct PassportSettings: Codable, Hashable, Sendable {
    var enabled: Bool
    var paused: Bool
    var retentionDays: Int?
    var updatedAt: String?
}

struct PassportEntry: Decodable, Hashable, Identifiable, Sendable {
    let id: String
    let kind: String
    let refKind: String?
    let refId: String?
    let title: String
    let body: String?
    let occurredOn: String?
    /// Always `self_reported` for entries made in OpenPride; never a provider-verified check-in.
    let attestation: String?
    var shared: Bool?
    let sharedAt: String?
    let createdAt: String?

    var isSelfReportedCheckIn: Bool { kind == "checkin_self" }
    static let kinds = ["saved", "experience", "note", "checkin_self", "milestone"]
}

struct PassportResponse: Decodable, Sendable { let settings: PassportSettings; let entries: [PassportEntry] }
struct PassportEntryResponse: Decodable, Sendable { let entry: PassportEntry }
struct PassportSettingsResponse: Decodable, Sendable { let settings: PassportSettings }
/// `GET /api/v1/passport/shared/:token`: exactly one entry, no member identity. `ref` is only
/// resolved for public things (event, place, organization, news); plans and groups stay hidden.
struct SharedPassportEntry: Decodable, Hashable, Sendable {
    struct Ref: Decodable, Hashable, Sendable { let kind: String; let id: String; let slug: String?; let name: String }
    let kind: String
    let refKind: String?
    let title: String
    let body: String?
    let occurredOn: String?
    let attestation: String?
    let sharedAt: String?
    let ref: Ref?

    var isSelfReported: Bool { attestation == "self_reported" }
    /// In-app destination for the public reference, when there is one.
    var refRoute: Route? {
        guard let r = ref else { return nil }
        let key = r.slug?.nilIfEmpty ?? r.id
        switch r.kind {
        case "event": return .event(key)
        case "place": return .place(key)
        case "organization": return .organization(key)
        case "city": return r.slug.map { .city($0) }
        case "news": return .news(r.id)
        default: return nil
        }
    }
}
struct SharedPassportResponse: Decodable, Sendable { let entry: SharedPassportEntry }
struct ShareLinkResponse: Decodable, Sendable { let token: String; let url: String }
struct DeleteAllResponse: Decodable, Sendable { let ok: Bool?; let deleted: Int? }

struct PassportEntryBody: Encodable {
    let kind: String
    let title: String
    let body: String
    let occurredOn: String?
    let refKind: String?
    let refId: String?
}
/// `retentionDays: null` keeps entries until deleted, so it is always encoded.
struct PassportSettingsBody: Encodable {
    let enabled: Bool?
    let paused: Bool?
    let retentionDays: Int?
    let sendRetention: Bool
    enum K: String, CodingKey { case enabled, paused, retentionDays }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: K.self)
        try c.encodeIfPresent(enabled, forKey: .enabled)
        try c.encodeIfPresent(paused, forKey: .paused)
        if sendRetention { try c.encode(retentionDays, forKey: .retentionDays) }
    }
}

// MARK: Shared plans

struct PlanInfo: Decodable, Hashable, Sendable {
    let id: String
    let title: String
    let notes: String?
    let startsOn: String?
    let endsOn: String?
    let cityId: String?
    let byAssistant: Bool?
    let timezone: String?
    let revision: Int?
}

struct PlanItem: Decodable, Hashable, Identifiable, Sendable {
    let id: String
    let kind: String            // event | place | note
    let refId: String?
    let note: String?
    let startsAt: String?
    let endsAt: String?
    let addedByMe: Bool?
    let title: String?
    let slug: String?
    let eventStartsAt: String?
    let eventEndsAt: String?
    let venueName: String?
    let city: String?
    let isFree: Bool?
    let costMin: FlexibleNumber?
    let currency: String?
    let ticketUrl: String?
    let sourceUrl: String?
    let eventStatus: String?
    let placeAddress: String?
    let placeKind: String?
    let placeAccessibility: JSONValue?
    let timezone: String?
    let lastVerifiedAt: String?
    let continuity: PlanItemContinuity?
    var score: Int?
    var up: Int?
    var down: Int?
    var myVote: Int?

    var start: Date? { OPJSON.date(startsAt ?? eventStartsAt) }
    var end: Date? { OPJSON.date(endsAt ?? eventEndsAt) }
    var displayTitle: String { title?.nilIfEmpty ?? note?.nilIfEmpty ?? "—" }
    var location: String? { [venueName ?? placeAddress, city].compactMap { $0?.nilIfEmpty }.joined(separator: ", ").nilIfEmpty }
}

/// A participant as the viewer may see them. Hidden fields arrive as null.
struct PlanParticipant: Decodable, Hashable, Identifiable, Sendable {
    let isSelf: Bool?
    let participant: Int
    let displayName: String?
    let accountType: String?
    let status: String?
    let showProfile: Bool?
    let showAttendance: Bool?
    let isOwner: Bool?
    var id: Int { participant }
    enum CodingKeys: String, CodingKey {
        case isSelf = "self", participant, displayName, accountType, status, showProfile, showAttendance, isOwner
    }
}

struct PlanMemberPrefs: Decodable, Hashable, Sendable { var showProfile: Bool?; var showAttendance: Bool?; let status: String? }

struct PlanInvite: Decodable, Hashable, Identifiable, Sendable {
    let id: String
    let expiresAt: String?
    let revokedAt: String?
    let maxUses: Int?
    let uses: Int?
    let createdAt: String?
    let state: String?          // ok | expired | revoked | exhausted
}

struct PlanDetailResponse: Decodable, Sendable {
    let alerts: Bool?
    let plan: PlanInfo
    let role: String            // owner | member | invited
    let me: PlanMemberPrefs?
    let items: [PlanItem]
    let members: [PlanParticipant]
    let invites: [PlanInvite]?
    let checkedAt: String?
}

/// Continuity state from the plan API (ok, changed, cancelled, stale, past, unavailable).
struct PlanItemContinuity: Decodable, Hashable, Sendable {
    let state: String?
    let conflictsWith: [String]?
    let changes: [PlanFieldChange]?
}

struct PlanInvitesResponse: Decodable { let invites: [PlanInvite] }
struct InviteCreated: Decodable, Hashable, Sendable { let id: String; let token: String; let url: String; let expiresAt: String?; let maxUses: Int? }
struct InvitePreviewPlan: Decodable, Hashable, Sendable { let title: String; let startsOn: String? }
struct InvitePreview: Decodable, Hashable, Sendable { let state: String; let plan: InvitePreviewPlan?; let expiresAt: String? }
struct PlanJoinResponse: Decodable, Sendable { let planId: String; let joined: Bool? }
struct PlanVoteResponse: Decodable, Sendable { let score: Int; let up: Int; let down: Int; let myVote: Int? }
struct PlanMeResponse: Decodable, Sendable { let me: PlanMemberPrefs? }

// MARK: Change recovery (OP-EVO-2026-12-08-01 §2.3): source diff since last viewed, confirmed receipts.
struct PlanFieldChange: Decodable, Hashable, Sendable { let field: String; let before: JSONValue?; let after: JSONValue? }
struct PlanSourceChange: Decodable, Hashable, Identifiable, Sendable {
    let itemId: String
    let title: String?
    let status: String?
    let fromRevision: Int
    let toRevision: Int
    let changedAt: String?
    let changes: [PlanFieldChange]
    let sourceUrl: String?
    var id: String { itemId }
}
struct PlanChangesResponse: Decodable, Sendable { let changes: [PlanSourceChange] }
struct PlanRecoveryBuffer: Decodable, Hashable, Sendable { let from: Int; let to: Int }
struct PlanRecoveryReplaced: Decodable, Hashable, Sendable { let itemId: String; let fromTitle: String?; let toTitle: String }
struct PlanRecoveryReceipt: Decodable, Hashable, Identifiable, Sendable {
    let recoveryId: String
    let planRevision: Int
    let previousRevision: Int
    let confirmedAt: String
    let buffer: PlanRecoveryBuffer?
    let replaced: [PlanRecoveryReplaced]
    let removedTitles: [String?]
    var id: String { recoveryId }
}
struct PlanRecoveryReceiptsResponse: Decodable, Sendable { let receipts: [PlanRecoveryReceipt] }
struct PlanChangesSeenBody: Encodable { let itemIds: [String] }
struct PlanChangesSeenResponse: Decodable, Sendable { let marked: Int }

struct PlanVoteBody: Encodable { let value: Int }
struct PlanInviteBody: Encodable { let expiresInHours: Int; let maxUses: Int }
struct PlanItemBody: Encodable { let kind: String; let refId: String?; let note: String }
struct PlanPrefsBody: Encodable { let showProfile: Bool?; let showAttendance: Bool? }

// MARK: Concierge workflows

enum WorkflowName: String, CaseIterable, Identifiable, Sendable {
    case planWeekend = "plan_weekend"
    case planWithFriends = "plan_with_friends"
    case exploreCity = "explore_city"
    case organizeEvent = "organize_event"
    case findResource = "find_resource"
    case creatorCampaign = "creator_campaign"
    var id: String { rawValue }
    var systemImage: String {
        switch self {
        case .planWeekend: "calendar.badge.clock"
        case .planWithFriends: "person.2.wave.2"
        case .exploreCity: "building.2.crop.circle"
        case .organizeEvent: "doc.text.magnifyingglass"
        case .findResource: "heart.text.square"
        case .creatorCampaign: "megaphone"
        }
    }
}

struct WorkflowStep: Decodable, Hashable, Identifiable, Sendable {
    let seq: Int
    let phase: String?
    let tool: String
    let state: String
    let requiresConfirmation: Bool?
    let error: JSONValue?
    let attempts: Int?
    var id: Int { seq }
}

struct WorkflowProposal: Decodable, Hashable, Identifiable, Sendable {
    let seq: Int
    let tool: String
    let label: String?
    let scope: String?
    let provider: String?
    let requiresConfirmation: Bool?
    var id: Int { seq }
}

struct WorkflowOutput: Decodable, Hashable, Sendable {
    let reply: String?
    let outcome: String?
    let missing: [String]?
    let findings: JSONValue?
    let proposals: [WorkflowProposal]?
}

struct ReceiptVerification: Decodable, Hashable, Sendable { let ok: Bool?; let evidence: JSONValue? }
struct ReceiptAction: Decodable, Hashable, Identifiable, Sendable {
    let seq: Int
    let tool: String
    let state: String
    let at: String?
    let provider: String?
    let attempts: Int?
    let error: JSONValue?
    let result: JSONValue?
    let verification: ReceiptVerification?
    var id: Int { seq }
}
struct ReceiptAuthorization: Decodable, Hashable, Sendable { let method: String?; let confirmedAt: String? }
struct WorkflowReceipt: Decodable, Hashable, Sendable {
    let final: String?
    let workflow: String?
    let generatedAt: String?
    let actions: [ReceiptAction]
    let authorization: ReceiptAuthorization?
}

struct WorkflowRun: Decodable, Hashable, Identifiable, Sendable {
    let id: String
    let workflow: String
    let state: String
    let status: String?
    let input: JSONValue?
    let output: WorkflowOutput?
    let receipt: WorkflowReceipt?
    let error: JSONValue?
    let attempts: Int?
    let maxAttempts: Int?
    let confirmedAt: String?
    /// Digest of the proposals awaiting confirmation; sent back on confirm (OP-EVO-2026-12-06-02 B3).
    let confirmDigest: String?
    let createdAt: String?
    let updatedAt: String?
    let steps: [WorkflowStep]?

    static let states = ["planning", "awaiting_confirmation", "executing", "verifying", "completed", "failed", "cancelled"]
    var awaitingConfirmation: Bool { state == "awaiting_confirmation" }
    var isFinished: Bool { ["completed", "failed", "cancelled"].contains(state) }
    /// Mirrors the server rule: a confirmed run that failed can be resumed while attempts remain.
    var canResume: Bool { confirmedAt != nil && state == "failed" && (attempts ?? 0) < (maxAttempts ?? 3) }
}

struct WorkflowRunResponse: Decodable, Sendable {
    let run: WorkflowRun
    let replayed: Bool?
    /// Secrets shown exactly once (invite links), keyed by step seq. Never stored by the app.
    let returnedOnce: JSONValue?
}
struct WorkflowRunsResponse: Decodable, Sendable { let runs: [WorkflowRun] }
struct WorkflowCancelResponse: Decodable, Sendable { let ok: Bool?; let state: String? }

struct ToolInfo: Decodable, Hashable, Identifiable, Sendable {
    let name: String
    let description: String?
    let provider: String?
    let write: Bool?
    let requiresConfirmation: Bool?
    let capability: String?
    let capabilityStatus: String?
    var id: String { name }
    var isAvailable: Bool { ["internal", "available"].contains(capabilityStatus ?? "internal") }
}
struct ToolsResponse: Decodable, Sendable { let tools: [ToolInfo] }

struct WorkflowStartBody: Encodable {
    let input: [String: JSONValue]
    let locale: String
    let idempotencyKey: String
}
/// `digest` binds the confirmation to exactly the proposals shown (server `confirm_digest`); the server refuses a
/// changed or expired offer. Omitted (nil) only for runs that carry no digest.
struct WorkflowConfirmBody: Encodable { let steps: [Int]?; let digest: String? }
