import Foundation

// Member activation (web f898640): optional onboarding, topic follows, "For you" and poster/PDF intake.

/// `users.onboarding` (jsonb). Only what the member chose explicitly; every field is optional and tolerant.
struct Onboarding: Codable, Hashable, Sendable {
    let done: Bool?
    let skipped: Bool?
    let role: String?
    let accessibility: [String]?

    init(done: Bool? = nil, skipped: Bool? = nil, role: String? = nil, accessibility: [String]? = nil) {
        self.done = done; self.skipped = skipped; self.role = role; self.accessibility = accessibility
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        done = try? c.decodeIfPresent(Bool.self, forKey: .done)
        skipped = try? c.decodeIfPresent(Bool.self, forKey: .skipped)
        role = try? c.decodeIfPresent(String.self, forKey: .role)
        accessibility = try? c.decodeIfPresent([String].self, forKey: .accessibility)
    }
}

/// Vocabularies shared with the web (`packages/shared/src/schemas.ts`).
enum Activation {
    static let categories = ["pride", "party", "culture", "arts", "sports", "community", "workshop",
                             "volunteering", "family", "wellbeing", "education", "activism"]
    static let accessibilityNeeds = ["step_free", "accessible_toilet", "sign_language", "quiet_space", "seating", "captions"]
    static let roles = ["member", "organizer", "organization", "creator", "visitor"]
}

/// PUT /api/v1/me/onboarding. `{"skipped":true}` or the chosen preferences (nil fields are omitted).
struct OnboardingBody: Encodable, Equatable {
    var skipped: Bool?
    var citySlug: String?
    var locale: String?
    var categories: [String]?
    var accessibility: [String]?
    var role: String?

    static let skip = OnboardingBody(skipped: true)
    static func choices(citySlug: String?, locale: String, categories: [String], accessibility: [String], role: String?) -> OnboardingBody {
        OnboardingBody(citySlug: citySlug?.nilIfEmpty, locale: locale, categories: categories, accessibility: accessibility, role: role?.nilIfEmpty)
    }
}

// MARK: Follows

struct FollowedCity: Decodable, Hashable, Identifiable { let slug: String; let name: String; var id: String { slug } }
struct FollowedOrganization: Decodable, Hashable, Identifiable { let id: String; let slug: String?; let name: String }
/// GET /api/v1/me/follows.
struct FollowsResponse: Decodable, Hashable {
    let cities: [FollowedCity]
    let categories: [String]
    let organizations: [FollowedOrganization]
    var isEmpty: Bool { cities.isEmpty && categories.isEmpty && organizations.isEmpty }
}

/// Topic follow kinds (`FOLLOW_TOPIC_KINDS`); organisations use their own route.
enum TopicKind: String { case city, category }

// MARK: For you

/// One "For you" pick: a public event plus why it was picked (`org` | `city` | `category` | `accessible`).
struct ForYouEvent: Decodable, Hashable, Identifiable {
    let event: Event
    let why: [String]
    var id: String { event.id }

    private enum CodingKeys: String, CodingKey { case why }
    init(event: Event, why: [String]) { self.event = event; self.why = why }
    init(from decoder: Decoder) throws {
        event = try Event(from: decoder)
        why = (try? decoder.container(keyedBy: CodingKeys.self).decodeIfPresent([String].self, forKey: .why)) ?? []
    }

    /// One line explaining the pick, built only from what the member chose to follow.
    var explanation: String {
        why.compactMap { w -> String? in
            switch w {
            case "org": return L("home.why.org")
            case "city": return Lf("home.why.city %@", event.city ?? "")
            case "category": return Lf("home.why.category %@", L10n.category(event.category))
            case "accessible": return L("home.why.accessible")
            default: return nil
            }
        }.joined(separator: " · ")
    }
}

// MARK: Poster / PDF intake

/// POST /api/v1/organize/extract with a file. The API strips metadata and stores nothing.
struct ExtractBody: Encodable {
    struct File: Encodable {
        let name: String
        let mime: String
        let dataBase64: String
        private enum CodingKeys: String, CodingKey { case name, mime, dataBase64 = "data_base64" }
    }
    let file: File
}

/// Draft fields the extraction agent may fill (never published from the app).
struct EventDraft: Decodable, Hashable {
    let title: String?
    let summary: String?
    let category: String?
    let startsAt: String?
    let endsAt: String?
    let timezone: String?
    let venueName: String?
    let city: String?
    let country: String?
    let isFree: Bool?
    let costMin: FlexibleNumber?
    let currency: String?
    let ticketUrl: String?
    let accessibility: [String]?
    let ageSuitability: String?
}

struct ExtractFileInfo: Decodable, Hashable {
    let kind: String
    let pages: Int?
    let metadataRemoved: Bool?
}

struct ExtractResponse: Decodable, Hashable {
    let draft: EventDraft
    /// Field names (snake_case, as the API sends them) the AI is unsure about.
    let uncertain: [String]
    let missing: [String]?
    /// Short verbatim quotes per filled field. The decoder camel-cases dictionary keys, so look up with `quote(for:)`.
    let evidence: [String: String]?
    let source: String?
    let file: ExtractFileInfo?

    /// Fields shown for review, in the order of the web editor (snake_case API names).
    static let fields = ["title", "summary", "category", "starts_at", "ends_at", "timezone", "venue_name", "city", "country",
                         "is_free", "cost_min", "currency", "ticket_url", "accessibility", "age_suitability"]

    static func camel(_ snake: String) -> String {
        let parts = snake.split(separator: "_")
        guard let first = parts.first else { return snake }
        return String(first) + parts.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
    }
    func quote(for field: String) -> String? { (evidence?[Self.camel(field)] ?? evidence?[field])?.nilIfEmpty }
    func isUncertain(_ field: String) -> Bool { uncertain.contains(field) || uncertain.contains(Self.camel(field)) }
    func isMissing(_ field: String) -> Bool { (missing ?? []).contains(field) || value(field) == nil }

    /// Display value for a field, or nil when the draft leaves it empty.
    func value(_ field: String) -> String? {
        let d = draft
        switch field {
        case "title": return d.title?.nilIfEmpty
        case "summary": return d.summary?.nilIfEmpty
        case "category": return d.category.map { L10n.category($0) }?.nilIfEmpty
        case "starts_at": return Self.dateValue(d.startsAt, tz: d.timezone)
        case "ends_at": return Self.dateValue(d.endsAt, tz: d.timezone)
        case "timezone": return d.timezone?.nilIfEmpty
        case "venue_name": return d.venueName?.nilIfEmpty
        case "city": return d.city?.nilIfEmpty
        case "country": return d.country?.nilIfEmpty
        case "is_free": return d.isFree.map { $0 ? L("intake.yes") : L("intake.no") }
        case "cost_min":
            guard let v = d.costMin?.value else { return nil }
            return v.formatted(.currency(code: d.currency?.nilIfEmpty ?? "EUR").precision(.fractionLength(0...2)))
        case "currency": return d.currency?.nilIfEmpty
        case "ticket_url": return d.ticketUrl?.nilIfEmpty
        case "accessibility":
            guard let a = d.accessibility, !a.isEmpty else { return nil }
            return a.map { Lk("access.need", $0) }.joined(separator: ", ")
        case "age_suitability": return d.ageSuitability?.nilIfEmpty
        default: return nil
        }
    }

    /// A time with an explicit offset is shown in the event's zone; a bare wall-clock time ("2027-06-12T18:00") is shown as read.
    static func dateValue(_ s: String?, tz: String?) -> String? {
        guard let s = s?.trimmingCharacters(in: .whitespaces).nilIfEmpty else { return nil }
        if s.range(of: #"(Z|[+-]\d{2}:?\d{2})$"#, options: .regularExpression) != nil, let d = OPJSON.date(s) {
            return L10n.dateTime(d, tz: tz)
        }
        return s.replacingOccurrences(of: "T", with: " ")
    }

    /// Plain-text copy of the draft for the clipboard (label: value, with the uncertain fields marked).
    var clipboardText: String {
        Self.fields.compactMap { f in
            guard let v = value(f) else { return nil }
            return "\(L("intake.field.\(f)")): \(v)" + (isUncertain(f) ? " (\(L("intake.check")))" : "")
        }.joined(separator: "\n")
    }
}
