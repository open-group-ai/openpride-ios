import SwiftUI

struct MyLifeScreen: View {
    @Environment(AppModel.self) private var app
    @State private var confirmSignOut = false
    @State private var safari: IdentifiableURL?
    @State private var invites: [OrgInvite] = []
    @State private var inviteBusy: String?
    @State private var inviteError: APIError?
    @State private var info: String?

    var body: some View {
        List {
            if let u = app.user {
                Section {
                    HStack(spacing: OP.S.m) {
                        InitialsAvatar(name: u.chosenName?.nilIfEmpty ?? u.displayName, size: 64)
                            .padding(5)
                            .overlay { Circle().strokeBorder(AngularGradient(colors: OP.C.spectrum + [OP.C.spectrum[0]], center: .center), lineWidth: 3) }
                        VStack(alignment: .leading, spacing: OP.S.xxs) {
                            Text(u.chosenName?.nilIfEmpty ?? u.displayName).font(OP.F.h2)
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("mylife.name")
                            if let p = u.pronouns, !p.isEmpty { Text(p).font(OP.F.sub).foregroundStyle(OP.C.sub) }
                            if let e = u.email {
                                // Named, so VoiceOver announces what the address is (the audit found the bare address not human-readable).
                                Text(e).font(OP.F.caption).foregroundStyle(OP.C.sub)
                                    .accessibilityLabel("\(L("auth.email")): \(e)")
                                    .accessibilityIdentifier("mylife.email")
                            }
                        }
                    }
                    VStack(spacing: OP.S.xs) {
                        TileRow {
                            tile(.rsvps, L("mylife.rsvps"), "ticket.fill", id: "mylife.rsvps")
                            tile(.saved, L("mylife.saved"), "bookmark.fill", id: "mylife.saved")
                        }
                        TileRow {
                            tile(.plans, L("mylife.plans"), "map.fill", id: "mylife.plans")
                            tile(.passport, L("passport.title"), "book.closed.fill", id: "mylife.passport")
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: OP.S.xs, leading: 0, bottom: OP.S.xs, trailing: 0))
                .listRowSeparator(.hidden)
                if !invites.isEmpty {
                    Section {
                        ForEach(invites) { inv in inviteRow(inv) }
                        if let inviteError { InlineError(error: inviteError) }
                    } header: { ListSectionHeader(title: L("org.invites.title")) }
                }
                Section {
                    row(.inbox, L("tab.inbox"), "tray", id: "mylife.inbox")
                    row(.capture(nil), L("capture.navTitle"), "link.badge.plus", id: "mylife.capture")
                    row(.workflows, L("workflows.title"), "sparkles.rectangle.stack", id: "mylife.workflows")
                    row(.follows, L("me.profile.follows"), "heart", id: "mylife.follows")
                    NavigationLink(value: Route.notifications) {
                        Label(L("mylife.notifications"), systemImage: "bell")
                            .badge(u.unreadNotifications ?? 0)
                    }
                    .frame(minHeight: OP.S.touch)
                    .accessibilityIdentifier("mylife.notifications")
                } header: { ListSectionHeader(title: L("mylife.activity")) }
                Section {
                    row(.posterIntake, L("intake.title"), "doc.viewfinder", id: "mylife.posterIntake")
                    Button { safari = IdentifiableURL(url: app.environment.web("/organize")) } label: {
                        Label(L("intake.openStudio"), systemImage: "safari")
                    }
                    .frame(minHeight: OP.S.touch)
                    .accessibilityHint(L("a11y.opensWebsite"))
                } header: { ListSectionHeader(title: L("mylife.organize")) }
                Section {
                    row(.profile, L("mylife.profile"), "person.text.rectangle", id: "mylife.profile")
                    row(.privacy, L("mylife.privacy"), "lock.shield", id: "mylife.privacyScreen")
                    Button(role: .destructive) { confirmSignOut = true } label: {
                        Label(L("auth.signOut"), systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    .frame(minHeight: OP.S.touch)
                    .accessibilityIdentifier("mylife.signOut")
                } header: { ListSectionHeader(title: L("mylife.account")) }
            } else {
                Section {
                    PhotoPanel(photo: .pride, minHeight: 280) {
                        Text(L("mylife.signedOut.title")).font(OP.F.hero)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("mylife.signedOut.title")
                        Text(L("mylife.signedOut.message")).font(OP.F.body)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("mylife.signedOut.message")
                            .padding(.bottom, OP.S.s)
                        Button(L("auth.signIn")) { app.presentSignIn() }.buttonStyle(.opPrimary)
                            .accessibilityIdentifier("mylife.signIn")
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            Section {
                Button(L("legal.privacy")) { safari = IdentifiableURL(url: app.environment.web("/privacy")) }.frame(minHeight: OP.S.touch)
                    .accessibilityIdentifier("mylife.privacy")
                Button(L("legal.terms")) { safari = IdentifiableURL(url: app.environment.web("/terms")) }.frame(minHeight: OP.S.touch)
                    .accessibilityIdentifier("mylife.terms")
                Text(L("mylife.notDating")).font(OP.F.caption).foregroundStyle(OP.C.sub)
                #if DEBUG
                if app.environment != .production {
                    Text("API: \(app.environment.baseURL.host ?? "")").font(OP.F.caption).foregroundStyle(OP.C.sub)
                }
                #endif
            } header: { ListSectionHeader(title: L("mylife.about")) }
        }
        .opReadableListWidth()
        .navigationTitle(L("tab.myLife"))
        .task(id: app.sessionEpoch) { await refresh() }
        .refreshable { await refresh() }
        .safariSheet($safari)
        .alert(info ?? "", isPresented: Binding(get: { info != nil }, set: { if !$0 { info = nil } })) { Button(L("common.ok"), role: .cancel) {} }
        .confirmationDialog(L("auth.signOut.confirm"), isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button(L("auth.signOut"), role: .destructive) { Task { await app.signOut() } }
                .accessibilityIdentifier("mylife.signOut.confirm")
        }
    }

    private func inviteRow(_ inv: OrgInvite) -> some View {
        VStack(alignment: .leading, spacing: OP.S.s) {
            Text(Lf("org.invites.line %@ %@ %@", inv.invitedBy?.nilIfEmpty ?? L("org.invites.someone"), inv.orgName, OrgInvite.roleLabel(inv.role)))
                .font(OP.F.body)
            HStack(spacing: OP.S.s) {
                Button { Task { await respond(inv, accept: true) } } label: {
                    if inviteBusy == inv.id { ProgressView().tint(OP.C.onAccent) } else { Text(L("org.invites.accept")) }
                }
                .buttonStyle(.opPrimary)
                .accessibilityLabel(Lf("org.invites.accept.a11y %@", inv.orgName))
                Button(L("org.invites.decline")) { Task { await respond(inv, accept: false) } }
                    .buttonStyle(.opSecondary)
                    .accessibilityLabel(Lf("org.invites.decline.a11y %@", inv.orgName))
            }
            .disabled(inviteBusy != nil)
        }
        .padding(.vertical, OP.S.xs)
        .accessibilityIdentifier("mylife.invite")
    }

    private func refresh() async {
        await app.refreshUser()
        guard app.isSignedIn else { invites = []; return }
        do { invites = try await app.api.orgInvites() }
        catch is CancellationError {}
        catch { invites = [] } // The section is optional; a failed load leaves the screen usable.
    }

    private func respond(_ inv: OrgInvite, accept: Bool) async {
        inviteBusy = inv.id; inviteError = nil
        defer { inviteBusy = nil }
        do {
            _ = try await app.api.respondToOrgInvite(inv.id, accept: accept)
            invites.removeAll { $0.id == inv.id }
            info = accept ? L("org.invites.joined") : L("org.invites.declined")
            if accept { await app.refreshUser() }
        } catch {
            inviteError = error.asAPIError
            // Expired or already-answered invitations are gone on the server too.
            if error.asAPIError == .notFound { invites.removeAll { $0.id == inv.id } }
        }
    }

    /// Inside a list every tile needs its own tap, so these are buttons and not links.
    private func tile(_ r: Route, _ title: String, _ icon: String, id: String) -> some View {
        Button { app.push(r) } label: { ActionTile(title: title, symbol: icon) }
            .accessibilityIdentifier(id)
    }

    private func row(_ r: Route, _ title: String, _ icon: String, id: String) -> some View {
        NavigationLink(value: r) { Label(title, systemImage: icon) }.frame(minHeight: OP.S.touch)
            .accessibilityIdentifier(id)
    }
}

/// Wraps a member-only screen: signed-out users see the honest "sign in" state, not an empty list.
struct MemberOnly<Content: View>: View {
    @Environment(AppModel.self) private var app
    @ViewBuilder var content: () -> Content
    var body: some View {
        if app.isSignedIn { content() } else { ErrorStateView(error: .unauthorized) }
    }
}

struct RSVPsScreen: View {
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<[Event]> = .idle
    var body: some View {
        MemberOnly {
            ScrollView {
                StateSwitch(state: state, isEmpty: { $0.isEmpty }, emptyTitle: L("rsvps.empty.title"),
                            emptyMessage: L("rsvps.empty.message"), emptyIcon: "calendar", retry: load) { list in
                    LazyVStack(spacing: OP.S.s) {
                        ForEach(list) { e in
                            NavigationLink(value: Route.event(e.slug)) {
                                VStack(alignment: .leading, spacing: OP.S.xxs) {
                                    if e.rsvp == "waitlist" { Badge(text: L("rsvp.waitlist"), tone: .warning) }
                                    EventRow(event: e)
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                }
                .padding(OP.S.gutter)
            }
            .background(OP.C.bg2)
            .task(id: app.sessionEpoch) { await load() }
            .refreshable { await load() }
        }
        .navigationTitle(L("mylife.rsvps"))
    }
    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.calendar().filter { $0.rsvp == "going" || $0.rsvp == "waitlist" }) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }
}

struct SavedScreen: View {
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<SavedResponse> = .idle
    var body: some View {
        MemberOnly {
            ScrollView {
                NavigationLink { PrivateSearchScreen().id(app.sessionEpoch) } label: {
                    Label(L("watch.sectionTitle"), systemImage: "bell").frame(minHeight: OP.S.touch)
                }
                StateSwitch(state: state, isEmpty: { $0.events.isEmpty && $0.organizations.isEmpty && $0.news.isEmpty && $0.resources.isEmpty },
                            emptyTitle: L("saved.empty.title"), emptyMessage: L("saved.empty.message"), emptyIcon: "bookmark", retry: load) { s in
                    VStack(alignment: .leading, spacing: OP.S.s) {
                        if !s.events.isEmpty {
                            SectionHeader(title: L("saved.events"))
                            ForEach(s.events) { e in NavigationLink(value: Route.event(e.slug)) { EventRow(event: e) }.buttonStyle(.opPress) }
                        }
                        if !s.organizations.isEmpty {
                            SectionHeader(title: L("discover.organizations"))
                            ForEach(s.organizations) { o in NavigationLink(value: Route.organization(o.slug ?? o.id)) { OrgRow(org: o).opCard() }.buttonStyle(.plain) }
                        }
                        if !s.news.isEmpty {
                            SectionHeader(title: L("tab.news"))
                            ForEach(s.news) { n in NavigationLink(value: Route.news(n.id)) { NewsRow(item: n) }.buttonStyle(.plain) }
                        }
                        if !s.resources.isEmpty {
                            SectionHeader(title: L("discover.resources"))
                            ForEach(s.resources) { r in Text(r.name).font(OP.F.headline).opCard() }
                        }
                    }
                }
                .padding(OP.S.gutter)
            }
            .background(OP.C.bg2)
            .task(id: app.sessionEpoch) { await load() }
            .refreshable { await load() }
        }
        .navigationTitle(L("mylife.saved"))
    }
    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.saved()) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }
}

struct PlansScreen: View {
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<[Plan]> = .idle
    var body: some View {
        MemberOnly {
            ScrollView {
                StateSwitch(state: state, isEmpty: { $0.isEmpty }, emptyTitle: L("plans.empty.title"),
                            emptyMessage: L("plans.empty.message"), emptyIcon: "list.bullet.rectangle", retry: load) { plans in
                    LazyVStack(alignment: .leading, spacing: OP.S.m) {
                        ForEach(plans) { p in
                            VStack(alignment: .leading, spacing: OP.S.xs) {
                                NavigationLink(value: Route.plan(p.id)) {
                                    HStack {
                                        Text(p.title).font(OP.F.h3).foregroundStyle(OP.C.ink).multilineTextAlignment(.leading)
                                        if p.byAssistant == true { Badge(text: L("plans.byConcierge"), systemImage: "sparkles", tone: .accent) }
                                        Spacer()
                                        Image(systemName: "chevron.right").foregroundStyle(OP.C.sub).accessibilityHidden(true)
                                    }
                                    .frame(minHeight: OP.S.touch)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint(L("plan.open.hint"))
                                if let d = OPJSON.date(p.startsOn) { Text(L10n.day(d)).font(OP.F.sub).foregroundStyle(OP.C.sub) }
                                if let n = p.notes, !n.isEmpty { Text(n).font(OP.F.sub) }
                                ForEach(p.events ?? []) { e in
                                    NavigationLink(value: Route.event(e.slug)) {
                                        Label("\(e.title) · \(L10n.dateTime(e.startDate, tz: e.timezone))", systemImage: "calendar").font(OP.F.sub)
                                            .frame(minHeight: OP.S.touch, alignment: .leading)
                                    }.buttonStyle(.plain)
                                }
                                if let m = p.members, !m.isEmpty {
                                    Text(m.compactMap { $0.displayName }.joined(separator: ", ")).font(OP.F.caption).foregroundStyle(OP.C.sub)
                                }
                            }.opCard()
                        }
                    }
                }
                .padding(OP.S.gutter)
            }
            .background(OP.C.bg2)
            .task(id: app.sessionEpoch) { await load() }
            .refreshable { await load() }
        }
        .navigationTitle(L("mylife.plans"))
    }
    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.plans()) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }
}

struct NotificationsScreen: View {
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<[AppNotification]> = .idle
    @State private var filters = HistoryFilter()
    @State private var plans: [HistoryPlan] = []
    @State private var request = UUID()
    var body: some View {
        MemberOnly {
            List {
                Section {
                    Picker(L("history.category"), selection: $filters.category) {
                        ForEach(HistoryFilter.categories, id: \.self) { key in Text(Lk("history", key)).tag(key) }
                    }
                    if filters.category == "plans" {
                        Picker(L("history.plan"), selection: $filters.planId) {
                            Text(L("history.all")).tag("")
                            ForEach(plans) { plan in Text(plan.title).tag(plan.id) }
                        }
                    }
                    Toggle(L("notifications.unread"), isOn: $filters.unread)
                    NavigationLink(L("quiet.title")) { QuietHoursScreen(epoch: app.sessionEpoch) }
                }
                StateSwitch(state: state, isEmpty: { $0.isEmpty }, emptyTitle: L("notifications.empty"), emptyIcon: "bell", retry: load) { list in
                    ForEach(list) { n in
                        if n.kind == "plan.event_changed" {
                            if let plan = plans.first(where: { $0.id == n.payload?["planId"]?.stringValue }) {
                                NavigationLink(value: Route.plan(plan.id)) {
                                    VStack(alignment: .leading) {
                                        Text(L(n.payload?["change"]?.stringValue == "cancelled" ? "event.cancelled" : "swap.changed"))
                                        Text(n.payload?["title"]?.stringValue ?? plan.title)
                                        Text(L10n.relative(n.createdAt)).font(OP.F.caption).foregroundStyle(OP.C.sub)
                                    }
                                }.accessibilityValue(n.readAt == nil ? L("notifications.unread") : "")
                            } else { Text(L("swap.unavailable")) }
                        } else if n.kind == "saved_search.match" || n.kind == "event.series_update" {
                            NavigationLink {
                                if n.kind == "event.series_update" {
                                    SeriesUpdatesScreen(payload: n.payload).id(app.sessionEpoch)
                                } else {
                                    PrivateSearchScreen(requested: n.payload?["searchId"]?.stringValue).id(app.sessionEpoch)
                                }
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(Self.text(n)).fixedSize(horizontal: false, vertical: true)
                                    Text(L10n.relative(n.createdAt)).font(OP.F.caption).foregroundStyle(OP.C.sub)
                                }
                            }.accessibilityValue(n.readAt == nil ? L("notifications.unread") : "")
                        } else {
                        HStack(alignment: .top, spacing: OP.S.s) {
                            Circle().fill(n.readAt == nil ? OP.C.accent : Color.clear).frame(width: 8, height: 8).padding(.top, 6)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: OP.S.xxs) {
                                Text(Self.text(n)).font(OP.F.body)
                                Text(L10n.relative(n.createdAt)).font(OP.F.caption).foregroundStyle(OP.C.sub)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityValue(n.readAt == nil ? L("notifications.unread") : "")
                        }
                    }
                }
            }
            .opReadableListWidth()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    // Icon only, so the screen title is not truncated beside it at large text sizes; the label is
                    // still read by VoiceOver and shown by the Large Content Viewer.
                        if filters == HistoryFilter() {
                        Button { Task { try? await app.api.markNotificationsRead(); await load(); await app.refreshUser() } } label: {
                            Label(L("notifications.markRead"), systemImage: "checkmark.circle")
                        }
                        .labelStyle(.iconOnly)
                    .accessibilityIdentifier("notifications.markRead")
                    }
                }
            }
            .task(id: filters) { await load() }
            .refreshable { await load() }
        }
        .navigationTitle(L("mylife.notifications"))
    }

    static func text(_ n: AppNotification) -> String {
        let p = { (k: String) in n.payload?[k]?.stringValue ?? "" }
        switch n.kind {
        case "saved_search.match": return L("watch.notice")
        case "event.series_update": return L("series.notice")
        case "volunteer.message": return Lf("notif.volunteer.message %@ %@", p("title"), p("body"))
        case "volunteer.shift_changed": return Lf("notif.volunteer.shift_changed %@", p("title"))
        case "org.invited": return Lf("notif.org.invited %@ %@", p("title"), OrgInvite.roleLabel(p("role")))
        case "org.invite_accepted": return Lf("notif.org.invite_accepted %@ %@", p("from"), OrgInvite.roleLabel(p("role")))
        default: break
        }
        let detail = n.payload?["title"]?.stringValue ?? n.payload?["group"]?.stringValue ?? ""
        let key = "notif.\(n.kind)"
        let base = L(key)
        let label = base == key ? n.kind : base
        return detail.isEmpty ? label : "\(label): \(detail)"
    }

    private func load() async {
        let epoch = app.sessionEpoch, token = UUID(), selected = filters
        request = token
        state = .loading
        do {
            let response = try await app.api.history(selected)
            guard !Task.isCancelled, request == token, filters == selected, app.sessionEpoch == epoch else { return }
            plans = response.plans ?? []
            if !selected.planId.isEmpty && (selected.category != "plans" || !plans.contains { $0.id == selected.planId }) {
                filters.planId = ""
                return
            }
            state = .loaded(response.notifications)
        } catch {
            guard !Task.isCancelled, request == token, filters == selected, app.sessionEpoch == epoch else { return }
            plans = []
            filters.planId = ""
            state = .failed(error.asAPIError)
        }
    }
}

private struct SeriesUpdatesScreen: View {
    @Environment(AppModel.self) private var app
    let payload: JSONValue?
    @State private var state: LoadState<[SeriesUpdate]> = .idle

    var body: some View {
        MemberOnly {
            List {
                StateSwitch(state: state, isEmpty: { $0.isEmpty }, emptyTitle: L("series.noUpdates"),
                            emptyIcon: "calendar", retry: load) { dates in
                    ForEach(dates) { date in
                        NavigationLink(value: Route.event(date.slug)) {
                            VStack(alignment: .leading, spacing: OP.S.xs) {
                                Text(date.title).font(OP.F.bodyBold)
                                if let start = OPJSON.date(date.startsAt) {
                                    Text(L10n.occurrence(start, tz: date.timezone, allDay: date.allDay == true))
                                }
                                if date.status == "cancelled" {
                                    Label(L("event.cancelled"), systemImage: "calendar.badge.exclamationmark")
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .opReadableListWidth()
            .task(id: app.sessionEpoch) { await load() }
            .refreshable { await load() }
        }.navigationTitle(L("series.updates"))
    }

    private func load() async {
        let epoch = app.sessionEpoch
        state = .loading
        do {
            let dates = try await app.api.seriesUpdates(payload)
            guard !Task.isCancelled, epoch == app.sessionEpoch else { return }
            state = .loaded(dates)
        } catch {
            guard !Task.isCancelled, epoch == app.sessionEpoch else { return }
            state = .failed(error.asAPIError)
        }
    }
}
