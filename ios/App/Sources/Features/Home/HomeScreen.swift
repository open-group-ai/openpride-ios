import SwiftUI

struct HomeScreen: View {
    @Environment(AppModel.self) private var app
    @State private var home: LoadState<HomeResponse> = .idle
    @State private var upcoming: LoadState<[Event]> = .idle

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OP.S.l) {
                VStack(spacing: OP.S.xs) {
                    hero
                    shortcuts
                }
                if app.isSignedIn { signedIn } else { signedOut }
            }
            .padding(.horizontal, OP.S.gutter)
            .padding(.top, OP.S.xs)
            .padding(.bottom, OP.S.xl)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .background(OP.C.bg2)
        .navigationTitle(L("tab.home"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 3) {
                    Text(verbatim: "OpenPride").font(OP.F.headline).foregroundStyle(OP.C.ink)
                    PrideBar(height: 3).frame(width: 64)
                }
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityElement(children: .combine)
            }
            if let unread = home.value?.notifications.filter({ $0.readAt == nil }).count, unread > 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: Route.notifications) { Image(systemName: "bell.badge").frame(minWidth: OP.S.touch, minHeight: OP.S.touch) }
                        .accessibilityLabel(Lf("home.notifications %lld", unread))
                }
            }
        }
        .refreshable { await load() }
        .task(id: "\(app.sessionEpoch)-\(app.followsEpoch)") { await load() }
    }

    /// Photo, a greeting and one question. The question opens the Concierge; a guest's first tap asks one for them.
    private var hero: some View {
        PhotoPanel(photo: Photo.city(app.user?.city) ?? .pride, minHeight: 300) {
            Text(app.user.map { Lf("home.greeting %@", $0.chosenName?.nilIfEmpty ?? $0.displayName) } ?? L("home.hero"))
                .font(OP.F.hero)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, OP.S.xs)
            if !app.isSignedIn {
                Button { app.ask(L("concierge.example.1")) } label: { Label(L("home.try"), systemImage: "sparkles") }
                    .buttonStyle(.opPrimary)
                    .accessibilityHint(L("concierge.example.1"))
                    .accessibilityIdentifier("home.try")
                    .padding(.bottom, OP.S.xxs)
            }
            ConciergeEntryCard()
        }
    }

    private var shortcuts: some View {
        TileRow {
            ask("concierge.tonight %@", "home.tonight", "moon.stars.fill")
            ask("concierge.weekend %@", "home.weekend", "sun.max.fill")
            NavigationLink(value: Route.capture(nil)) { ActionTile(title: L("home.fromLink"), symbol: "link") }
                .accessibilityLabel(L("capture.navTitle"))
                .accessibilityIdentifier("capture.entry")
        }
    }

    private func ask(_ prompt: String, _ title: String, _ symbol: String) -> some View {
        let question = Lf(prompt, place)
        return Button { app.ask(question) } label: { ActionTile(title: L(title), symbol: symbol) }
            .accessibilityLabel(question)
    }

    /// "in Lisboa": the member's city, or Lisboa for a guest. Portuguese says "no Porto" but "em" for the others.
    private var place: String {
        let city = app.user?.city?.nilIfEmpty ?? "Lisboa"
        return city == "Porto" ? L("concierge.inPorto") : Lf("concierge.inCity %@", city)
    }

    @ViewBuilder private var signedIn: some View {
        StateSwitch(state: home, retry: load) { h in
            VStack(alignment: .leading, spacing: OP.S.l) {
                if h.going.isEmpty && h.saved.isEmpty && h.plans.isEmpty && h.followedOrgEvents.isEmpty && h.groupsActivity.isEmpty {
                    EmptyStateView(title: L("home.empty.title"), message: L("home.empty.message"), systemImage: "calendar.badge.plus")
                }
                eventSection(L("home.going"), h.going, lead: true)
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
            }
        }
    }

    @ViewBuilder private var signedOut: some View {
        VStack(alignment: .leading, spacing: OP.S.m) {
            SectionHeader(title: L("home.upcoming"))
            StateSwitch(state: upcoming, isEmpty: { $0.isEmpty }, emptyTitle: L("events.empty.title"),
                        emptyMessage: L("events.empty.message"), emptyIcon: "calendar", retry: load) { events in
                EventStack(events: events)
            }
            VStack(alignment: .leading, spacing: OP.S.s) {
                Text(L("home.join.title")).font(OP.F.h2)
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
            ForEach(picks) { p in
                NavigationLink(value: Route.event(p.event.slug)) {
                    VStack(alignment: .leading, spacing: OP.S.xxs) {
                        if !p.explanation.isEmpty {
                            Label(p.explanation, systemImage: "sparkle").font(OP.F.captionBold).foregroundStyle(OP.C.accent)
                        }
                        EventRow(event: p.event)
                    }
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.plain)
            }
            NavigationLink(value: Route.follows) { Text(L("home.editFollows")).font(OP.F.subBold) }
                .frame(minHeight: OP.S.touch)
        }
    }

    @ViewBuilder private func eventSection(_ title: String, _ events: [Event], lead: Bool = false) -> some View {
        if !events.isEmpty {
            SectionHeader(title: title)
            if lead { EventStack(events: events) } else {
                ForEach(events) { e in
                    NavigationLink(value: Route.event(e.slug)) { EventRow(event: e) }.buttonStyle(.opPress)
                }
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

/// Looks like the field it leads to: one tap and you are typing your question.
struct ConciergeEntryCard: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        Button { app.showConcierge = true } label: {
            HStack(spacing: OP.S.s) {
                Image(systemName: "sparkles").foregroundStyle(OP.C.accent).accessibilityHidden(true)
                Text(L("concierge.entry")).font(OP.F.body).foregroundStyle(OP.C.sub).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.circle.fill").font(.title2).foregroundStyle(OP.C.accent).accessibilityHidden(true)
            }
            .padding(.horizontal, OP.S.m)
            .padding(.vertical, OP.S.xs)
            .frame(minHeight: 54)
            .background(OP.C.card, in: RoundedRectangle(cornerRadius: 27))
        }
        .buttonStyle(.opPress)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(L("concierge.title")), \(L("concierge.entry"))")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("concierge.entry")
    }
}
