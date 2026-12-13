import Foundation

// MARK: "Before you go" practical details (GET /api/v1/events/:slug → `event.practical`)
//
// Read-only. The app never asks for, stores or sends a member's own needs; it only shows what the
// event source confirmed. Decoding is tolerant: an unknown field is skipped, an unknown status is
// shown as "unknown", and a malformed block decodes as empty (the section is then hidden) instead
// of failing the whole event.

enum PracticalFieldKind: String, CaseIterable, Codable, Hashable, Sendable {
    case stepFree = "step_free"
    case accessibleToilet = "accessible_toilet"
    case seating
    case quietSpace = "quiet_space"
    case captions
    case signLanguage = "sign_language"

    var labelKey: String { "practical.field.\(rawValue)" }
}

enum PracticalStatus: String, CaseIterable, Codable, Hashable, Sendable {
    case confirmed, partial
    case notAvailable = "not_available"
    case venueOnly = "venue_only"
    case stale, conflicting, unknown

    /// Unknown or missing values are treated as "unknown" (never as confirmed).
    init(raw: String?) { self = raw.flatMap(PracticalStatus.init(rawValue:)) ?? .unknown }

    var labelKey: String { "practical.status.\(rawValue)" }
    /// Known either way for this event: confirmed, partly, or confirmed as not available (as on the web).
    var isSettled: Bool { self == .confirmed || self == .partial || self == .notAvailable }
    /// Decorative icon only; the status text always carries the meaning.
    var systemImage: String {
        switch self {
        case .confirmed: "checkmark.circle.fill"
        case .notAvailable: "xmark.circle.fill"
        case .partial: "minus.circle.fill"
        case .stale, .conflicting: "exclamationmark.triangle.fill"
        case .venueOnly, .unknown: "questionmark.circle"
        }
    }
}

/// The venue's general statement, shown apart from event-specific evidence.
struct PracticalVenue: Codable, Hashable, Sendable {
    let value: Bool?
    let evidence: String?
    let checkedAt: String?

    init(value: Bool?, evidence: String?, checkedAt: String?) {
        self.value = value; self.evidence = evidence; self.checkedAt = checkedAt
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        value = try? c.decodeIfPresent(Bool.self, forKey: .value)
        evidence = (try? c.decodeIfPresent(String.self, forKey: .evidence))?.nilIfBlank
        checkedAt = (try? c.decodeIfPresent(String.self, forKey: .checkedAt))?.nilIfBlank
    }
}

struct PracticalFieldSummary: Codable, Hashable, Sendable, Identifiable {
    let field: PracticalFieldKind
    let status: PracticalStatus
    let value: String?
    let note: String?
    let sourceLabel: String?
    let sourceUrl: String?
    let observedAt: String?
    let venue: PracticalVenue?

    var id: String { field.rawValue }

    init(field: PracticalFieldKind, status: PracticalStatus, value: String? = nil, note: String? = nil,
         sourceLabel: String? = nil, sourceUrl: String? = nil, observedAt: String? = nil, venue: PracticalVenue? = nil) {
        self.field = field; self.status = status; self.value = value; self.note = note
        self.sourceLabel = sourceLabel; self.sourceUrl = sourceUrl; self.observedAt = observedAt; self.venue = venue
    }

    private enum CodingKeys: String, CodingKey { case field, status, value, note, sourceLabel, sourceUrl, observedAt, venue }
    private struct UnknownField: Error {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let raw = try? c.decode(String.self, forKey: .field), let kind = PracticalFieldKind(rawValue: raw) else {
            throw UnknownField()
        }
        field = kind
        status = PracticalStatus(raw: try? c.decodeIfPresent(String.self, forKey: .status))
        value = try? c.decodeIfPresent(String.self, forKey: .value)
        note = (try? c.decodeIfPresent(String.self, forKey: .note))?.nilIfBlank
        sourceLabel = (try? c.decodeIfPresent(String.self, forKey: .sourceLabel))?.nilIfBlank
        sourceUrl = (try? c.decodeIfPresent(String.self, forKey: .sourceUrl))?.nilIfBlank
        observedAt = (try? c.decodeIfPresent(String.self, forKey: .observedAt))?.nilIfBlank
        venue = try? c.decodeIfPresent(PracticalVenue.self, forKey: .venue)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(field.rawValue, forKey: .field)
        try c.encode(status.rawValue, forKey: .status)
        try c.encodeIfPresent(value, forKey: .value)
        try c.encodeIfPresent(note, forKey: .note)
        try c.encodeIfPresent(sourceLabel, forKey: .sourceLabel)
        try c.encodeIfPresent(sourceUrl, forKey: .sourceUrl)
        try c.encodeIfPresent(observedAt, forKey: .observedAt)
        try c.encodeIfPresent(venue, forKey: .venue)
    }

    /// Source links open only when they are absolute https URLs.
    var sourceLink: URL? { Practical.httpsURL(sourceUrl) }
    /// "Source, checked <date>" only when both are known (as on the web).
    var hasSourceLine: Bool { sourceLabel != nil && Practical.date(observedAt) != nil }
    /// The venue's general claim is shown whenever this event has not confirmed the field.
    var showsVenueClaim: Bool { venue != nil && status != .confirmed }
}

struct PracticalNextAction: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Hashable, Sendable { case source, organizer, support }
    let kind: Kind
    let url: String

    var labelKey: String {
        switch kind {
        case .source: "practical.askSource"
        case .organizer: "practical.askOrganizer"
        case .support: "practical.askSupport"
        }
    }

    /// `source` must be an absolute https link; `organizer` / `support` are site paths resolved
    /// against the public site. Anything else yields no link.
    func resolvedURL(site: URL = Practical.site) -> URL? {
        switch kind {
        case .source:
            return Practical.httpsURL(url)
        case .organizer, .support:
            guard url.hasPrefix("/"), !url.hasPrefix("//"), !url.contains("\\") else { return nil }
            guard let u = URL(string: url, relativeTo: site)?.absoluteURL, u.scheme == "https", u.host == site.host else { return nil }
            return u
        }
    }
}

struct PracticalSummary: Codable, Hashable, Sendable {
    let fields: [PracticalFieldSummary]
    let nextAction: PracticalNextAction?

    init(fields: [PracticalFieldSummary], nextAction: PracticalNextAction?) {
        self.fields = fields; self.nextAction = nextAction
    }

    private enum CodingKeys: String, CodingKey { case fields, nextAction }
    private struct Lossy: Decodable {
        let value: PracticalFieldSummary?
        init(from decoder: Decoder) throws { value = try? PracticalFieldSummary(from: decoder) }
    }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else {
            fields = []; nextAction = nil; return
        }
        let all = (try? c.decodeIfPresent([Lossy].self, forKey: .fields))?.compactMap(\.value) ?? []
        // One row per field, in the server's order.
        var seen = Set<PracticalFieldKind>()
        fields = all.filter { seen.insert($0.field).inserted }
        nextAction = try? c.decodeIfPresent(PracticalNextAction.self, forKey: .nextAction)
    }

    /// Fields still uncertain for this event (anything other than confirmed / partly / not available),
    /// the same count the web uses to show "Some details are not confirmed".
    var uncertainCount: Int { fields.filter { !$0.status.isSettled }.count }
    var isEmpty: Bool { fields.isEmpty }
}

enum Practical {
    /// organizer / support paths resolve against the public site.
    static let site = URL(string: "https://openpride.run")!

    static func httpsURL(_ s: String?) -> URL? {
        guard let s, let u = URL(string: s), u.scheme?.lowercased() == "https", let host = u.host, !host.isEmpty else { return nil }
        return u
    }

    /// `YYYY-MM-DD` (venue `checkedAt`) or a full ISO timestamp (`observedAt`).
    static func date(_ s: String?) -> Date? {
        guard let s else { return nil }
        if s.count == 10, let d = dayFormatter.date(from: s) { return d }
        return OPJSON.date(s)
    }

    /// Medium date (as the web's `fmtDate`). Plain days are formatted in UTC so they never shift.
    static func formatted(_ s: String?, locale: Locale = .current) -> String? {
        guard let s, let d = date(s) else { return nil }
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale)
        if s.count == 10 { style.timeZone = TimeZone(identifier: "UTC")! }
        return d.formatted(style)
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}

private extension String {
    var nilIfBlank: String? { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self }
}
