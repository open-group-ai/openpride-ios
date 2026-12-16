import Foundation

enum AppTab: String, CaseIterable, Identifiable, Hashable {
    case home, discover, inbox, myLife, community, news
    var id: String { rawValue }
    var title: String { L("tab.\(rawValue)") }
    var systemImage: String {
        switch self {
        case .home: "house"
        case .inbox: "tray"
        case .discover: "sparkle.magnifyingglass"
        case .community: "person.3"
        case .news: "newspaper"
        case .myLife: "person.crop.circle"
        }
    }
}

/// Every pushed screen. Deep links resolve to the same cases as in-app navigation.
enum Route: Hashable {
    case event(String)            // slug or id
    case group(String)            // slug
    case news(String)             // id
    case organization(String)     // slug
    case organizations
    case resources
    case groups
    case rsvps
    case saved
    case plans
    case notifications
    case profile
    case privacy
    case blocks
    case cities
    case city(String)             // slug
    case place(String)            // slug or id
    case passport
    case passportShared(String)   // public share token (never stored)
    case plan(String)             // id
    case planInvite(String)       // invite token (never stored)
    case workflows
    case workflowRun(String)      // id
    case follows
    case posterIntake
    case capture(String?)         // shared link to preview (never saved without a tap)
    case captureResume(String)    // account-bound resume token (never stored)
}

/// Where a URL should take the user.
enum DeepLink: Equatable {
    case route(Route)
    case tab(AppTab)
    case concierge

    /// Tab that owns a route on iPhone (and the sidebar selection on iPad).
    var tab: AppTab? {
        switch self {
        case .concierge: return nil
        case .tab(let t): return t
        case .route(let r):
            switch r {
            case .event, .organization, .organizations, .resources, .cities, .city, .place: return .discover
            case .group, .groups: return .community
            case .news: return .news
            case .capture, .captureResume: return .home
            case .rsvps, .saved, .plans, .notifications, .profile, .privacy, .blocks, .passport, .passportShared, .plan, .planInvite, .workflows, .workflowRun, .follows, .posterIntake: return .myLife
            }
        }
    }
}
