import EventKit
import Foundation

/// The calendar fields OpenPride writes for one event or plan item. Built by pure functions so the
/// mapping is unit-tested without calendar permission (tests cannot grant EventKit access).
struct CalendarEventFields: Equatable, Sendable {
    var title: String
    var startDate: Date
    var endDate: Date
    /// The event's own zone (IANA id from the API) so the calendar shows local time at the venue.
    var timeZone: TimeZone?
    var location: String?
    var url: URL?
    var notes: String?
}

enum CalendarExport {
    /// Used when the API gives a start but no end.
    static let defaultDuration: TimeInterval = 3600
    static let maxNotesLength = 2000

    /// Public event → calendar fields. Nil when the event has no parseable start time.
    /// The private address is included only when the API already revealed it to this member.
    static func fields(for e: Event, webURL: (String) -> URL) -> CalendarEventFields? {
        guard let start = e.startDate else { return nil }
        let place = [e.venueName, e.addressPrivate, e.city, e.country].compactMap { $0?.nilIfEmpty }
        return CalendarEventFields(
            title: e.title,
            startDate: start,
            endDate: end(start: start, end: e.endDate),
            timeZone: e.timezone.flatMap(TimeZone.init(identifier:)),
            location: place.isEmpty ? nil : place.joined(separator: ", "),
            url: webURL("/events/\(e.slug)"),
            notes: notes(e.summary?.nilIfEmpty ?? e.description?.nilIfEmpty, organizer: e.orgName)
        )
    }

    /// Plan item → calendar fields. Nil for untimed items (notes and places without a time) and for cancelled
    /// or unavailable stops. Plan notes are never copied: in a group plan they may be another member's words,
    /// and third-party calendars stay free of private group content (matches the server .ics).
    /// The time zone is the event's own, else the plan's, so the entry does not float with the device zone.
    static func fields(for i: PlanItem, planTimeZone: String? = nil, webURL: (String) -> URL) -> CalendarEventFields? {
        guard let start = i.start else { return nil }
        if i.eventStatus == "cancelled" || i.continuity?.state == "cancelled" || i.continuity?.state == "unavailable" { return nil }
        var url: URL?
        if let slug = i.slug, i.kind != "note" { url = webURL(i.kind == "event" ? "/events/\(slug)" : "/places/\(slug)") }
        return CalendarEventFields(
            title: i.displayTitle,
            startDate: start,
            endDate: end(start: start, end: i.end),
            timeZone: (i.timezone?.nilIfEmpty ?? planTimeZone).flatMap(TimeZone.init(identifier:)),
            location: i.location,
            url: url,
            notes: nil
        )
    }

    /// Writes the fields onto an EventKit event (does not save it).
    static func apply(_ f: CalendarEventFields, to ev: EKEvent) {
        ev.title = f.title
        ev.startDate = f.startDate
        ev.endDate = f.endDate
        ev.timeZone = f.timeZone
        ev.location = f.location
        ev.url = f.url
        ev.notes = f.notes
    }

    private static func end(start: Date, end: Date?) -> Date {
        guard let end, end > start else { return start.addingTimeInterval(defaultDuration) }
        return end
    }

    private static func notes(_ text: String?, organizer: String?) -> String? {
        let parts = [text?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty, organizer?.nilIfEmpty].compactMap { $0 }
        guard !parts.isEmpty else { return nil }
        return String(parts.joined(separator: "\n\n").prefix(maxNotesLength))
    }
}

/// Saves events with write-only calendar access, requested only when the member asks.
@MainActor
enum CalendarWriter {
    enum Outcome: Equatable { case added(Int), alreadyAdded, denied, nothingToAdd, failed(String) }

    /// Write-only access cannot read events back, so reruns are de-duplicated by a key per item and start time
    /// remembered in memory for this signed-in session (cleared by `AppModel.wipeLocalSession`).
    nonisolated static func key(planId: String, item: PlanItem) -> String? {
        guard let s = item.start else { return nil }
        return "\(planId)/\(item.id)/\(Int(s.timeIntervalSince1970))"
    }

    static func add(_ items: [CalendarEventFields], store: EKEventStore = EKEventStore()) async -> Outcome {
        guard !items.isEmpty else { return .nothingToAdd }
        let granted: Bool
        do { granted = try await store.requestWriteOnlyAccessToEvents() }
        catch { return .denied }
        guard granted else { return .denied }
        guard let calendar = store.defaultCalendarForNewEvents else { return .failed("no_default_calendar") }
        do {
            for f in items {
                let ev = EKEvent(eventStore: store)
                CalendarExport.apply(f, to: ev)
                ev.calendar = calendar
                try store.save(ev, span: .thisEvent, commit: false)
            }
            try store.commit()
            return .added(items.count)
        } catch {
            store.reset()
            return .failed(error.localizedDescription)
        }
    }
}
