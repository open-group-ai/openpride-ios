import Foundation

// MARK: Ways to attend (OP-EVO-2026-12-09-03 §3)
//
// GET /api/v1/events/:idOrSlug → `event.format`, `event.attendance_options`, `event.withdrawn_options`.
// OpenPride describes the host's options and links only to the host's public page: it never holds a seat or a
// room link. The member's choice (GET/PUT/DELETE /api/v1/me/event-options/:eventId) is private (owner-only) and
// lives in memory only: never persisted, logged or put in a link. Decoding is tolerant: an option with an unknown
// mode is skipped and a malformed list decodes as empty, so a bad block never fails the whole event.
// Mirrors the web `AttendOptions` component and Android `Attendance.kt`.

enum AttendMode: String, CaseIterable, Codable, Hashable, Sendable {
    case inPerson = "in_person"
    case online

    var labelKey: String { "attend.mode.\(rawValue)" }
    var chooseKey: String { "attend.choose.\(rawValue)" }
    var withdrawnKey: String { "attend.withdrawn.\(rawValue)" }
    /// Decorative: the mode is always written next to it.
    var systemImage: String { self == .online ? "globe" : "mappin.and.ellipse" }
}

enum EventFormat: String, CaseIterable, Hashable, Sendable {
    case unknown, inPerson = "in_person", online, hybrid

    init(raw: String?) { self = raw.flatMap(EventFormat.init(rawValue:)) ?? .unknown }
    var labelKey: String { "attend.format.\(rawValue)" }
}

enum AttendRegistration: String, CaseIterable, Codable, Hashable, Sendable {
    case required, optional, walkIn = "walk_in", unknown

    init(raw: String?) { self = raw.flatMap(AttendRegistration.init(rawValue:)) ?? .unknown }
    var labelKey: String { "attend.reg.\(rawValue)" }
}

enum AttendOptionStatus: String, CaseIterable, Codable, Hashable, Sendable {
    case scheduled, cancelled, full, closed

    /// Missing means scheduled; an unknown status is never shown as open: it reads as closed until the app learns it.
    init(raw: String?) {
        guard let raw else { self = .scheduled; return }
        self = AttendOptionStatus(rawValue: raw) ?? .closed
    }
    /// Scheduled needs no badge.
    var badgeKey: String? { self == .scheduled ? nil : "attend.status.\(rawValue)" }
}

enum AttendPriceStatus: String, CaseIterable, Codable, Hashable, Sendable {
    case free, paid, unknown

    init(raw: String?) { self = raw.flatMap(AttendPriceStatus.init(rawValue:)) ?? .unknown }
}

struct AttendOption: Codable, Hashable, Sendable, Identifiable {
    let mode: AttendMode
    let registration: AttendRegistration
    /// The host's public page: https only and never a meeting room link (LinkPolicy v1); nil otherwise.
    let actionUrl: String?
    let cutoffAt: String?
    let cutoffTz: String?
    let status: AttendOptionStatus
    let priceStatus: AttendPriceStatus
    let costMin: Double?
    let currency: String?
    let language: String?
    let accessibility: [String]
    let accessNote: String?
    let checkedAt: String?
    let revision: Int?
    let updatedAt: String?

    var id: String { mode.rawValue }

    init(mode: AttendMode, registration: AttendRegistration = .unknown, actionUrl: String? = nil, cutoffAt: String? = nil,
         cutoffTz: String? = nil, status: AttendOptionStatus = .scheduled, priceStatus: AttendPriceStatus = .unknown,
         costMin: Double? = nil, currency: String? = nil, language: String? = nil, accessibility: [String] = [],
         accessNote: String? = nil, checkedAt: String? = nil, revision: Int? = nil, updatedAt: String? = nil) {
        self.mode = mode; self.registration = registration; self.actionUrl = Self.hostPageOnly(actionUrl)
        self.cutoffAt = cutoffAt?.nilIfBlank; self.cutoffTz = cutoffTz?.nilIfBlank; self.status = status
        self.priceStatus = priceStatus; self.costMin = costMin; self.currency = currency?.nilIfBlank?.trimmingCharacters(in: .whitespaces).uppercased()
        self.language = language?.nilIfBlank?.trimmingCharacters(in: .whitespaces); self.accessibility = accessibility
        self.accessNote = accessNote?.nilIfBlank?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.checkedAt = checkedAt; self.revision = revision; self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case mode, registration, actionUrl, cutoffAt, cutoffTz, status, priceStatus, costMin, currency, language
        case accessibility, accessNote, checkedAt, revision, updatedAt
    }

    /// Throws only for a missing or unknown mode (the list then skips the option); every other field is tolerant.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let raw = (try? c.decodeIfPresent(String.self, forKey: .mode)) ?? nil, let mode = AttendMode(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(forKey: .mode, in: c, debugDescription: "unknown attendance mode")
        }
        func str(_ k: CodingKeys) -> String? { (try? c.decodeIfPresent(String.self, forKey: k)) ?? nil }
        self.init(
            mode: mode, registration: AttendRegistration(raw: str(.registration)), actionUrl: str(.actionUrl),
            cutoffAt: str(.cutoffAt), cutoffTz: str(.cutoffTz), status: AttendOptionStatus(raw: str(.status)),
            priceStatus: AttendPriceStatus(raw: str(.priceStatus)),
            costMin: ((try? c.decodeIfPresent(FlexibleNumber.self, forKey: .costMin)) ?? nil)?.value,
            currency: str(.currency), language: str(.language),
            accessibility: ((try? c.decodeIfPresent(LossyArray<String>.self, forKey: .accessibility)) ?? nil)?.items ?? [],
            accessNote: str(.accessNote), checkedAt: str(.checkedAt),
            revision: (try? c.decodeIfPresent(Int.self, forKey: .revision)) ?? nil, updatedAt: str(.updatedAt))
    }

    /// The host page to open, or nil: never for a cancelled option.
    var hostPage: URL? {
        guard status != .cancelled, let s = actionUrl else { return nil }
        return URL(string: s)
    }

    /// https public pages only: a meeting room, invitation, credential or unprovable conference link is dropped, never opened.
    static func hostPageOnly(_ url: String?) -> String? {
        guard let u = url?.trimmingCharacters(in: .whitespacesAndNewlines), !u.isEmpty,
              let parsed = URL(string: u), parsed.scheme?.lowercased() == "https", parsed.host?.isEmpty == false,
              LinkPolicy.isPublicLink(u) else { return nil }
        return u
    }
}

struct WithdrawnOption: Codable, Hashable, Sendable, Identifiable {
    let mode: AttendMode
    let withdrawnAt: String?
    var id: String { mode.rawValue }
}

/// One fact that changed since the member saved their choice. Values are the server's raw scalars (nil = not stated).
struct OptionChange: Codable, Hashable, Sendable {
    let field: String
    let from: String?
    let to: String?

    init(field: String, from: String?, to: String?) { self.field = field; self.from = from; self.to = to }

    private enum CodingKeys: String, CodingKey { case field, from, to }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        field = try c.decode(String.self, forKey: .field)
        from = Self.scalar((try? c.decodeIfPresent(JSONValue.self, forKey: .from)) ?? nil)
        to = Self.scalar((try? c.decodeIfPresent(JSONValue.self, forKey: .to)) ?? nil)
    }

    static func scalar(_ v: JSONValue?) -> String? {
        switch v {
        case .array(let a)?: return a.compactMap(\.stringValue).joined(separator: ", ").nilIfBlank
        case let v?: return v.stringValue
        case nil: return nil
        }
    }
}

/// The member's private choice. Redacted in descriptions so it never reaches logs.
struct AttendChoice: Codable, Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    let mode: AttendMode
    let revision: Int
    let updatedAt: String?
    let option: AttendOption?
    let withdrawn: Bool
    let changes: [OptionChange]

    init(mode: AttendMode, revision: Int, updatedAt: String? = nil, option: AttendOption? = nil, withdrawn: Bool = false, changes: [OptionChange] = []) {
        self.mode = mode; self.revision = revision; self.updatedAt = updatedAt; self.option = option
        self.withdrawn = withdrawn; self.changes = changes
    }

    private enum CodingKeys: String, CodingKey { case mode, revision, updatedAt, option, withdrawn, changes }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mode = try c.decode(AttendMode.self, forKey: .mode)
        revision = try c.decode(Int.self, forKey: .revision)
        updatedAt = (try? c.decodeIfPresent(String.self, forKey: .updatedAt)) ?? nil
        option = (try? c.decodeIfPresent(AttendOption.self, forKey: .option)) ?? nil
        withdrawn = ((try? c.decodeIfPresent(Bool.self, forKey: .withdrawn)) ?? nil) ?? false
        changes = ((try? c.decodeIfPresent(LossyArray<OptionChange>.self, forKey: .changes)) ?? nil)?.items ?? []
    }

    var description: String { "AttendChoice(revision: \(revision))" }
    var debugDescription: String { description }
}

/// `{choice: …|null}` (GET/PUT/DELETE, and the 409 `stale` body).
struct AttendChoiceResponse: Decodable {
    let choice: AttendChoice?
    let error: String?

    private enum CodingKeys: String, CodingKey { case choice, error }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        choice = (try? c.decodeIfPresent(AttendChoice.self, forKey: .choice)) ?? nil
        error = (try? c.decodeIfPresent(String.self, forKey: .error)) ?? nil
    }
}

/// Result of saving or clearing a choice. `.stale`: another device changed it first; show the server's copy.
enum ChoiceResult: Equatable, Sendable {
    case saved(AttendChoice?)
    case stale(AttendChoice?)
}

/// A JSON array that skips elements it cannot decode; anything that is not an array decodes as empty.
struct LossyArray<Element: Codable & Hashable & Sendable>: Codable, Hashable, Sendable {
    let items: [Element]
    init(_ items: [Element]) { self.items = items }
    init(from decoder: Decoder) throws {
        guard var c = try? decoder.unkeyedContainer() else { items = []; return }
        var out: [Element] = []
        while !c.isAtEnd {
            if let v = try? c.decode(Element.self) { out.append(v) }
            else if (try? c.decode(JSONValue.self)) == nil { break }
        }
        items = out
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(items)
    }
}

extension Event {
    var attendFormat: EventFormat { EventFormat(raw: format) }
    var attendOptions: [AttendOption] {
        // One row per mode: the first wins if the server ever repeats one.
        var seen = Set<AttendMode>()
        return (attendanceOptions?.items ?? []).filter { seen.insert($0.mode).inserted }
    }
    var withdrawn: [WithdrawnOption] { withdrawnOptions?.items ?? [] }
}

/// Pure display rules for "Ways to attend", shared by the view and unit tests.
enum AttendRules {
    /// Same rule as the web: nothing to say when the format is unknown, or for a plain in-person event without options.
    static func showPanel(format: EventFormat, options: [AttendOption], withdrawn: [WithdrawnOption]) -> Bool {
        if !withdrawn.isEmpty { return true }
        if format == .unknown { return false }
        if format == .inPerson && options.isEmpty { return false }
        return true
    }

    /// The private picker: a hybrid event, or any event where the member already has a choice (so it can be seen and cleared).
    static func showPicker(signedIn: Bool, format: EventFormat, options: [AttendOption], choice: AttendChoice?) -> Bool {
        signedIn && !options.isEmpty && (format == .hybrid || choice != nil)
    }

    /// Choosable rows: a cancelled option only stays (disabled) when it is the current choice.
    static func pickable(_ options: [AttendOption], choice: AttendChoice?) -> [AttendOption] {
        options.filter { $0.status != .cancelled || choice?.mode == $0.mode }
    }

    /// Unknown is never shown as free: "Check with the host".
    static func price(_ o: AttendOption, locale: Locale = .current) -> String {
        switch o.priceStatus {
        case .free: return L("attend.free")
        case .unknown: return L("attend.priceUnknown")
        case .paid:
            if let min = o.costMin, let cur = o.currency, cur.count == 3 {
                let text = min.formatted(.currency(code: cur).precision(.fractionLength(0...2)).locale(locale))
                return Lf("attend.fromPrice %@", text)
            }
            return L("attend.paid")
        }
    }

    /// The zone a cutoff is shown in: the option's own zone first, then the event's.
    static func cutoffZone(_ o: AttendOption, eventTz: String?) -> String? {
        [o.cutoffTz, eventTz].compactMap { $0 }.first { TimeZone(identifier: $0) != nil }
    }

    /// "Register by <time in the event's zone> (event time, <zone>)".
    static func cutoff(_ o: AttendOption, eventTz: String?) -> String? {
        guard let d = OPJSON.date(o.cutoffAt) else { return nil }
        let zone = cutoffZone(o, eventTz: eventTz)
        let time = L10n.dateTime(d, tz: zone)
        return zone.map { Lf("attend.cutoffZone %@ %@", time, $0) } ?? Lf("attend.cutoff %@", time)
    }

    /// A language tag shown as a name in the viewer's language ("pt" → "Portuguese"); unknown tags stay as written.
    static func language(_ tag: String?, locale: Locale = .current) -> String? {
        guard let t = tag?.nilIfBlank?.trimmingCharacters(in: .whitespaces) else { return nil }
        if let name = locale.localizedString(forIdentifier: t) ?? locale.localizedString(forLanguageCode: t),
           name.caseInsensitiveCompare(t) != .orderedSame {
            return name.prefix(1).uppercased(with: locale) + name.dropFirst()
        }
        return t.uppercased()
    }

    /// "Registration required · Free · Portuguese".
    static func facts(_ o: AttendOption, locale: Locale = .current) -> String {
        [L(o.registration.labelKey), price(o, locale: locale), language(o.language, locale: locale)].compactMap { $0 }.joined(separator: " · ")
    }

    static func changeFieldKey(_ field: String) -> String {
        switch field {
        case "status": "attend.field.status"
        case "registration": "attend.field.registration"
        case "cutoff_at": "attend.field.cutoff"
        case "action_url": "attend.field.actionUrl"
        case "price_status", "cost_min": "attend.field.price"
        case "currency": "attend.field.currency"
        case "language": "attend.field.language"
        default: "attend.field.other"
        }
    }

    private static let statusWords: Set<String> = ["scheduled", "cancelled", "full", "closed", "removed", "withdrawn"]

    /// A changed value in words: localized statuses, registration and price, times in the given zone, a page by its host only.
    static func changeValue(field: String, _ v: String?, zone: String?) -> String {
        guard let v else { return L("attend.none") }
        if field == "status", statusWords.contains(v) { return L("attend.status.\(v)") }
        if field == "registration" { return L(AttendRegistration(raw: v).labelKey) }
        if field == "price_status" {
            switch AttendPriceStatus(raw: v) {
            case .free: return L("attend.free")
            case .paid: return L("attend.paid")
            case .unknown: return L("attend.priceUnknown")
            }
        }
        // A page change is described by its host only; the full address is on the host's page button.
        if field == "action_url" {
            guard let host = URL(string: v)?.host else { return L("attend.none") }
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
        if v.range(of: #"^\d{4}-\d{2}-\d{2}T"#, options: .regularExpression) != nil, let d = OPJSON.date(v) {
            return L10n.dateTime(d, tz: zone)
        }
        return v
    }

    static func changeLine(_ c: OptionChange, zone: String?) -> String {
        Lf("attend.changeLine %@ %@ %@", L(changeFieldKey(c.field)), changeValue(field: c.field, c.from, zone: zone), changeValue(field: c.field, c.to, zone: zone))
    }
}

private extension String {
    var nilIfBlank: String? { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self }
}
