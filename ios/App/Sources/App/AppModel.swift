import Foundation
import Observation
import SwiftUI

/// Owns environment, API client, session, navigation and presentation state.
@MainActor @Observable
final class AppModel {
    let environment: AppEnvironment
    let credentials: SessionCredentials
    let api: APIClient
    let network = NetworkMonitor()

    private(set) var user: User?
    private(set) var isRestoring = true
    /// Increments on every sign-in/sign-out so screens drop and reload member data.
    private(set) var sessionEpoch = 0

    var selectedTab: AppTab = .home
    var homePath = NavigationPath()
    var discoverPath = NavigationPath()
    var communityPath = NavigationPath()
    var newsPath = NavigationPath()
    var myLifePath = NavigationPath()

    /// A question the Concierge asks as soon as it opens.
    var outingPrompt: String?
    var showConcierge = false
    var showSignIn = false
    /// Optional onboarding sheet, offered once after a sign-in while `user.onboarding.done` is not true.
    var showWelcome = false
    private var welcomePending = false
    /// Increments when follows change so "For you" and the follows list reload.
    private(set) var followsEpoch = 0
    /// Temporary files holding private data (data export). Deleted on sign-out.
    var privateTempFiles: [URL] = []
    /// Plan items already written to the calendar this session (opaque ids + start), to avoid duplicates on rerun.
    var calendarAdded: Set<String> = []

    var isSignedIn: Bool { user != nil }

    init(environment: AppEnvironment = .current(),
         store: SecretStore = SharedSession.appStore(),
         configuration: URLSessionConfiguration = APIClient.ephemeralConfiguration()) {
        self.environment = environment
        self.credentials = SessionCredentials(store: store)
        self.api = APIClient(environment: environment, credentials: credentials, configuration: configuration)
    }

    // MARK: Session

    /// Validates a stored session with `GET /api/v1/me` and refreshes the CSRF token.
    func restore() async {
        defer { isRestoring = false }
        guard credentials.hasSession else { return }
        do {
            let r = try await api.me()
            if let u = r.user {
                user = u
                if let c = r.csrf { credentials.saveCSRF(c) }
                // Screens keyed on the epoch reload as signed in (Home otherwise stays on its signed-out load).
                sessionEpoch += 1
            } else {
                await wipeLocalSession()
            }
        } catch APIError.offline {
            // Keep the credentials; screens show the offline state and retry later.
        } catch {
            await wipeLocalSession()
        }
    }

    func signInWithApple(ticket: String, token: String) async throws {
        let response = try await api.appleLogin(ticket: ticket, token: token)
        try accept(response)
    }

    func signIn(email: String, password: String) async throws {
        let r = try await api.login(email: email, password: password)
        try accept(r)
    }

    func signUp(email: String, password: String, displayName: String) async throws {
        let r = try await api.signup(email: email, password: password, displayName: displayName)
        try accept(r)
    }

    private func accept(_ r: AuthResponse) throws {
        guard let u = r.user, let csrf = r.csrf, credentials.hasSession else {
            credentials.wipe()
            throw APIError.server(200, "no_session")
        }
        credentials.saveCSRF(csrf)
        user = u
        sessionEpoch += 1
        welcomePending = u.onboarding?.done != true
        showSignIn = false
    }

    /// Called when the sign-in sheet has closed, so the two sheets never overlap.
    func presentWelcomeIfPending() {
        guard welcomePending else { return }
        welcomePending = false
        if isSignedIn, user?.onboarding?.done != true { showWelcome = true }
    }

    func followsDidChange() { followsEpoch += 1 }

    func refreshUser() async {
        guard credentials.hasSession, let r = try? await api.me(), let u = r.user else { return }
        user = u
        if let c = r.csrf { credentials.saveCSRF(c) }
    }

    func updateUser(_ u: User) { user = u }

    /// Signs out on the server (best effort), then removes every trace of the session locally.
    func signOut() async {
        try? await api.logout()
        await wipeLocalSession()
    }

    func deleteAccount() async throws {
        try await api.deleteAccount()
        await wipeLocalSession()
    }

    /// Keychain items, in-memory member data, navigation, temp files and transport state.
    func wipeLocalSession() async {
        credentials.wipe()
        user = nil
        welcomePending = false
        showWelcome = false
        for url in privateTempFiles { try? FileManager.default.removeItem(at: url) }
        privateTempFiles.removeAll()
        calendarAdded.removeAll()
        homePath = NavigationPath(); discoverPath = NavigationPath(); communityPath = NavigationPath()
        newsPath = NavigationPath(); myLifePath = NavigationPath()
        URLCache.shared.removeAllCachedResponses()
        await api.resetTransport()
        sessionEpoch += 1
    }

    // MARK: Navigation

    func presentSignIn() { showSignIn = true }

    /// Opens the Concierge with the question already asked.
    func ask(_ question: String) {
        outingPrompt = question
        showConcierge = true
    }

    func path(for tab: AppTab) -> Binding<NavigationPath> {
        Binding(get: { [unowned self] in
            switch tab {
            case .home: homePath
            case .discover: discoverPath
            case .community: communityPath
            case .news: newsPath
            case .myLife: myLifePath
            }
        }, set: { [unowned self] p in
            switch tab {
            case .home: homePath = p
            case .discover: discoverPath = p
            case .community: communityPath = p
            case .news: newsPath = p
            case .myLife: myLifePath = p
            }
        })
    }

    @discardableResult
    func open(_ url: URL) -> Bool {
        guard let link = DeepLinks.resolve(url) else { return false }
        navigate(link)
        return true
    }

    func navigate(_ link: DeepLink) {
        switch link {
        case .concierge:
            showConcierge = true
        case .tab(let t):
            showConcierge = false
            selectedTab = t
        case .route(let r):
            showConcierge = false
            let tab = link.tab ?? .discover
            selectedTab = tab
            path(for: tab).wrappedValue.append(r)
        }
    }

    func push(_ r: Route) { path(for: selectedTab).wrappedValue.append(r) }
}
