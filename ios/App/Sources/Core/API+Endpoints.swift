import Foundation

// Typed calls, one per web API route used by the app. Paths mirror `apps/api/src/routes`.

struct EventFilters: Equatable, Sendable {
    var q = ""
    var city = ""
    var category = ""
    var free = false
    var family = false
    var alcoholFree = false
    var accessible = false

    var query: [String: String?] {
        ["q": q.trimmingCharacters(in: .whitespaces), "city": city.trimmingCharacters(in: .whitespaces), "category": category,
         "free": free ? "true" : nil, "family": family ? "true" : nil, "alcoholFree": alcoholFree ? "true" : nil,
         "accessible": accessible ? "true" : nil]
    }
    var activeCount: Int { [free, family, alcoholFree, accessible].filter { $0 }.count + (category.isEmpty ? 0 : 1) + (city.isEmpty ? 0 : 1) }
}

struct SignupBody: Encodable { let email: String; let password: String; let displayName: String; let acceptTerms: Bool }
struct AppleChallenge: Decodable, Sendable {
    let ticket: String
    let nonce: String
    let clientId: String
    func matches(_ bundle: String?) -> Bool {
        clientId == bundle && !ticket.isEmpty && !nonce.isEmpty && !clientId.isEmpty
    }
}
struct AppleAssertion: Encodable { let ticket: String; let idToken: String }
struct LoginBody: Encodable { let email: String; let password: String }
struct RSVPBody: Encodable { let status: String }
struct ReportBody: Encodable { let targetKind: String; let targetId: String; let reason: String; let details: String }
struct PostBody: Encodable { let body: String; let groupId: String; let kind: String; let pollOptions: [String]? }
struct TextBody: Encodable { let body: String }
struct VoteBody: Encodable { let option: Int }
struct BlockBody: Encodable { let kind: String }
struct DeleteBody: Encodable { let confirm: String }
struct ConciergeBody: Encodable { let message: String; let runId: String?; let locale: String?; let city: String?; var tz: String? = nil }
struct ConfirmBody: Encodable { let actions: [Int] }
/// `{}` signs up; `{"leave":true}` leaves (nil is omitted from the body).
struct VolunteerSignupBody: Encodable { let leave: Bool? }
struct InviteActionBody: Encodable { let action: String }

/// PATCH /api/v1/me. Only non-nil fields are sent; an empty string clears a text field.
struct ProfilePatch: Encodable {
    var displayName: String?
    var chosenName: String?
    var pronouns: String?
    var bio: String?
    var city: String?
    var interests: [String]?
    var languages: [String]?
    var visibility: [String: String]?
}

extension APIClient {
    // Auth
    func appleChallenge() async throws -> AppleChallenge {
        try await send(.post, "/api/v1/auth/identity/apple/native/options", body: [String:String]())
    }
    func appleLogin(ticket: String, token: String) async throws -> AuthResponse {
        try await send(.post, "/api/v1/auth/identity/apple/native", body: AppleAssertion(ticket: ticket, idToken: token))
    }
    func signup(email: String, password: String, displayName: String) async throws -> AuthResponse {
        try await send(.post, "/api/v1/auth/signup", body: SignupBody(email: email, password: password, displayName: displayName, acceptTerms: true))
    }
    func login(email: String, password: String) async throws -> AuthResponse {
        try await send(.post, "/api/v1/auth/login", body: LoginBody(email: email, password: password))
    }
    func logout() async throws { try await sendIgnoringBody(.post, "/api/v1/auth/logout") }
    func me() async throws -> AuthResponse { try await send(.get, "/api/v1/me") }
    func updateProfile(_ patch: ProfilePatch) async throws -> UserResponse { try await send(.patch, "/api/v1/me", body: patch) }
    func sessions() async throws -> [SessionInfo] { try await send(.get, "/api/v1/me/sessions", as: SessionsResponse.self).sessions }
    func revokeSession(_ id: String) async throws { try await sendIgnoringBody(.delete, "/api/v1/me/sessions/\(id)") }
    func deleteAccount() async throws { try await sendIgnoringBody(.post, "/api/v1/me/delete", body: DeleteBody(confirm: "DELETE")) }

    // Discovery
    func events(_ f: EventFilters, limit: Int = 40) async throws -> [Event] {
        var q = f.query; q["limit"] = String(limit)
        return try await send(.get, "/api/v1/events", query: q, as: EventsResponse.self).events
    }
    func event(_ ref: String) async throws -> EventDetailResponse { try await send(.get, "/api/v1/events/\(ref)") }
    func cities() async throws -> [CityCount] { try await send(.get, "/api/v1/cities", as: CitiesResponse.self).cities }
    func rsvp(eventId: String, going: Bool, idempotencyKey: String) async throws -> RSVPResponse {
        try await send(.post, "/api/v1/events/\(eventId)/rsvp", body: RSVPBody(status: going ? "going" : "cancelled"), idempotencyKey: idempotencyKey)
    }
    func setSaved(kind: String, id: String, saved: Bool) async throws -> Bool {
        try await send(saved ? .put : .delete, "/api/v1/me/saved/\(kind)/\(id)", as: SavedFlag.self).saved
    }
    /// Signs up for (or leaves) a volunteer shift. Errors carry `overlap`, `shift_cap`, `closed`, `full`, `not_found` or `email_unverified`.
    func volunteerSignup(roleId: String, leave: Bool) async throws -> Bool {
        try await send(.post, "/api/v1/volunteer-roles/\(roleId)/signup", body: VolunteerSignupBody(leave: leave ? true : nil), as: VolunteerSignupResponse.self).signedUp
    }
    func calendarURL(eventId: String) -> URL { environment.baseURL.appendingPathComponent("api/v1/events/\(eventId)/calendar.ics") }
    func organizations(q: String = "") async throws -> [Organization] {
        try await send(.get, "/api/v1/organizations", query: ["q": q], as: OrganizationsResponse.self).organizations
    }
    func organization(_ slug: String) async throws -> OrganizationDetailResponse { try await send(.get, "/api/v1/organizations/\(slug)") }
    func followedSeries(cursor: String?) async throws -> SeriesFollowsPage {
        try await send(.get, "/api/v1/me/series-follows", query: ["cursor": cursor])
    }
    func setSeriesMuted(_ id: String, muted: Bool) async throws -> Bool {
        struct Result: Decodable { let muted: Bool }
        return try await send(.patch, "/api/v1/me/series-follows/\(id)", body: ["muted": muted], as: Result.self).muted
    }
    func seriesDates(_ id: String, cursor: String?) async throws -> SeriesDatesPage {
        try await send(.get, "/api/v1/series/\(id)/dates", query: ["cursor": cursor])
    }
    func setSeriesFollow(publicId: String, following: Bool) async throws -> Bool {
        try await send(following ? .put : .delete, "/api/v1/me/series-follows/\(publicId)", as: FollowFlag.self).following
    }
    func setFollow(orgId: String, following: Bool) async throws -> Bool {
        try await send(following ? .put : .delete, "/api/v1/me/follows/organization/\(orgId)", as: FollowFlag.self).following
    }
    func resources(q: String = "", category: String = "") async throws -> [Resource] {
        try await send(.get, "/api/v1/resources", query: ["q": q, "category": category], as: ResourcesResponse.self).resources
    }

    // Community
    func feed() async throws -> [Post] { try await send(.get, "/api/v1/feed", as: FeedResponse.self).posts }
    func groups(q: String = "") async throws -> GroupsResponse { try await send(.get, "/api/v1/groups", query: ["q": q]) }
    func group(_ slug: String) async throws -> GroupDetailResponse { try await send(.get, "/api/v1/groups/\(slug)") }
    func joinGroup(_ id: String) async throws -> String { try await send(.post, "/api/v1/groups/\(id)/join", as: JoinResponse.self).status }
    func leaveGroup(_ id: String) async throws { try await sendIgnoringBody(.post, "/api/v1/groups/\(id)/leave") }
    func createPost(groupId: String, body: String, pollOptions: [String]?) async throws {
        _ = try await send(.post, "/api/v1/posts", body: PostBody(body: body, groupId: groupId, kind: pollOptions == nil ? "post" : "poll", pollOptions: pollOptions), as: CreatedResponse.self)
    }
    func comments(postId: String) async throws -> [Comment] { try await send(.get, "/api/v1/posts/\(postId)/comments", as: CommentsResponse.self).comments }
    func addComment(postId: String, body: String) async throws { _ = try await send(.post, "/api/v1/posts/\(postId)/comments", body: TextBody(body: body), as: CreatedResponse.self) }
    func react(postId: String) async throws -> Bool { try await send(.post, "/api/v1/posts/\(postId)/react", as: ReactResponse.self).reacted }
    func vote(postId: String, option: Int) async throws { try await sendIgnoringBody(.post, "/api/v1/posts/\(postId)/vote", body: VoteBody(option: option)) }
    func block(userId: String) async throws { try await sendIgnoringBody(.put, "/api/v1/me/blocks/\(userId)", body: BlockBody(kind: "block")) }
    func blocks() async throws -> [BlockEntry] { try await send(.get, "/api/v1/me/blocks", as: BlocksResponse.self).blocks }
    /// Removes only the given kind (`block` or `mute`) for that person.
    func removeBlock(userId: String, kind: String) async throws {
        let req = try makeRequest(.delete, "/api/v1/me/blocks/\(userId)", query: ["kind": kind])
        let (data, http) = try await rawData(req)
        try Self.check(http, data)
    }
    func report(kind: String, id: String, reason: String, details: String) async throws {
        _ = try await send(.post, "/api/v1/reports", body: ReportBody(targetKind: kind, targetId: id, reason: reason, details: details), as: ReportResponse.self)
    }

    // News
    func news(topic: String = "") async throws -> [NewsItem] { try await send(.get, "/api/v1/news", query: ["topic": topic], as: NewsResponse.self).news }
    func newsItem(_ id: String) async throws -> NewsDetailResponse { try await send(.get, "/api/v1/news/\(id)") }

    // Member
    func home() async throws -> HomeResponse { try await send(.get, "/api/v1/me/home") }
    func saved() async throws -> SavedResponse { try await send(.get, "/api/v1/me/saved") }
    func calendar() async throws -> [Event] { try await send(.get, "/api/v1/me/calendar", as: CalendarResponse.self).events }
    func plans() async throws -> [Plan] { try await send(.get, "/api/v1/me/plans", as: PlansResponse.self).plans }
    func history(_ filters: HistoryFilter) async throws -> NotificationsResponse {
        try await send(.get, "/api/v1/me/notifications", query: filters.query)
    }
    func orgInvites() async throws -> [OrgInvite] { try await send(.get, "/api/v1/me/org-invites", as: OrgInvitesResponse.self).invites }
    func respondToOrgInvite(_ id: String, accept: Bool) async throws -> OrgInviteActionResponse {
        try await send(.post, "/api/v1/me/org-invites/\(id)", body: InviteActionBody(action: accept ? "accept" : "decline"))
    }
    func markNotificationsRead() async throws { try await sendIgnoringBody(.post, "/api/v1/me/notifications/read") }
    /// GDPR export as raw JSON bytes (kept in memory / a temp file that is deleted on sign-out).
    func exportData() async throws -> Data {
        let req = try makeRequest(.get, "/api/v1/me/export")
        let (data, http) = try await rawData(req)
        try Self.check(http, data)
        return data
    }

    // Concierge
    func concierge(message: String, runId: String?, locale: String?, city: String?) async throws -> ConciergeResponse {
        try await send(.post, "/api/v1/concierge", body: ConciergeBody(message: message, runId: runId, locale: locale, city: city, tz: TimeZone.current.identifier))
    }
    func cancelConcierge(runId: String) async throws {
        struct Response: Decodable { let ok: Bool }
        let result: Response = try await send(.post, "/api/v1/concierge/\(runId)/cancel")
        guard result.ok else { throw APIError.conflict("nothing_to_confirm") }
    }
    func confirmConcierge(runId: String, actions: [Int]) async throws -> ConciergeReceipt {
        try await send(.post, "/api/v1/concierge/\(runId)/confirm", body: ConfirmBody(actions: actions))
    }
}
