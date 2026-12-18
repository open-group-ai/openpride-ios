import SwiftUI

struct WatchLink: View {
    @Environment(AppModel.self) private var app
    let scope: WatchScope
    /// Filled "Alert me" button for empty states; the plain link elsewhere.
    var prominent = false
    var body: some View {
        if prominent {
            Group {
                if app.isSignedIn {
                    NavigationLink { PrivateSearchScreen(initial: scope).id(app.sessionEpoch) } label: { prominentLabel }
                } else {
                    Button { app.presentSignIn() } label: { prominentLabel }
                }
            }
            .buttonStyle(.plain)
        } else if app.isSignedIn {
            NavigationLink { PrivateSearchScreen(initial: scope).id(app.sessionEpoch) } label: {
                Label(L("watch.new"), systemImage: "bell").frame(minHeight: OP.S.touch)
            }
        } else {
            Button { app.presentSignIn() } label: { Label(L("watch.new"), systemImage: "person.crop.circle") }
                .frame(minHeight: OP.S.touch)
        }
    }

    private var prominentLabel: some View {
        Label(L("watch.alertMe"), systemImage: "bell.fill")
            .font(OP.F.subBold)
            .foregroundStyle(OP.C.onAccent)
            .padding(.horizontal, OP.S.m)
            .frame(minHeight: OP.S.touch)
            .background(OP.C.accent, in: Capsule())
    }
}

struct PrivateSearchScreen: View {
    @Environment(AppModel.self) private var app
    @State private var searches: [PrivateSearch]?
    @State private var editing: PrivateSearch?
    @State private var draft: WatchScope?
    @State private var selected: String?
    @State private var busy = false
    @State private var loading = false
    @State private var error: APIError?
    @State private var confirmDelete: PrivateSearch?
    @State private var attempt = WatchAttempt()
    private let requested: String?

    init(initial: WatchScope? = nil, requested: String? = nil) {
        _draft = State(initialValue: initial)
        self.requested = requested
    }

    var body: some View {
        MemberOnly {
            List {
                if let error {
                    if error.code == "saved_search_limit" { Text(L("watch.limit")) }
                    else if ["expired", "not_found", "search_changed"].contains(error.code) {
                        Text(L("watch.changed"))
                        Button(L("state.retry")) { Task { await load() } }
                    } else { ErrorStateView(error: error, retry: load) }
                }
                if busy { ProgressView() }
                if let draft {
                    WatchEditor(scope: draft, editing: editing != nil) { fields in
                        Task { await submit(fields) }
                    } cancel: {
                        self.draft = nil; editing = nil; error = nil
                    }
                    .id(editing?.id ?? "new")
                } else {
                    Button(L("watch.new")) { attempt = WatchAttempt(); draft = WatchScope() }
                    if let searches {
                        if searches.isEmpty { Text(L("watch.empty")) }
                        ForEach(searches) { search in row(search) }
                    } else if error == nil { LoadingView() }
                }
            }
            .disabled(busy || loading)
            .opReadableListWidth()
            .task(id: app.sessionEpoch) { await load() }
            .refreshable { if !busy { await load() } }
            .confirmationDialog(L("watch.revoke"), isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
                                presenting: confirmDelete) { search in
                Button(L("watch.delete"), role: .destructive) { Task { await remove(search) } }
            }
        }
        .navigationTitle(L("watch.sectionTitle"))
    }

    private func row(_ s: PrivateSearch) -> some View {
        Section {
            WatchSummary(scope: s.scope)
            Text(Lf("watch.expiresOn", L10n.dateTime(OPJSON.date(s.expiresAt)))).font(OP.F.sub)
            if s.status != "expired" {
                NavigationLink { WatchResults(search: s) } label: { Text(L("watch.open")) }
            }
            Button(L("watch.edit")) { editing = s; draft = s.scope; error = nil }
            if s.status != "expired" && s.status != "silent" {
                Button(L(s.status == "paused" ? "watch.resume" : "watch.pause")) {
                    Task { await update(s, ["paused": .bool(s.status != "paused")]) }
                }
            }
            Button(L("watch.extend")) { Task { await update(s, ["expiresInDays": .number(90)]) } }
            Button(L("watch.revoke"), role: .destructive) { confirmDelete = s }
        } header: {
            Label(L("watch.status_" + s.status), systemImage: selected == s.id ? "checkmark.circle" : "bell")
        }
    }

    private func load() async {
        guard !busy, !loading else { return }
        loading = true
        defer { loading = false }
        let epoch = app.sessionEpoch
        do {
            let data = try await app.api.privateSearches()
            guard epoch == app.sessionEpoch, !Task.isCancelled else { return }
            searches = data; error = nil
            if let requested, let i = data.firstIndex(where: { $0.id == requested }) {
                searches = [data[i]] + data.filter { $0.id != requested }
            } else if requested != nil { self.error = .notFound }
        } catch is CancellationError {} catch {
            guard epoch == app.sessionEpoch else { return }
            searches = nil; self.error = error.asAPIError
        }
    }

    private func submit(_ fields: [String: JSONValue]) async {
        if let editing { await update(editing, fields); return }
        let key = attempt.identifier(for: fields)
        await update(nil, fields, key: key)
    }

    private func update(_ s: PrivateSearch?, _ fields: [String: JSONValue], key: String? = nil) async {
        guard !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        let epoch = app.sessionEpoch
        do {
            var body = fields
            if let s { body["revision"] = .number(Double(s.revision)) }
            let result = try await app.api.saveSearch(body, id: s?.id, key: key)
            guard epoch == app.sessionEpoch else { return }
            selected = result.id
            searches = [result] + (searches ?? []).filter { $0.id != result.id }
            draft = nil; editing = nil
        } catch {
            guard epoch == app.sessionEpoch else { return }
            self.error = error.asAPIError
            if ["search_changed", "not_found"].contains(error.asAPIError.code) { draft = nil; editing = nil; searches = nil }
        }
    }

    private func remove(_ s: PrivateSearch) async {
        guard !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            try await app.api.deleteSearch(id: s.id)
            searches?.removeAll { $0.id == s.id }
        } catch { self.error = error.asAPIError }
    }
}

private struct WatchSummary: View {
    let scope: WatchScope
    var body: some View {
        VStack(alignment: .leading, spacing: OP.S.xs) {
            Text(scope.attend == "online" ? L("watch.online") : scope.city ?? L("watch.city")).font(OP.F.headline)
            Text([scope.category.map(L10n.category) ?? L("watch.any"),
                  scope.attend.map { L("attend.format." + $0) } ?? L("watch.any"),
                  scope.free ? L("watch.free") : scope.maxCost.map { "≤ " + $0.formatted(.currency(code: "EUR")) } ?? L("watch.any"),
                  Lf("watch.days", String(scope.windowDays))].joined(separator: " · "))
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct WatchEditor: View {
    @State var scope: WatchScope
    let editing: Bool
    let save: ([String: JSONValue]) -> Void
    let cancel: () -> Void
    @State private var expires = 90
    @State private var cap: String

    init(scope: WatchScope, editing: Bool, save: @escaping ([String: JSONValue]) -> Void, cancel: @escaping () -> Void) {
        _scope = State(initialValue: scope)
        _cap = State(initialValue: scope.maxCost.map { String($0) } ?? "")
        self.editing = editing
        self.save = save
        self.cancel = cancel
    }

    private var budget: Double? { Double(cap.replacingOccurrences(of: ",", with: ".")) }
    private var valid: Bool {
        let name = scope.city?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (scope.attend == "online" || (1...80).contains(name.count)) &&
            (scope.free || cap.isEmpty || budget.map { (0...10000).contains($0) } == true)
    }
    private var proposal: WatchScope {
        var s = scope
        s.city = s.attend == "online" ? nil : s.city?.trimmingCharacters(in: .whitespacesAndNewlines)
        s.maxCost = s.free ? nil : budget
        return s
    }
    var body: some View {
        Section {
            Picker(L("watch.attend"), selection: $scope.attend) {
                Text(L("watch.any")).tag(String?.none)
                ForEach(["in_person", "hybrid", "online"], id: \.self) { v in Text(L("attend.format." + v)).tag(Optional(v)) }
            }
            if scope.attend != "online" {
                TextField(L("watch.city"), text: Binding(get: { scope.city ?? "" }, set: { scope.city = $0 }))
            }
            Picker(L("watch.category"), selection: $scope.category) {
                Text(L("watch.any")).tag(String?.none)
                ForEach(EventCategories.all, id: \.self) { v in Text(L10n.category(v)).tag(Optional(v)) }
            }
            Toggle(L("watch.free"), isOn: $scope.free)
            if !scope.free { TextField(L("watch.cap"), text: $cap).keyboardType(.decimalPad) }
            Picker(L("watch.window"), selection: $scope.windowDays) {
                ForEach([7,14,30,60], id: \.self) { v in Text(Lf("watch.days", String(v))).tag(v) }
            }
            if !editing {
                Picker(L("watch.expires"), selection: $expires) {
                    ForEach([30,90,180], id: \.self) { v in Text(Lf("watch.days", String(v))).tag(v) }
                }
            }
        } header: { Text(L("watch.title")) }
        Section {
            WatchSummary(scope: proposal)
            Text(L("watch.notSaved")).font(OP.F.sub)
            if !editing { Text(L("watch.preview")).font(OP.F.sub) }
            Button(L(editing ? "common.save" : "watch.save")) {
                var body = proposal.fields
                if !editing {
                    body["alerts"] = .string("in_app")
                    body["expiresInDays"] = .number(Double(expires))
                    body["locale"] = .string(L10n.apiLocale)
                    body["timezone"] = .string(TimeZone.current.identifier)
                }
                save(body)
            }.disabled(!valid)
            Button(L("common.cancel"), role: .cancel, action: cancel)
        } header: { Text(L("watch.scope")) }
    }
}

private struct WatchResults: View {
    @Environment(AppModel.self) private var app
    let search: PrivateSearch
    @State private var offset = 0
    @State private var state: LoadState<WatchPage> = .idle
    var body: some View {
        MemberOnly {
            List {
                WatchSummary(scope: search.scope)
                switch state {
                case .idle, .loading: LoadingView()
                case .failed(let e):
                    if ["expired", "not_found", "search_changed"].contains(e.code) { Text(L("watch.changed")) }
                    else { ErrorStateView(error: e, retry: load) }
                case .loaded(let page):
                    if page.events.isEmpty { Text(L("watch.emptyMatches")) }
                    ForEach(page.events) { e in NavigationLink(value: Route.event(e.slug)) { EventCard(event: e) } }
                    if offset > 0 { Button(L("watch.previous")) { offset -= 20 } }
                    if let next = page.nextOffset { Button(L("watch.next")) { offset = next } }
                }
            }
            .task(id: offset) { await load() }
            .refreshable { await load() }
        }.navigationTitle(L("watch.open"))
    }
    private func load() async {
        state = .loading
        do {
            let page = try await app.api.matches(search, offset: offset)
            if !Task.isCancelled { state = .loaded(page) }
        } catch is CancellationError {} catch { state = .failed(error.asAPIError) }
    }
}
