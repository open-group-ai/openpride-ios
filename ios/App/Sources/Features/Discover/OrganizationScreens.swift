import SwiftUI

struct OrganizationsScreen: View {
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<[Organization]> = .idle
    @State private var query = ""

    var body: some View {
        List {
            StateSwitch(state: state, isEmpty: { $0.isEmpty }, emptyTitle: L("orgs.empty"), emptyIcon: "building.2", retry: load) { orgs in
                ForEach(orgs) { o in
                    NavigationLink(value: Route.organization(o.slug ?? o.id)) { OrgRow(org: o) }
                }
            }
            .listRowSeparator(.hidden)
        }
        .opReadableListWidth()
        .listStyle(.plain)
        .navigationTitle(L("discover.organizations"))
        .searchable(text: $query, prompt: L("orgs.search"))
        .onSubmit(of: .search) { Task { await load() } }
        .refreshable { await load() }
        .task { await load() }
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.organizations(q: query)) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }
}

struct OrgRow: View {
    let org: Organization
    var body: some View {
        HStack(spacing: OP.S.s) {
            InitialsAvatar(name: org.name, size: 44)
            VStack(alignment: .leading, spacing: OP.S.xxs) {
                HStack(spacing: OP.S.xs) {
                    Text(org.name).font(OP.F.headline)
                    if org.verification == "verified" { Image(systemName: "checkmark.seal.fill").foregroundStyle(OP.C.accent).accessibilityLabel(L("org.verified")) }
                }
                Text([org.kind.map { L("org.kind.\($0)") }, org.city].compactMap { $0?.nilIfEmpty }.joined(separator: " · "))
                    .font(OP.F.caption).foregroundStyle(OP.C.sub)
                if org.queerOwned == true || org.isDemo == true {
                    Flow {
                        if org.queerOwned == true { Badge(text: L("org.queerOwned"), tone: .accent) }
                        if org.isDemo == true { DemoBadge() }
                    }
                }
            }
        }
        .frame(minHeight: OP.S.touch, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct OrganizationDetailScreen: View {
    let slug: String
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<OrganizationDetailResponse> = .idle
    @State private var following = false
    @State private var actionError: APIError?
    @State private var safari: IdentifiableURL?
    @State private var showReport = false

    var body: some View {
        ScrollView {
            StateSwitch(state: state, retry: load) { d in
                VStack(alignment: .leading, spacing: OP.S.l) {
                    HStack(spacing: OP.S.xs) {
                        if let k = d.organization.kind { Badge(text: L("org.kind.\(k)"), tone: .accent) }
                        if d.organization.isDemo == true { DemoBadge() }
                        if d.organization.verification == "verified" { Badge(text: L("org.verified"), systemImage: "checkmark.seal.fill", tone: .success) }
                    }
                    Text(d.organization.name).font(OP.F.h1).accessibilityAddTraits(.isHeader)
                    if let c = d.organization.city { Label(c, systemImage: "mappin").font(OP.F.sub).foregroundStyle(OP.C.sub) }
                    if let desc = d.organization.description, !desc.isEmpty { Text(desc).font(OP.F.body) }
                    HStack(spacing: OP.S.s) {
                        Button(following ? L("org.following") : L("org.follow")) { Task { await toggleFollow(d.organization) } }
                            .buttonStyle(.opPrimary)
                        if let w = d.organization.website.flatMap(URL.init(string:)) {
                            Button(L("org.website")) { safari = IdentifiableURL(url: w) }.buttonStyle(.opSecondary)
                        }
                    }
                    if let actionError { InlineError(error: actionError) }
                    if let events = d.events, !events.isEmpty {
                        SectionHeader(title: L("org.events"))
                        ForEach(events) { e in NavigationLink(value: Route.event(e.slug)) { EventRow(event: e) }.buttonStyle(.opPress) }
                    }
                    if let groups = d.groups, !groups.isEmpty {
                        SectionHeader(title: L("org.groups"))
                        ForEach(groups) { g in
                            NavigationLink(value: Route.group(g.slug ?? g.id)) { GroupRow(group: g).opCard() }.buttonStyle(.plain)
                        }
                    }
                    Button { showReport = true } label: { Label(L("report.action"), systemImage: "flag").font(OP.F.sub).frame(minHeight: OP.S.touch) }
                        .foregroundStyle(OP.C.sub)
                }
            }
            .padding(OP.S.gutter)
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .navigationTitle(state.value?.organization.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: app.sessionEpoch) { await load() }
        .safariSheet($safari)
        .sheet(isPresented: $showReport) {
            if let o = state.value?.organization { ReportSheet(targetKind: "organization", targetId: o.id) }
        }
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do {
            let d = try await app.api.organization(slug)
            state = .loaded(d); following = d.viewer?.following ?? false
        } catch is CancellationError {
        } catch { state = .failed(error.asAPIError) }
    }

    private func toggleFollow(_ o: Organization) async {
        guard app.isSignedIn else { app.presentSignIn(); return }
        actionError = nil
        do { following = try await app.api.setFollow(orgId: o.id, following: !following) }
        catch { actionError = error.asAPIError }
    }
}

struct ResourcesScreen: View {
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<[Resource]> = .idle
    @State private var safari: IdentifiableURL?

    var body: some View {
        List {
            Section {
                Label(L("resources.emergency"), systemImage: "phone.arrow.up.right").font(OP.F.subBold).foregroundStyle(OP.C.red)
            }
            StateSwitch(state: state, isEmpty: { $0.isEmpty }, emptyTitle: L("resources.empty"), emptyIcon: "heart.text.square", retry: load) { list in
                ForEach(list) { r in
                    Button {
                        if let u = r.url.flatMap(URL.init(string:)) { safari = IdentifiableURL(url: u) }
                    } label: {
                        VStack(alignment: .leading, spacing: OP.S.xxs) {
                            HStack { Text(r.name).font(OP.F.headline); if r.isDemo == true { DemoBadge() } }
                            if let p = r.provider { Text(p).font(OP.F.caption).foregroundStyle(OP.C.sub) }
                            if let d = r.description, !d.isEmpty { Text(d).font(OP.F.sub).lineLimit(3) }
                            HStack(spacing: OP.S.xs) {
                                if let c = r.category { Badge(text: L("resource.category.\(c)"), tone: .accent) }
                                if let g = r.geography { Text(g).font(OP.F.caption).foregroundStyle(OP.C.sub) }
                            }
                            if let v = OPJSON.date(r.lastVerifiedAt) { Text(Lf("resources.verified %@", L10n.day(v))).font(OP.F.caption).foregroundStyle(OP.C.sub) }
                        }
                        .frame(minHeight: OP.S.touch, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(L("a11y.opensWebsite"))
                }
            }
        }
        .opReadableListWidth()
        .navigationTitle(L("discover.resources"))
        .refreshable { await load() }
        .task { await load() }
        .safariSheet($safari)
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.resources()) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }
}
