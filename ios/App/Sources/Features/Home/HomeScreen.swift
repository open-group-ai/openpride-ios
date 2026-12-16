import SwiftUI

struct HomeScreen: View {
    @Environment(AppModel.self) private var app
    @State private var home: LoadState<HomeResponse> = .idle
    @State private var upcoming: LoadState<[Event]> = .idle

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OP.S.l) {
                header
                ConciergeEntryCard()
                ForEach(["concierge.tonight", "concierge.weekend"], id: \.self) { key in
                    Button {
                        app.outingPrompt = L(key)
                        app.showConcierge = true
                    } label: {
                        Label(L(key), systemImage: key == "concierge.tonight" ? "moon.stars" : "calendar")
                            .font(OP.F.bodyBold).multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: OP.S.touch, alignment: .leading)
                            .opCard()
                    }.buttonStyle(.plain)
                }
                CaptureEntryCard()
                if app.isSignedIn { signedIn } else { signedOut }
            }
            .padding(OP.S.gutter)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .background(OP.C.bg2)
        .navigationTitle(L("tab.home"))
        .refreshable { await load() }
        .task(id: "\(app.sessionEpoch)-\(app.followsEpoch)") { await load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: OP.S.xs) {
            PrideBar()
            if let u = app.user {
                Text(Lf("home.greeting %@", u.chosenName?.nilIfEmpty ?? u.displayName)).font(OP.F.h1)
            } else {
                Text(L("home.welcome")).font(OP.F.h1)
                Text(L("home.tagline")).font(OP.F.body).foregroundStyle(OP.C.sub)
            }
        }
    }

    @ViewBuilder private var signedIn: some View {
        StateSwitch(state: home, retry: load) { h in
            VStack(alignment: .leading, spacing: OP.S.l) {
                if h.going.isEmpty && h.saved.isEmpty && h.plans.isEmpty && h.followedOrgEvents.isEmpty && h.groupsActivity.isEmpty {
                    EmptyStateView(title: L("home.empty.title"), message: L("home.empty.message"), systemImage: "calendar.badge.plus")
                }
                eventSection(L("home.going"), h.going)
                if let picks = h.forYou { forYouSection(picks) }
                eventSection(L("home.saved"), h.saved)
                if !h.plans.isEmpty {
                    SectionHeader(title: L("home.plans"))
                    ForEach(h.plans) { p in
                        NavigationLink(value: Route.plans) {
                            HStack {
                                VStack(alignment: .leading, spacing: OP.S.xxs) {
                                    Text(p.title).font(OP.F.headline)
                                    if let d = OPJSON.date(p.startsOn) { Text(L10n.day(d)).font(OP.F.sub).foregroundStyle(OP.C.sub) }
                                }
                                Spacer()
                                Text(Lf("plans.items %lld", p.items ?? 0)).font(OP.F.sub).foregroundStyle(OP.C.sub)
                            }.opCard()
                        }.buttonStyle(.plain)
                    }
                }
                eventSection(L("home.followed"), h.followedOrgEvents)
                if !h.groupsActivity.isEmpty {
                    SectionHeader(title: L("home.groupsActivity"))
                    ForEach(h.groupsActivity) { a in
                        NavigationLink(value: Route.group(a.groupSlug ?? "")) {
                            VStack(alignment: .leading, spacing: OP.S.xxs) {
                                Text(a.groupName ?? "").font(OP.F.captionBold).foregroundStyle(OP.C.accent)
                                Text(a.body).font(OP.F.body).lineLimit(3)
                                Text("\(a.author ?? "") · \(L10n.relative(a.createdAt))").font(OP.F.caption).foregroundStyle(OP.C.sub)
                            }.opCard()
                        }
                        .buttonStyle(.plain)
                        .disabled(a.groupSlug == nil)
                    }
                }
                if !h.notifications.isEmpty {
                    NavigationLink(value: Route.notifications) {
                        Label(Lf("home.notifications %lld", h.notifications.filter { $0.readAt == nil }.count), systemImage: "bell")
                            .font(OP.F.bodyBold).opCard()
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var signedOut: some View {
        VStack(alignment: .leading, spacing: OP.S.m) {
            SectionHeader(title: L("home.upcoming"))
            StateSwitch(state: upcoming, isEmpty: { $0.isEmpty }, emptyTitle: L("events.empty.title"),
                        emptyMessage: L("events.empty.message"), emptyIcon: "calendar", retry: load) { events in
                LazyVStack(spacing: OP.S.s) {
                    ForEach(events) { e in
                        NavigationLink(value: Route.event(e.slug)) { EventCard(event: e) }.buttonStyle(.plain)
                    }
                }
            }
            VStack(alignment: .leading, spacing: OP.S.s) {
                Text(L("home.join.title")).font(OP.F.h3)
                Text(L("home.join.message")).font(OP.F.sub).foregroundStyle(OP.C.sub)
                    .accessibilityIdentifier("home.join.message")
                Button(L("home.join.action")) { app.presentSignIn() }.buttonStyle(.opPrimary)
                    .accessibilityIdentifier("home.signIn")
            }.opCard()
        }
    }

    /// "For you": picks explained only by what the member chose to follow; the empty state points to follows.
    @ViewBuilder private func forYouSection(_ picks: [ForYouEvent]) -> some View {
        SectionHeader(title: L("home.forYou"))
        if picks.isEmpty {
            VStack(alignment: .leading, spacing: OP.S.s) {
                Text(L("home.forYouEmpty")).font(OP.F.sub).foregroundStyle(OP.C.sub)
                NavigationLink(value: Route.follows) { Label(L("home.editFollows"), systemImage: "bell") }
                    .buttonStyle(.opSecondary)
            }
            .opCard()
        } else {
            Text(L("home.forYouHint")).font(OP.F.sub).foregroundStyle(OP.C.sub)
            ForEach(picks) { p in
                NavigationLink(value: Route.event(p.event.slug)) {
                    VStack(alignment: .leading, spacing: OP.S.xxs) {
                        if !p.explanation.isEmpty {
                            Label(p.explanation, systemImage: "sparkle").font(OP.F.captionBold).foregroundStyle(OP.C.accent)
                        }
                        EventCard(event: p.event)
                    }
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.plain)
            }
            NavigationLink(value: Route.follows) { Text(L("home.editFollows")).font(OP.F.subBold) }
                .frame(minHeight: OP.S.touch)
        }
    }

    @ViewBuilder private func eventSection(_ title: String, _ events: [Event]) -> some View {
        if !events.isEmpty {
            SectionHeader(title: title)
            ForEach(events) { e in
                NavigationLink(value: Route.event(e.slug)) { EventCard(event: e) }.buttonStyle(.plain)
            }
        }
    }

    private func load() async {
        if app.isSignedIn {
            if home.value == nil { home = .loading }
            do { home = .loaded(try await app.api.home()) }
            catch { home = .failed(error.asAPIError) }
        } else {
            home = .idle
            if upcoming.value == nil { upcoming = .loading }
            do { upcoming = .loaded(try await app.api.events(EventFilters(), limit: 8)) }
            catch { upcoming = .failed(error.asAPIError) }
        }
    }
}

struct ConciergeEntryCard: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        Button { app.showConcierge = true } label: {
            HStack(alignment: .top, spacing: OP.S.m) {
                Image(systemName: "sparkles").font(.title2).foregroundStyle(OP.C.onAccent)
                    .frame(width: 48, height: 48).background(OP.C.accent, in: RoundedRectangle(cornerRadius: OP.R.md))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: OP.S.xxs) {
                    Text(L("concierge.title")).font(OP.F.h3).foregroundStyle(OP.C.ink)
                    Text(L("concierge.entry")).font(OP.F.sub).foregroundStyle(OP.C.sub).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(OP.C.sub).accessibilityHidden(true)
            }
            .padding(OP.S.m)
            .background(OP.C.accentSoft, in: RoundedRectangle(cornerRadius: OP.R.lg))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("concierge.entry")
    }
}

/// Entry to "Save an event from a link" (the web app links it from Home too).
struct CaptureEntryCard: View {
    var body: some View {
        NavigationLink(value: Route.capture(nil)) {
            HStack(alignment: .top, spacing: OP.S.m) {
                Image(systemName: "link.badge.plus").font(.title3).foregroundStyle(OP.C.accent)
                    .frame(width: 40, height: 40).background(OP.C.accentSoft, in: RoundedRectangle(cornerRadius: OP.R.sm))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: OP.S.xxs) {
                    Text(L("capture.navTitle")).font(OP.F.headline).foregroundStyle(OP.C.ink).multilineTextAlignment(.leading)
                    Text(L("capture.entryTrust")).font(OP.F.sub).foregroundStyle(OP.C.sub).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(OP.C.sub).accessibilityHidden(true)
            }
            .opCard()
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("capture.entry")
    }
}
