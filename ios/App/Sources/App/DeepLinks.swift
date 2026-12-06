import Foundation

/// Maps canonical web URLs (https://openpride.run/…, https://dev.openpride.run/…) and the
/// `openpride://` scheme to in-app destinations, using the same paths as the website:
/// `/events/:slug`, `/groups/:slug`, `/news/:id`, `/organizations/:slug`, `/concierge`,
/// `/cities/:slug`, `/places/:slug`, `/me/passport`, `/passport/shared/:token`, `/me/plans/:id` and plan invite links
/// (`/plan-invites/:token`, and `/plans/join/:token` as currently minted by the API), and link capture:
/// `/capture?url=…` (also `text`/`title`, as share targets send them) and `/capture/r/:token`.
enum DeepLinks {
    static let hosts: Set<String> = ["openpride.run", "www.openpride.run", "dev.openpride.run"]
    static let scheme = "openpride"
    static let locales: Set<String> = ["pt", "pt-pt", "en", "es"]

    static func resolve(_ url: URL) -> DeepLink? {
        var parts: [String]
        switch url.scheme?.lowercased() {
        case "https", "http":
            guard let host = url.host?.lowercased(), hosts.contains(host) else { return nil }
            parts = url.pathComponents.filter { $0 != "/" }
        case scheme:
            // openpride://events/slug → host "events"; openpride:///events/slug → empty host.
            parts = ([url.host].compactMap { $0 } + url.pathComponents).filter { $0 != "/" && !$0.isEmpty }
        default:
            return nil
        }
        parts = parts.compactMap { $0.removingPercentEncoding ?? $0 }
        if let first = parts.first, locales.contains(first.lowercased()) { parts.removeFirst() }
        guard let head = parts.first?.lowercased() else { return nil }
        let arg = parts.count > 1 ? parts[1] : nil
        let valid = arg.map(isSafeSegment) ?? false

        switch head {
        case "capture":
            if arg == nil { return .route(.capture(sharedLink(url))) }
            if arg?.lowercased() == "r", parts.count == 3, CaptureFlow.isResumeToken(parts[2]) { return .route(.captureResume(parts[2])) }
            return nil
        case "concierge":
            if arg?.lowercased() == "workflows" { return .route(.workflows) }
            if arg?.lowercased() == "runs", parts.count > 2, isSafeSegment(parts[2]) { return .route(.workflowRun(parts[2])) }
            return .concierge
        case "cities", "city": return valid ? .route(.city(arg!)) : (arg == nil ? .route(.cities) : nil)
        case "places": return valid ? .route(.place(arg!)) : nil
        case "passport":
            guard let arg else { return .route(.passport) }
            if arg.lowercased() == "shared" { return parts.count > 2 && isSafeSegment(parts[2]) ? .route(.passportShared(parts[2])) : nil }
            return nil
        case "plan-invites": return valid ? .route(.planInvite(arg!)) : nil
        case "plans":
            if arg?.lowercased() == "join" { return parts.count > 2 && isSafeSegment(parts[2]) ? .route(.planInvite(parts[2])) : nil }
            return valid ? .route(.plan(arg!)) : (arg == nil ? .route(.plans) : nil)
        case "me", "my-life":
            guard let sub = arg?.lowercased() else { return .tab(.myLife) }
            let third = parts.count > 2 ? parts[2] : nil
            switch sub {
            case "passport": return .route(.passport)
            case "plans":
                if let third { return isSafeSegment(third) ? .route(.plan(third)) : nil }
                return .route(.plans)
            default: return .tab(.myLife)
            }
        case "home": return .tab(.home)
        case "discover": return .tab(.discover)
        case "community": return .tab(.community)
        case "events": return valid ? .route(.event(arg!)) : (arg == nil ? .tab(.discover) : nil)
        case "groups": return valid ? .route(.group(arg!)) : .route(.groups)
        case "news": return valid ? .route(.news(arg!)) : (arg == nil ? .tab(.news) : nil)
        case "organizations", "orgs": return valid ? .route(.organization(arg!)) : .route(.organizations)
        case "resources": return .route(.resources)
        default: return nil
        }
    }

    /// The link carried by `/capture?url=…` (or `text` / `title`), if it is a public https link.
    static func sharedLink(_ url: URL) -> String? {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let value = { (name: String) in items.first { $0.name == name }?.value }
        return CaptureFlow.sharedLink([value("url"), value("text"), value("title")])
    }

    /// Slugs and UUIDs only: letters, digits, `-` and `_`, at most 120 characters.
    static func isSafeSegment(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 120 && s.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
    }
}
