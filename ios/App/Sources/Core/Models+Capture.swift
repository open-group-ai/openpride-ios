import Foundation

// Capture contract v1 (OP-EVO-2026-12-07-01): save an event from a public link.
// Shapes mirror `apps/api/src/lib/capture.ts` (`captureView`) and `apps/api/src/routes/captures.ts`.
// The server is the source of truth: it normalises the link, strips tracking, refuses private links,
// matches canonical events and reads only permitted structured data. The app never invents a field.

enum CaptureState: String, Decodable, Hashable, Sendable {
    case matched, draft, manual, confirmed, unknown

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = CaptureState(rawValue: raw) ?? .unknown
    }
}

/// Private, editable draft read from the page's public event data. `nil` means unknown.
struct CaptureDraft: Decodable, Hashable, Sendable {
    var title: String?
    var startsAt: String?
    var endsAt: String?
    var timezone: String?
    var venue: String?
    var address: String?
    var city: String?
    var isFree: Bool?
    var price: String?
    var currency: String?
    var availability: String?
    var accessibility: String?
    var cancelled: Bool?
    var notes: String?

    static let empty = CaptureDraft()
}

/// Where a draft field came from: `jsonld` / `og` (the page), `canonical` (an OpenPride event) or `member`.
struct CaptureEvidence: Decodable, Hashable, Sendable {
    let field: String
    let source: String
    let value: String?
}

/// Public facts of the matched OpenPride event (`eventFacts` on the server).
struct CaptureEventFacts: Decodable, Hashable, Sendable {
    let id: String
    let slug: String
    let title: String
    let startsAt: String?
    let endsAt: String?
    let timezone: String?
    let venueName: String?
    let city: String?
    let isFree: Bool?
    let costMin: FlexibleNumber?
    let currency: String?
    let status: String?
    let cancelReason: String?
    let sourceUrl: String?
    let sourceKind: String?
    let ticketUrl: String?
    let lastVerifiedAt: String?

    var isCancelled: Bool { status == "cancelled" }
}

struct CaptureReceipt: Decodable, Hashable, Sendable {
    let planId: String
    let itemId: String?
    let kind: String?
    let confirmedAt: String?
    let contractVersion: Int?
}

struct Capture: Decodable, Hashable, Sendable, Identifiable {
    let id: String
    let contractVersion: Int?
    let url: String
    let host: String?
    var state: CaptureState
    let revision: Int
    let draft: CaptureDraft?
    let missing: [String]?
    let evidence: [CaptureEvidence]?
    var event: CaptureEventFacts?
    var receipt: CaptureReceipt?
    let expiresAt: String?
    let createdAt: String?
    let updatedAt: String?

    var fields: CaptureDraft { draft ?? .empty }
    var isEditable: Bool { state == .draft || state == .manual || state == .unknown }

    /// The same capture after the server confirmed it (or replayed an earlier confirmation).
    func confirmed(_ receipt: CaptureReceipt) -> Capture {
        var c = self
        c.state = .confirmed
        c.receipt = receipt
        return c
    }
}

/// `POST /api/v1/captures/check`: guest-safe preview. Nothing is stored and nothing is fetched.
struct CaptureCheck: Decodable, Hashable, Sendable {
    let contractVersion: Int?
    let url: String
    let host: String
    let removed: [String]
    let event: CaptureEventFacts?
    let match: String?
}

struct CaptureCreateResponse: Decodable { let capture: Capture; let removed: [String]?; let resumed: Bool? }
struct CaptureResponse: Decodable { let capture: Capture }
struct CapturesResponse: Decodable { let captures: [Capture] }
struct CaptureConfirmResponse: Decodable { let receipt: CaptureReceipt; let replayed: Bool? }
/// 409 bodies: `stale` carries the current capture, `already_confirmed` the stored receipt.
struct CaptureConflictBody: Decodable { let error: String?; let capture: Capture?; let receipt: CaptureReceipt? }

// MARK: Request bodies

struct CaptureCheckBody: Encodable { let url: String }
struct CaptureCreateBody: Encodable { let url: String; let surface: String }

/// PATCH body. Like the web client, start, time zone and venue are always sent (null clears them);
/// the title is sent only when non-empty because the server requires a non-empty title when present.
struct CapturePatch: Encodable, Equatable {
    var revision: Int
    var title: String?
    var startsAt: String?
    var timezone: String?
    var venue: String?
    var notes: String

    enum CodingKeys: String, CodingKey { case revision, title, startsAt = "starts_at", timezone, venue, notes }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(revision, forKey: .revision)
        try c.encodeIfPresent(title, forKey: .title)
        try c.encode(startsAt, forKey: .startsAt)
        try c.encode(timezone, forKey: .timezone)
        try c.encode(venue, forKey: .venue)
        try c.encode(notes, forKey: .notes)
    }
}

/// Exactly one of `planId` / `newPlanTitle` (nil keys are omitted).
struct CaptureConfirmBody: Encodable, Equatable {
    let revision: Int
    let idempotencyKey: String
    let planId: String?
    let newPlanTitle: String?
}

// MARK: Flow

/// Which plan a confirmed capture goes into.
enum CapturePlanTarget: Hashable, Sendable {
    case new
    case existing(String)
}

/// The one next action the screen offers for the current state.
enum CaptureNextAction: Equatable, Sendable {
    /// Nothing checked yet: paste or share a link.
    case enterLink
    /// Guest with a preview: sign in to save.
    case signInToSave
    /// Member with a preview: create the private capture (reads the source).
    case createCapture
    /// Verified OpenPride event: choose a plan and add it.
    case addMatchedToPlan
    /// Draft read from the page: review, complete and add to a plan.
    case completeDraft
    /// The page could not be read: fill in title and date, then add to a plan.
    case fillManually
    /// Saved: show the receipt and a link to the plan.
    case viewReceipt
}

/// Where a draft field's current value came from, shown next to the field.
enum CaptureFieldOrigin: Equatable, Sendable {
    case page, member, unknown
}

enum CaptureFlow {
    static func nextAction(check: CaptureCheck?, capture: Capture?, signedIn: Bool) -> CaptureNextAction {
        if let capture {
            switch capture.state {
            case .confirmed: return capture.receipt == nil ? .completeDraft : .viewReceipt
            case .matched: return .addMatchedToPlan
            case .draft: return .completeDraft
            case .manual, .unknown: return .fillManually
            }
        }
        guard check != nil else { return .enterLink }
        return signedIn ? .createCapture : .signInToSave
    }

    /// Unknown stays unknown: a field is "from the page" only when the server recorded page evidence for it.
    static func origin(of field: String, in capture: Capture) -> CaptureFieldOrigin {
        let evidence = (capture.evidence ?? []).filter { $0.field == field }
        // Saving sends unknown fields as null, which the server records as a member edit: still unknown.
        guard value(of: field, in: capture.fields) != nil else { return .unknown }
        if evidence.contains(where: { $0.source == "member" }) { return .member }
        if evidence.contains(where: { $0.source == "jsonld" || $0.source == "og" }), value(of: field, in: capture.fields) != nil { return .page }
        return value(of: field, in: capture.fields) == nil ? .unknown : .member
    }

    static func value(of field: String, in d: CaptureDraft) -> String? {
        let v: String?
        switch field {
        case "title": v = d.title
        case "starts_at": v = d.startsAt
        case "ends_at": v = d.endsAt
        case "timezone": v = d.timezone
        case "venue": v = d.venue
        case "address": v = d.address
        case "city": v = d.city
        case "price": v = d.price
        case "availability": v = d.availability
        case "accessibility": v = d.accessibility
        case "notes": v = d.notes
        default: v = nil
        }
        return v?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }

    static let missingOrder = ["title", "starts_at", "timezone", "venue", "price", "availability", "accessibility"]

    /// Server-reported missing fields in a stable reading order.
    static func missing(_ capture: Capture) -> [String] {
        let m = Set(capture.missing ?? [])
        return missingOrder.filter(m.contains)
    }

    /// Fields the server read from the page's public data (for the "read from the page" line).
    static func fromPage(_ capture: Capture) -> [String] {
        var seen: [String] = []
        for e in capture.evidence ?? [] where (e.source == "jsonld" || e.source == "og") && !seen.contains(e.field) { seen.append(e.field) }
        return seen
    }

    /// A matched capture is confirmed as an event item; drafts need a title on the server first.
    static func canConfirm(_ capture: Capture, hasUnsavedEdits: Bool) -> Bool {
        switch capture.state {
        case .confirmed: return false
        case .matched: return capture.event?.status == "published"
        case .unknown: return false
        case .draft, .manual: return capture.fields.cancelled != true && !hasUnsavedEdits && value(of: "title", in: capture.fields) != nil
        }
    }

    /// The first public https link in a shared payload (`url`, then `text`, then `title`), trimmed of
    /// trailing punctuation. The server re-validates and normalises it.
    static func sharedLink(_ values: [String?]) -> String? { ShareCapture.link(from: values) }

    /// Resume tokens are opaque link tokens (`[A-Za-z0-9_-]{20,64}`, see `isLinkToken` on the server).
    static func isResumeToken(_ s: String) -> Bool {
        (20...64).contains(s.count) && s.unicodeScalars.allSatisfy { ($0.isASCII && CharacterSet.alphanumerics.contains($0)) || $0 == "-" || $0 == "_" }
    }

    // MARK: Draft times (wall clock + IANA zone, as the web form sends them)

    private static func wallClockFormatter(_ tz: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = tz
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return f
    }

    /// Reads a draft start (`2027-06-20T16:00`, with or without offset, or a bare date) as an instant.
    static func date(fromDraft s: String?, timezone: String?) -> Date? {
        guard let s = s?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if s.range(of: #"(Z|[+-]\d{2}:?\d{2})$"#, options: .regularExpression) != nil { return OPJSON.date(s) }
        let tz = timezone.flatMap(TimeZone.init(identifier:)) ?? .current
        if s.count >= 16 { return wallClockFormatter(tz).date(from: String(s.prefix(16))) }
        let f = wallClockFormatter(tz); f.dateFormat = "yyyy-MM-dd"
        return f.date(from: String(s.prefix(10)))
    }

    /// Wall-clock string in the given zone, the format the PATCH endpoint accepts.
    static func draftString(from date: Date, timezone: String?) -> String {
        wallClockFormatter(timezone.flatMap(TimeZone.init(identifier:)) ?? .current).string(from: date)
    }
}


/// `POST /captures/:id/handoff`: a resume link (`<publicUrl>/capture/r/<token>`) and when it stops working.
struct CaptureHandoff: Decodable, Equatable, Sendable {
    let token: String
    let url: String
    let expiresAt: String

    var link: URL? { URL(string: url) }
    var expiry: Date? { OPJSON.date(expiresAt) }
    func isExpired(now: Date = Date()) -> Bool { expiry.map { $0 <= now } ?? false }
}
