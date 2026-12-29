import Foundation

/// Localized string from `Localizable.xcstrings` (pt-PT source, en, es).
func L(_ key: String) -> String { NSLocalizedString(key, comment: "") }
/// Localized format string (`%@`, `%lld`).
func Lf(_ key: String, _ args: CVarArg...) -> String { String(format: NSLocalizedString(key, comment: ""), locale: Locale.current, arguments: args) }

enum L10n {
    /// The API locale (`pt-PT` | `en` | `es`) matching the language the app is running in.
    static var apiLocale: String {
        let p = Bundle.main.preferredLocalizations.first ?? "pt-PT"
        if p.hasPrefix("es") { return "es" }
        if p.hasPrefix("en") { return "en" }
        return "pt-PT"
    }

    /// Event times are shown in the event's own time zone (matching the web app), falling back to the device zone.
    static func dateTime(_ d: Date?, tz: String? = nil) -> String {
        guard let d else { return "" }
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()
        if let tz, let zone = TimeZone(identifier: tz) { style.timeZone = zone }
        return d.formatted(style)
    }
    static func time(_ d: Date, tz: String? = nil) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        if let tz, let zone = TimeZone(identifier: tz) { style.timeZone = zone }
        return d.formatted(style)
    }
    static func occurrence(_ date: Date, tz: String?, allDay: Bool) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: allDay ? .omitted : .shortened)
        if let tz, let zone = TimeZone(identifier: tz) { style.timeZone = zone }
        return date.formatted(style)
    }
    static func day(_ d: Date?) -> String {
        guard let d else { return "" }
        return d.formatted(.dateTime.day().month(.abbreviated).year())
    }
    static func relative(_ s: String?) -> String {
        guard let d = OPJSON.date(s) else { return "" }
        return d.formatted(.relative(presentation: .named))
    }
    static func languages(_ tags: [String]) -> String {
        let locale = Locale(identifier: apiLocale)
        return tags.compactMap { AttendRules.language($0, locale: locale) }.joined(separator: ", ")
    }

    static func price(_ e: Event) -> String {
        if e.priceStatus == "unknown" { return L("attend.priceUnknown") }
        if e.priceStatus == "free" || (e.priceStatus == nil && e.isFree == true) { return L("event.free") }
        guard e.currency?.nilIfEmpty != nil else { return L(e.priceStatus == "paid" ? "event.paid" : "attend.priceUnknown") }
        let cur = e.currency ?? "EUR"
        let fmt: (Double) -> String = { $0.formatted(.currency(code: cur).precision(.fractionLength(0...2))) }
        switch (e.costMin?.value, e.costMax?.value) {
        case let (min?, max?) where max > min: return "\(fmt(min))–\(fmt(max))"
        case let (min?, _): return fmt(min)
        case let (_, max?): return fmt(max)
        default: return L(e.priceStatus == "paid" ? "event.paid" : "attend.priceUnknown")
        }
    }
    /// `step_free` → "Step-free entry"; a value the app has no words for is shown without its underscores.
    static func accessibility(_ code: String) -> String {
        let key = "practical.field.\(code)", text = L(key)
        return text == key ? code.replacingOccurrences(of: "_", with: " ").capitalized : text
    }
    static func category(_ c: String?) -> String {
        guard let c, !c.isEmpty else { return "" }
        let key = "category.\(c)"
        let v = L(key)
        return v == key ? c.capitalized : v
    }
}
