import Foundation

/// Day-of itinerary logic, matching the web (`packages/shared/src/dayPlan.ts`, OP-EVO-2026-12-08-01).
/// Pure and deterministic. Night boundaries use each stop's own time zone with a 05:00 local rollover,
/// so a 01:00 stop after a 22:00 stop stays on the same night, including across DST changes.
enum DayItinerary {
    static let defaultStop: TimeInterval = 2 * 3600
    static let rolloverHour = 5
    static let offlineGrace: TimeInterval = 6 * 3600

    enum Status: String, Sendable { case cancelled, past, now, next, later, untimed }

    struct Stop: Identifiable, Sendable {
        let item: PlanItem
        let timeZone: String
        let status: Status
        let night: String?
        let start: Date?
        let end: Date?
        var id: String { item.id }
    }

    /// The night (yyyy-MM-dd, local) an instant belongs to.
    static func night(of date: Date, tz: String?) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz.flatMap(TimeZone.init(identifier:)) ?? TimeZone(identifier: "UTC")!
        var c = cal.dateComponents([.year, .month, .day, .hour], from: date)
        if (c.hour ?? 0) < rolloverHour {
            // Calendar arithmetic on the local date, so DST shifts never move the boundary.
            let midnight = cal.date(from: DateComponents(year: c.year, month: c.month, day: c.day, hour: 12))!
            c = cal.dateComponents([.year, .month, .day], from: cal.date(byAdding: .day, value: -1, to: midnight)!)
        }
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func stops(_ items: [PlanItem], planTimeZone: String?, now: Date) -> [Stop] {
        let fallback = planTimeZone ?? TimeZone.current.identifier
        var out: [Stop] = items.map { i in
            let tz = i.timezone?.nilIfEmpty ?? fallback
            let start = i.start
            let rawEnd = i.end
            let end = start.map { s in (rawEnd.map { $0 > s } ?? false) ? rawEnd! : s.addingTimeInterval(defaultStop) }
            let dead = i.eventStatus == "cancelled" || i.continuity?.state == "cancelled" || i.continuity?.state == "unavailable"
            let status: Status = dead ? .cancelled : start == nil ? .untimed : end! <= now ? .past : start! <= now ? .now : .later
            return Stop(item: i, timeZone: tz, status: status, night: start.map { night(of: $0, tz: tz) }, start: start, end: end)
        }
        out.sort { a, b in
            let (sa, sb) = (a.start ?? .distantFuture, b.start ?? .distantFuture)
            return sa != sb ? sa < sb : a.id < b.id
        }
        if let idx = out.firstIndex(where: { $0.status == .later }) {
            let s = out[idx]
            out[idx] = Stop(item: s.item, timeZone: s.timeZone, status: .next, night: s.night, start: s.start, end: s.end)
        }
        return out
    }

    /// Whether a memory-only offline view may still be shown: until the last live stop ends plus a grace period
    /// (capped at 48 h after the server check). A device clock earlier than the check counts as expired.
    static func offlineUsable(stops: [Stop], checkedAt: Date?, now: Date) -> Bool {
        guard let checkedAt else { return false }
        if now < checkedAt.addingTimeInterval(-300) { return false }
        let lastEnd = stops.filter { $0.status != .cancelled }.compactMap(\.end).max() ?? checkedAt
        let expiry = min(max(lastEnd, checkedAt).addingTimeInterval(offlineGrace), checkedAt.addingTimeInterval(48 * 3600))
        return now < expiry
    }

    /// Destination-only Apple Maps handoff from the public venue name and city (never a private address or the user's location).
    static func directionsURL(venue: String?, city: String?) -> URL? {
        let q = [venue, city].compactMap { $0?.trimmingCharacters(in: .whitespaces).nilIfEmpty }.joined(separator: ", ")
        guard !q.isEmpty else { return nil }
        var c = URLComponents(string: "https://maps.apple.com/")!
        c.queryItems = [URLQueryItem(name: "daddr", value: q)]
        return c.url
    }
}
