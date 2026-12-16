import Foundation

// Response shapes of the OpenPride API (`openpride/apps/api/src/routes/*.ts`).
// Rows are snake_case and decoded with `.convertFromSnakeCase`. Optional wherever the
// API may omit or null a column, so a partial projection never fails the whole screen.

struct APIErrorBody: Decodable { let error: String }
struct OKResponse: Decodable { let ok: Bool? }

// MARK: Account

struct ProfileVisibility: Codable, Hashable, Sendable {
    var chosenName: String?
    var pronouns: String?
    var bio: String?
    var interests: String?
    var languages: String?
    var city: String?

    static let fields = ["chosen_name", "pronouns", "bio", "interests", "languages", "city"]
    static let levels = ["public", "members", "private"]

    func level(_ field: String) -> String {
        switch field {
        case "chosen_name": return chosenName ?? "members"
        case "pronouns": return pronouns ?? "members"
        case "bio": return bio ?? "members"
        case "interests": return interests ?? "members"
        case "languages": return languages ?? "members"
        case "city": return city ?? "members"
        default: return "members"
        }
    }
}

struct OrgMembership: Codable, Hashable, Sendable, Identifiable {
    let id: String
    let slug: String?
    let name: String
    let kind: String?
    let verification: String?
    let role: String?
}

struct User: Codable, Hashable, Sendable, Identifiable {
    let id: String
    let email: String?
    let displayName: String
    let chosenName: String?
    let pronouns: String?
    let bio: String?
    let interests: [String]?
    let languages: [String]?
    let city: String?
    let avatarUrl: String?
    let locale: String?
    let visibility: ProfileVisibility?
    let roles: [String]?
    let accountType: String?
    let plan: String?
    let createdAt: String?
    let organizations: [OrgMembership]?
    let unreadNotifications: Int?
    let onboarding: Onboarding?
}

struct AuthResponse: Decodable {
    let user: User?
    let csrf: String?
}
struct UserResponse: Decodable { let user: User? }

struct SessionInfo: Decodable, Identifiable, Hashable {
    let id: String
    let userAgent: String?
    let createdAt: String?
    let lastSeenAt: String?
    let current: Bool?
}
struct SessionsResponse: Decodable { let sessions: [SessionInfo] }

// MARK: Events

struct Event: Codable, Hashable, Sendable, Identifiable {
    let id: String
    let slug: String
    let title: String
    let summary: String?
    let category: String?
    let startsAt: String?
    let endsAt: String?
    let timezone: String?
    let venueName: String?
    let city: String?
    let country: String?
    let status: String?
    let visibility: String?
    let accessibility: [String]?
    let ageSuitability: String?
    let isFree: Bool?
    let priceStatus: String?
    let costMin: FlexibleNumber?
    let costMax: FlexibleNumber?
    let currency: String?
    let alcoholFree: Bool?
    let familyFriendly: Bool?
    let languages: [String]?
    let capacity: Int?
    let ticketUrl: String?
    let sourceUrl: String?
    let sourceKind: String?
    let imageUrl: String?
    let imageAlt: String?
    let isDemo: Bool?
    let cancelReason: String?
    let orgName: String?
    let orgSlug: String?
    let orgVerification: String?
    let goingCount: Int?
    // Detail-only
    let description: String?
    let addressPrivate: String?
    let hasPrivateAddress: Bool?
    // Member lists
    let rsvp: String?
    // Volunteering and listing provenance (detail)
    let volunteerShiftCap: Int?
    let staleUnlisted: Bool?
    let alsoListedBy: [EventListingSource]?
    /// "Before you go" practical details (detail only; absent when switched off).
    let practical: PracticalSummary?
    /// Ways to attend (detail only): `unknown | in_person | online | hybrid`, the host's options and withdrawn modes.
    let format: String?
    let attendanceOptions: LossyArray<AttendOption>?
    let withdrawnOptions: LossyArray<WithdrawnOption>?

    var gapMinutes: Int?
    var directionsAvailable: Bool?
    var leg: OutingLeg?
    var metro: OutingMetro?
    var forecast: OutingForecast?

    var publicStop: Bool {
        directionsAvailable == true && format != "online" && isDemo != true &&
            status == "published" && hasPrivateAddress != true && addressPrivate == nil
    }

    func distance(after previous: Event?) -> Int? {
        guard publicStop, previous?.publicStop == true,
              let km = leg?.straightLineKm, (0...20016).contains(km) else { return nil }
        return km
    }

    var startDate: Date? { OPJSON.date(startsAt) }
    var endDate: Date? { OPJSON.date(endsAt) }
    var isExternal: Bool { (sourceKind ?? "organizer") != "organizer" }
    var isCancelled: Bool { status == "cancelled" }
}

/// Another source that lists the same event (`also_listed_by`).
struct EventListingSource: Codable, Hashable, Sendable {
    let name: String
    let url: String?
    let lastSeenAt: String?
}

struct SeriesOccurrence: Decodable, Identifiable {
    let id: String
    let slug: String
    let startsAt: String
    let timezone: String?
    let allDay: Bool?
    let priceStatus: String?
}

struct EventSeries: Decodable {
    let publicId: String
    let title: String
    let nearestEligible: SeriesOccurrence?
    let otherDates: [SeriesOccurrence]

    var dates: [SeriesOccurrence] {
        guard let nearestEligible else { return otherDates }
        return [nearestEligible] + otherDates.filter { $0.id != nearestEligible.id }
    }
}

struct EventViewer: Decodable, Hashable {
    let followingSeries: Bool?
    let rsvp: String?
    let isOrganizer: Bool?
    let saved: Bool?
}

struct VolunteerRole: Decodable, Hashable, Identifiable {
    let id: String
    let title: String
    let description: String?
    let shiftStart: String?
    let shiftEnd: String?
    let slots: Int?
    let filled: Int?
    let mine: Bool?
}

/// POST /api/v1/volunteer-roles/:id/signup → `{"signedUp": bool}`.
struct VolunteerSignupResponse: Decodable { let signedUp: Bool }

struct EventsResponse: Decodable { let events: [Event] }
struct EventDetailResponse: Decodable {
    let series: EventSeries?
    let event: Event
    let viewer: EventViewer?
    let waitlist: Int?
    let volunteerRoles: [VolunteerRole]?
}
struct RSVPResponse: Decodable { let status: String }
struct SavedFlag: Decodable { let saved: Bool }
struct FollowFlag: Decodable { let following: Bool }

struct CityCount: Decodable, Hashable, Identifiable {
    let city: String
    let country: String?
    let events: Int?
    var id: String { "\(city)-\(country ?? "")" }
}
struct CitiesResponse: Decodable { let cities: [CityCount]; let hubs: [CityHubSummary]? }

// MARK: Organizations & resources

struct Organization: Codable, Hashable, Sendable, Identifiable {
    let id: String
    let slug: String?
    let name: String
    let kind: String?
    let description: String?
    let website: String?
    let city: String?
    let country: String?
    let logoUrl: String?
    let queerOwned: Bool?
    let verification: String?
    let isDemo: Bool?
    let followers: Int?
    let contactPublic: String?
}
struct OrganizationsResponse: Decodable { let organizations: [Organization] }
struct OrgViewer: Decodable, Hashable { let role: String?; let following: Bool? }
struct OrganizationDetailResponse: Decodable {
    let organization: Organization
    let events: [Event]?
    let groups: [CommunityGroup]?
    let viewer: OrgViewer?
}

struct Resource: Codable, Hashable, Sendable, Identifiable {
    let id: String
    let slug: String?
    let name: String
    let provider: String?
    let category: String?
    let description: String?
    let url: String?
    let geography: String?
    let languages: [String]?
    let eligibility: String?
    let contact: String?
    let sourceUrl: String?
    let lastVerifiedAt: String?
    let isDemo: Bool?
}
struct ResourcesResponse: Decodable { let resources: [Resource] }

// MARK: Community

struct CommunityGroup: Codable, Hashable, Sendable, Identifiable {
    let id: String
    let slug: String?
    let name: String
    let description: String?
    let visibility: String?
    let city: String?
    let topic: String?
    let isDemo: Bool?
    let members: Int?
    let role: String?
}
struct GroupsResponse: Decodable { let groups: [CommunityGroup]; let mine: [CommunityGroup]? }

struct Membership: Decodable, Hashable { let role: String?; let status: String? }
struct PendingMember: Decodable, Hashable { let userId: String; let displayName: String?; let status: String? }
struct GroupDetailResponse: Decodable {
    let group: CommunityGroup
    let membership: Membership?
    let canRead: Bool?
    let posts: [Post]
    let pending: [PendingMember]?
}
struct JoinResponse: Decodable { let status: String }

struct PollCount: Codable, Hashable, Sendable { let i: Int; let n: Int }
struct GroupRef: Codable, Hashable, Sendable { let id: String; let slug: String?; let name: String }

struct Post: Codable, Hashable, Sendable, Identifiable {
    let id: String
    let kind: String?
    let body: String
    let pollOptions: [String]?
    let imageUrl: String?
    let altText: String?
    let createdAt: String?
    let groupId: String?
    let eventId: String?
    let isDemo: Bool?
    let authorId: String?
    let authorName: String?
    let authorType: String?
    var reactions: Int?
    var reacted: Bool?
    var comments: Int?
    var pollCounts: [PollCount]?
    var myVote: Int?
    let group: GroupRef?

    func votes(for option: Int) -> Int { pollCounts?.first(where: { $0.i == option })?.n ?? 0 }
    var totalVotes: Int { pollCounts?.reduce(0) { $0 + $1.n } ?? 0 }
}
struct FeedResponse: Decodable { let posts: [Post] }
struct ReactResponse: Decodable { let reacted: Bool }
struct CreatedResponse: Decodable { let id: String? }

struct Comment: Decodable, Hashable, Identifiable {
    let id: String
    let body: String
    let createdAt: String?
    let authorId: String?
    let authorName: String?
    let authorType: String?
}
struct CommentsResponse: Decodable { let comments: [Comment] }

// MARK: News

struct NewsItem: Codable, Hashable, Sendable, Identifiable {
    let id: String
    let url: String?
    let title: String
    let publishedAt: String?
    let language: String?
    let region: String?
    let topics: [String]?
    let kind: String?
    let excerpt: String?
    let summary: String?
    let summaryTranslations: JSONValue?
    let status: String?
    let sourceName: String?
    let sourceHomepage: String?
    let sourceOwner: String?
    let corrections: Int?

    /// AI summary in the reader's language when the newsroom pipeline produced one.
    func localizedSummary(locale: String) -> String? {
        if let t = summaryTranslations?[locale]?.stringValue, !t.isEmpty { return t }
        if let short = locale.split(separator: "-").first, let t = summaryTranslations?[String(short)]?.stringValue, !t.isEmpty { return t }
        return summary
    }
}
struct NewsCorrection: Decodable, Hashable { let note: String; let kind: String?; let createdAt: String? }
struct RelatedNews: Decodable, Hashable, Identifiable { let id: String; let title: String; let sourceName: String?; let publishedAt: String? }
struct NewsResponse: Decodable { let news: [NewsItem] }
struct NewsDetailResponse: Decodable {
    let news: NewsItem
    let corrections: [NewsCorrection]?
    let related: [RelatedNews]?
}

// MARK: Member

struct PlanSummary: Decodable, Hashable, Identifiable { let id: String; let title: String; let startsOn: String?; let items: Int? }
struct AppNotification: Decodable, Hashable, Identifiable {
    let id: String
    let kind: String
    let payload: JSONValue?
    let readAt: String?
    let createdAt: String?

    private enum CodingKeys: String, CodingKey { case id, kind, payload, readAt, createdAt }

    /// The API sends `id` as a number (a serial column); it is kept as a string here. A numeric id used to fail
    /// the whole list, so Notifications showed an error as soon as the member had any notification.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let n = try? c.decode(Int.self, forKey: .id) { id = String(n) } else { id = try c.decode(String.self, forKey: .id) }
        kind = try c.decode(String.self, forKey: .kind)
        payload = try c.decodeIfPresent(JSONValue.self, forKey: .payload)
        readAt = try c.decodeIfPresent(String.self, forKey: .readAt)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
    }
}
struct GroupActivity: Decodable, Hashable, Identifiable {
    let id: String
    let body: String
    let kind: String?
    let createdAt: String?
    let groupName: String?
    let groupSlug: String?
    let author: String?
}
struct HomeResponse: Decodable {
    let city: String?
    let going: [Event]
    let saved: [Event]
    let plans: [PlanSummary]
    let followedOrgEvents: [Event]
    let groupsActivity: [GroupActivity]
    let notifications: [AppNotification]
    /// Picks explained by explicit follows (absent from older API versions).
    let forYou: [ForYouEvent]?
}
struct PlanMember: Decodable, Hashable { let planId: String?; let status: String?; let displayName: String? }
struct Plan: Decodable, Hashable, Identifiable {
    let id: String
    let title: String
    let notes: String?
    let startsOn: String?
    let eventIds: [String]?
    let createdAt: String?
    let owner: Bool?
    let byAssistant: Bool?
    let events: [Event]?
    let members: [PlanMember]?
}
struct PlansResponse: Decodable { let plans: [Plan] }

/// Pending invitation to join an organisation's team (GET /api/v1/me/org-invites).
struct OrgInvite: Decodable, Hashable, Identifiable {
    let id: String
    let role: String
    let createdAt: String?
    let expiresAt: String?
    let orgId: String?
    let orgName: String
    let orgSlug: String?
    let invitedBy: String?
}
extension OrgInvite {
    /// `admin` | `editor` | `volunteer_lead`.
    static func roleLabel(_ role: String) -> String { Lk("org.role", role) }
}
struct OrgInvitesResponse: Decodable { let invites: [OrgInvite] }
struct OrgInviteActionResponse: Decodable { let ok: Bool?; let orgId: String? }

/// One blocked or muted person. The same person can appear once per kind.
struct BlockEntry: Decodable, Hashable, Identifiable {
    let id: String
    let kind: String
    let displayName: String?
    /// Unique per row (a person can be both blocked and muted).
    var rowId: String { "\(kind)-\(id)" }
}
struct BlocksResponse: Decodable { let blocks: [BlockEntry] }
struct NotificationsResponse: Decodable {
    let notifications: [AppNotification]
    let plans: [HistoryPlan]?
}
struct SavedResponse: Decodable {
    let events: [Event]
    let organizations: [Organization]
    let news: [NewsItem]
    let resources: [Resource]
}
struct CalendarResponse: Decodable { let events: [Event] }
struct ReportResponse: Decodable { let id: String?; let received: Bool? }

// MARK: Concierge

struct ConciergeStep: Codable, Hashable, Sendable { let label: String; let ok: Bool }

/// One consequential action proposed by the concierge. Executed only after explicit confirmation.
struct ProposedAction: Codable, Hashable, Sendable {
    let type: String
    let label: String
    let eventId: String?
    let title: String?
    let notes: String?
    let eventIds: [String]?
    let startsOn: String?
    let uncertain: [String]?

    /// Drafts go to the organiser form on the web; the API never executes them silently.
    var isExecutable: Bool { ["save_event", "rsvp_event", "create_plan"].contains(type) }
}

struct ConciergeResponse: Decodable {
    let intent: JSONValue?
    let resolved: JSONValue?
    let runId: String?
    let reply: String
    let ai: Bool
    let events: [Event]
    let resources: [Resource]
    let news: [NewsItem]
    let proposedActions: [ProposedAction]
    let missing: [String]
    let steps: [ConciergeStep]?
    let signedIn: Bool?
    /// Verified workflow matching the request (started only when the member taps it).
    let suggestedWorkflow: String?
    /// Input for the suggested workflow, e.g. `{url, when?}` for `save_link`. Kept as loose JSON so an
    /// unexpected shape never breaks the reply.
    let suggestedInput: JSONValue?

    /// The link to open in "Save an event from a link" when the concierge suggests `save_link`.
    var suggestedCaptureURL: String? {
        guard suggestedWorkflow == "save_link", let raw = suggestedInput?["url"]?.stringValue else { return nil }
        return CaptureFlow.sharedLink([raw])
    }
}

struct ReceiptResult: Decodable, Hashable {
    let action: String
    let ok: Bool
    let detail: JSONValue?

    var savedPlanID: String? {
        guard ok, action == "create_plan", let id = detail?["planId"]?.stringValue,
              UUID(uuidString: id) != nil else { return nil }
        return id
    }
}
struct ConciergeReceipt: Decodable, Hashable {
    let executedAt: String
    let results: [ReceiptResult]
}

struct FollowedSeries: Decodable, Identifiable {
    struct Next: Decodable {
        let slug: String
        let startsAt: String
        let timezone: String?
        let allDay: Bool?
    }
    let publicId: String
    var id: String { publicId }
    let title: String
    var muted: Bool
    let alerts: String
    let next: Next?
}

struct SeriesFollowsPage: Decodable {
    let follows: [FollowedSeries]
    let nextCursor: String?
}

struct SeriesDatesPage: Decodable {
    let dates: [SeriesOccurrence]
    let nextCursor: String?
}

struct OutingLeg: Codable, Hashable, Sendable { let straightLineKm: Int? }
struct OutingMetro: Codable, Hashable, Sendable { let station: String? }
struct OutingForecast: Codable, Hashable, Sendable {
    let temperature: Int?
    let precipitation: Int?
}
