import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var app = app
        SwiftUI.Group {
            if sizeClass == .regular { splitLayout } else { tabLayout }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if !app.network.isOnline { OfflineBanner().transition(.move(edge: .top)) }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: app.network.isOnline)
        .sheet(isPresented: $app.showConcierge) { ConciergeScreen() }
        .sheet(isPresented: $app.showSignIn, onDismiss: { app.presentWelcomeIfPending() }) { SignInScreen() }
        .sheet(isPresented: $app.showWelcome) { WelcomeSheet() }
    }

    private var tabLayout: some View {
        @Bindable var app = app
        return TabView(selection: $app.selectedTab) {
            ForEach(AppTab.allCases) { tab in
                TabRoot(tab: tab)
                    .tabItem { Label(tab.title, systemImage: tab.systemImage) }
                    .tag(tab)
            }
        }
    }

    private var splitLayout: some View {
        NavigationSplitView {
            List {
                Section {
                    ForEach(AppTab.allCases) { tab in
                        Button { app.selectedTab = tab } label: {
                            Label(tab.title, systemImage: tab.systemImage)
                                .font(OP.F.bodyBold)
                                .frame(maxWidth: .infinity, minHeight: OP.S.touch, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(app.selectedTab == tab ? OP.C.accentSoft : Color.clear)
                        .accessibilityAddTraits(app.selectedTab == tab ? [.isSelected] : [])
                    }
                }
                Section {
                    Button { app.showConcierge = true } label: {
                        Label(L("concierge.title"), systemImage: "sparkles").font(OP.F.bodyBold)
                            .frame(maxWidth: .infinity, minHeight: OP.S.touch, alignment: .leading)
                    }
                    .foregroundStyle(OP.C.accent)
                }
            }
            .navigationTitle("OpenPride")
            .labelStyle(SidebarLabelStyle())
        } detail: {
            TabRoot(tab: app.selectedTab).id(app.selectedTab)
        }
    }
}

private struct SidebarLabelStyle: LabelStyle {
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 32

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon.frame(width: iconWidth)
            configuration.title
        }
    }
}

/// Home has a dedicated Concierge card. Other tabs offer a toolbar shortcut.
struct TabRoot: View {
    let tab: AppTab
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack(path: app.path(for: tab)) {
            root
                .navigationDestination(for: Route.self) { RouteView(route: $0) }
                .toolbar {
                    if tab != .home {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { app.showConcierge = true } label: {
                                Image(systemName: "sparkles").frame(minWidth: OP.S.touch, minHeight: OP.S.touch)
                            }
                            .accessibilityLabel(L("concierge.title"))
                            .accessibilityIdentifier("concierge.toolbar")
                        }
                    }
                }
        }
    }

    @ViewBuilder private var root: some View {
        switch tab {
        case .home: HomeScreen()
        case .discover: DiscoverScreen()
        case .community: CommunityScreen()
        case .news: NewsListScreen()
        case .inbox: InboxScreen().id(app.sessionEpoch)
        case .myLife: MyLifeScreen()
        }
    }
}

struct RouteView: View {
    @Environment(AppModel.self) private var app
    let route: Route
    var body: some View {
        switch route {
        case .event(let ref): EventDetailScreen(ref: ref)
        case .group(let slug): GroupDetailScreen(slug: slug)
        case .news(let id): NewsDetailScreen(id: id)
        case .organization(let slug): OrganizationDetailScreen(slug: slug)
        case .organizations: OrganizationsScreen()
        case .resources: ResourcesScreen()
        case .groups: GroupsScreen()
        case .rsvps: RSVPsScreen()
        case .saved: SavedScreen()
        case .plans: PlansScreen()
        case .notifications: NotificationsScreen().id(app.sessionEpoch)
        case .profile: ProfileEditorScreen()
        case .privacy: PrivacyScreen()
        case .blocks: BlocksScreen()
        case .cities: CitiesScreen()
        case .city(let slug): CityHubScreen(slug: slug)
        case .place(let slug): PlaceDetailScreen(slug: slug)
        case .passport: PassportScreen()
        case .passportShared(let token): SharedPassportScreen(token: token)
        case .plan(let id): PlanDetailScreen(planId: id).id(app.sessionEpoch)
        case .planInvite(let token): PlanInviteScreen(token: token)
        case .workflows: WorkflowsScreen()
        case .workflowRun(let id): WorkflowRunScreen(runId: id)
        case .follows: FollowsScreen()
        case .posterIntake: PosterIntakeScreen()
        case .capture(let url): CaptureScreen(initialURL: url)
        case .captureResume(let token): CaptureScreen(resumeToken: token)
        }
    }
}
