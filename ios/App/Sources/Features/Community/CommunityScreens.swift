import SwiftUI

struct CommunityScreen: View {
    @Environment(AppModel.self) private var app
    @State private var segment = 0
    @State private var feed: LoadState<[Post]> = .idle

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OP.S.m) {
                SegmentedChoice(label: L("community.section"), selection: $segment,
                                options: [(0, L("community.feed")), (1, L("community.groups"))])
                    .accessibilityIdentifier("community.section")
                if segment == 0 {
                    StateSwitch(state: feed, isEmpty: { $0.isEmpty }, emptyTitle: L("feed.empty.title"),
                                emptyMessage: L("feed.empty.message"), emptyIcon: "bubble.left.and.bubble.right", retry: loadFeed) { posts in
                        LazyVStack(spacing: OP.S.s) {
                            ForEach(posts) { p in PostCard(post: p, showGroup: true, onChange: { Task { await loadFeed() } }).id(p) }
                        }
                    }
                } else {
                    GroupsList()
                }
            }
            .padding(OP.S.gutter)
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .background(OP.C.bg2)
        .navigationTitle(L("tab.community"))
        .refreshable { await loadFeed() }
        .task(id: app.sessionEpoch) { await loadFeed() }
    }

    private func loadFeed() async {
        if feed.value == nil { feed = .loading }
        do { feed = .loaded(try await app.api.feed()) }
        catch is CancellationError {}
        catch { feed = .failed(error.asAPIError) }
    }
}

struct GroupsScreen: View {
    var body: some View {
        ScrollView { GroupsList().padding(OP.S.gutter) }
            .background(OP.C.bg2)
            .navigationTitle(L("community.groups"))
    }
}

struct GroupsList: View {
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<GroupsResponse> = .idle

    var body: some View {
        StateSwitch(state: state, isEmpty: { $0.groups.isEmpty && ($0.mine ?? []).isEmpty }, emptyTitle: L("groups.empty"),
                    emptyIcon: "person.3", retry: load) { r in
            VStack(alignment: .leading, spacing: OP.S.s) {
                if let mine = r.mine, !mine.isEmpty {
                    SectionHeader(title: L("groups.mine"))
                    ForEach(mine) { g in link(g) }
                }
                SectionHeader(title: L("groups.public"))
                ForEach(r.groups) { g in link(g) }
            }
        }
        .task(id: app.sessionEpoch) { await load() }
    }

    private func link(_ g: CommunityGroup) -> some View {
        NavigationLink(value: Route.group(g.slug ?? g.id)) { GroupRow(group: g).opCard() }.buttonStyle(.opPress)
            .accessibilityIdentifier("group.row")
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.groups()) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }
}

struct GroupRow: View {
    let group: CommunityGroup
    /// The group screen shows the whole description; lists preview two lines.
    var fullDescription = false
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: OP.S.xs))
            : AnyLayout(HStackLayout(alignment: .top, spacing: OP.S.s))
        layout {
          InitialsAvatar(name: group.name, size: fullDescription ? 64 : 48)
          VStack(alignment: .leading, spacing: OP.S.xxs) {
            // A column at accessibility sizes, so the name is not broken mid-word beside the badges.
            AdaptiveRow(spacing: OP.S.xs) {
                Text(group.name).font(fullDescription ? OP.F.h2 : OP.F.headline).foregroundStyle(OP.C.ink).multilineTextAlignment(.leading)
                if group.isDemo == true { DemoBadge() }
                if group.visibility == "private" { Image(systemName: "lock").foregroundStyle(OP.C.sub).accessibilityLabel(L("group.private")) }
            }
            if let d = group.description, !d.isEmpty {
                // Shown in full at accessibility sizes (the audit reported the two-line preview as clipped).
                Text(d).font(OP.F.sub).foregroundStyle(OP.C.sub)
                    .multilineTextAlignment(.leading)
                    .lineLimit(fullDescription || typeSize.isAccessibilitySize ? nil : 2)
            }
            HStack(spacing: OP.S.xs) {
                if let m = group.members { Text(Lf("group.members %lld", m)).font(OP.F.caption).foregroundStyle(OP.C.sub) }
                if let c = group.city { Text("· \(c)").font(OP.F.caption).foregroundStyle(OP.C.sub) }
                if let t = group.topic, fullDescription { Badge(text: t) }
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct GroupDetailScreen: View {
    let slug: String
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<GroupDetailResponse> = .idle
    @State private var busy = false
    @State private var actionError: APIError?
    @State private var showComposer = false
    @State private var showReport = false

    var body: some View {
        ScrollView {
            StateSwitch(state: state, retry: load) { d in content(d) }
                .padding(OP.S.gutter)
                .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .background(OP.C.bg2)
        .navigationTitle(state.value?.group.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: app.sessionEpoch) { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $showComposer) {
            if let g = state.value?.group { PostComposer(groupId: g.id) { Task { await load() } } }
        }
        .sheet(isPresented: $showReport) {
            if let g = state.value?.group { ReportSheet(targetKind: "group", targetId: g.id) }
        }
    }

    @ViewBuilder private func content(_ d: GroupDetailResponse) -> some View {
        let active = d.membership?.status == "active"
        let pending = d.membership?.status == "pending"
        VStack(alignment: .leading, spacing: OP.S.m) {
            GroupRow(group: d.group, fullDescription: true).opCard()
                .accessibilityIdentifier("group.detail")
            if let actionError { InlineError(error: actionError) }
            HStack(spacing: OP.S.s) {
                if active {
                    Button(L("group.post")) { showComposer = true }.buttonStyle(.opPrimary)
                    Button(L("group.leave")) { Task { await leave(d.group) } }.buttonStyle(.opSecondary).disabled(busy)
                } else if pending {
                    Label(L("group.pending"), systemImage: "hourglass").font(OP.F.bodyBold).foregroundStyle(OP.C.amber)
                } else {
                    Button(d.group.visibility == "private" ? L("group.requestJoin") : L("group.join")) { Task { await join(d.group) } }
                        .buttonStyle(.opPrimary).disabled(busy)
                }
            }
            if d.canRead == false {
                EmptyStateView(title: L("group.privateTitle"), message: L("group.privateMessage"), systemImage: "lock")
            } else if d.posts.isEmpty {
                EmptyStateView(title: L("group.noPosts"), systemImage: "bubble.left")
            } else {
                ForEach(d.posts) { p in PostCard(post: p, showGroup: false, canInteract: active, onChange: { Task { await load() } }).id(p) }
            }
            Button { showReport = true } label: { Label(L("report.action"), systemImage: "flag").font(OP.F.sub).frame(minHeight: OP.S.touch) }
                .foregroundStyle(OP.C.sub)
        }
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.group(slug)) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }

    private func join(_ g: CommunityGroup) async {
        guard app.isSignedIn else { app.presentSignIn(); return }
        busy = true; actionError = nil; defer { busy = false }
        do { _ = try await app.api.joinGroup(g.id); await load() } catch { actionError = error.asAPIError }
    }

    private func leave(_ g: CommunityGroup) async {
        busy = true; actionError = nil; defer { busy = false }
        do { try await app.api.leaveGroup(g.id); await load() } catch { actionError = error.asAPIError }
    }
}
