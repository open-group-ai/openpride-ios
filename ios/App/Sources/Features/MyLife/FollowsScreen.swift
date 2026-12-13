import SwiftUI

/// What the member follows (GET /api/v1/me/follows): cities, topics and organisations, each removable.
/// Follows only shape "For you" and the optional digest; nothing is inferred.
struct FollowsScreen: View {
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<FollowsResponse> = .idle
    @State private var busy: String?
    @State private var error: APIError?

    var body: some View {
        MemberOnly {
            List {
                switch state {
                case .idle, .loading: LoadingView()
                case .failed(let e): ErrorStateView(error: e, retry: load)
                case .loaded(let f): content(f)
                }
            }
            .opReadableListWidth()
            .task(id: "\(app.sessionEpoch)-\(app.followsEpoch)") { await load() }
            .refreshable { await load() }
        }
        .navigationTitle(L("me.profile.follows"))
    }

    @ViewBuilder private func content(_ f: FollowsResponse) -> some View {
        Section {
            Text(L("home.forYouHint")).font(OP.F.sub).foregroundStyle(OP.C.sub)

            if let error { InlineError(error: error) }
        }
        PrivateSeriesSection(otherFollowsEmpty: f.isEmpty)
            .id(app.sessionEpoch)
        if !f.cities.isEmpty {
            FormSection(L("follows.cities")) {
                ForEach(f.cities) { c in
                    row(c.name, route: .city(c.slug), key: "city:\(c.slug)") { try await app.api.setTopicFollow(.city, key: c.slug, following: false) }
                }
            }
        }
        Section {
            CategoryChips(selected: Set(f.categories), disabled: busy != nil) { c, on in Task { await toggleTopic(c, on) } }
        } header: { FormHeader(L("welcome.topics")) } footer: { FormFooter(L("welcome.topicsHint")) }
        if !f.organizations.isEmpty {
            FormSection(L("discover.organizations")) {
                ForEach(f.organizations) { o in
                    row(o.name, route: .organization(o.slug ?? o.id), key: "org:\(o.id)") { try await app.api.setFollow(orgId: o.id, following: false) }
                }
            }
        }
        Section {
            Button { app.showWelcome = true } label: { Label(L("home.editFollows"), systemImage: "slider.horizontal.3") }
                .frame(minHeight: OP.S.touch)
                .accessibilityIdentifier("follows.edit")
        }
    }

    private func row(_ name: String, route: Route, key: String, unfollow: @escaping () async throws -> Bool) -> some View {
        HStack(spacing: OP.S.s) {
            NavigationLink(value: route) { Text(name).font(OP.F.bodyBold) }
            Button {
                Task { await run(key) { _ = try await unfollow() } }
            } label: {
                // The 44pt frame is inside the label: a borderless button in a list row only hit-tests its label.
                SwiftUI.Group {
                    if busy == key { ProgressView() } else { Image(systemName: "xmark.circle.fill").foregroundStyle(OP.C.sub) }
                }
                .frame(minWidth: OP.S.touch, minHeight: OP.S.touch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(busy != nil)
            .accessibilityLabel(Lf("me.profile.unfollow %@", name))
        }
    }

    private func toggleTopic(_ c: String, _ on: Bool) async {
        await run("cat:\(c)") { _ = try await app.api.setTopicFollow(.category, key: c, following: on) }
    }

    private func run(_ key: String, _ op: () async throws -> Void) async {
        busy = key; error = nil
        defer { busy = nil }
        do {
            try await op()
            app.followsDidChange() // reloads this list and "For you"
        } catch is CancellationError {
        } catch { self.error = error.asAPIError }
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.follows()) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }
}

private struct PrivateSeriesSection: View {
    let otherFollowsEmpty: Bool
    @Environment(AppModel.self) private var app
    @State private var rows: [FollowedSeries] = []
    @State private var cursor: String?
    @State private var busy = false
    @State private var error: APIError?

    var body: some View {
        FormSection(L("series.followed")) {
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: OP.S.s) {
                    Text(row.title).font(OP.F.bodyBold)
                    if let next = row.next, let start = OPJSON.date(next.startsAt) {
                        NavigationLink(value: Route.event(next.slug)) {
                            Text(L10n.occurrence(start, tz: next.timezone, allDay: next.allDay == true))
                        }
                    } else { Text(L("series.noDates")).font(OP.F.sub) }
                    if row.alerts == "in_app" {
                        Button(L(row.muted ? "series.unmute" : "series.mute")) { Task { await change(row, remove: false) } }
                            .accessibilityHint(row.title).frame(minHeight: OP.S.touch)
                    }
                    Button(L("series.stop")) { Task { await change(row, remove: true) } }
                        .accessibilityHint(row.title).frame(minHeight: OP.S.touch)
                }.buttonStyle(.borderless).disabled(busy)
            }
            if busy { LoadingView() }
            else if let error { ErrorStateView(error: error, retry: reload) }
            else if cursor != nil { Button(L("series.more")) { Task { await fetch(reset: false) } } }
            else if rows.isEmpty { Text(L(otherFollowsEmpty ? "me.profile.followsNone" : "series.empty")).font(OP.F.sub) }
        }.task(id: app.followsEpoch) { await reload() }
    }

    private func reload() async { await fetch(reset: true) }

    private func fetch(reset: Bool) async {
        guard !busy else { return }
        let epoch = app.sessionEpoch
        busy = true; error = nil
        defer { busy = false }
        do {
            let page = try await app.api.followedSeries(cursor: reset ? nil : cursor)
            guard epoch == app.sessionEpoch && !Task.isCancelled else { return }
            if reset { rows.removeAll() }
            var seen = Set(rows.map { $0.id })
            rows.append(contentsOf: page.follows.filter { seen.insert($0.id).inserted })
            cursor = page.nextCursor
        } catch is CancellationError {}
        catch { self.error = error.asAPIError }
    }

    private func change(_ row: FollowedSeries, remove: Bool) async {
        guard !busy && app.isSignedIn else { return }
        let epoch = app.sessionEpoch
        busy = true; error = nil
        defer { busy = false }
        do {
            if remove {
                let following = try await app.api.setSeriesFollow(publicId: row.id, following: false)
                if epoch == app.sessionEpoch && !following {
                    rows.removeAll { $0.id == row.id }
                    app.followsDidChange()
                    AccessibilityNotification.Announcement(L("series.stopped")).post()
                }
            } else {
                let muted = try await app.api.setSeriesMuted(row.id, muted: !row.muted)
                if epoch == app.sessionEpoch, let index = rows.firstIndex(where: { $0.id == row.id }) {
                    rows[index].muted = muted
                    AccessibilityNotification.Announcement(L(muted ? "series.muted" : "series.resumed")).post()
                }
            }
        } catch is CancellationError {}
        catch { self.error = error.asAPIError }
    }
}
