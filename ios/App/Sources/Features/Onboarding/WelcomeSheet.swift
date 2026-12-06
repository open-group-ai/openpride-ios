import SwiftUI

/// Optional, skippable onboarding shown once after sign-in (web `/welcome`). Asks only for what improves the next
/// result — a city, topics, accessibility needs and an optional role — and never for sensitive identity data.
struct WelcomeSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var hubs: LoadState<[CityHubSummary]> = .idle
    @State private var city = ""
    @State private var topics: Set<String> = []
    @State private var access: Set<String> = []
    @State private var role = ""
    @State private var busy = false
    @State private var error: APIError?
    @State private var prefilled = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: OP.S.s) {
                        PrideBar()
                        Text(L("welcome.sub")).font(OP.F.body)
                        Label(L("welcome.privacy"), systemImage: "lock.shield").font(OP.F.sub).foregroundStyle(OP.C.sub)
                    }
                    .padding(.vertical, OP.S.xs)
                }
                Section(L("welcome.city")) {
                    switch hubs {
                    case .idle, .loading: ProgressView().frame(maxWidth: .infinity)
                    case .loaded(let list) where list.isEmpty:
                        Text(L("welcome.cityNone")).font(OP.F.sub).foregroundStyle(OP.C.sub)
                    case .loaded(let list):
                        Picker(L("welcome.city"), selection: $city) {
                            Text(L("welcome.cityAny")).tag("")
                            ForEach(list) { Text($0.name).tag($0.slug) }
                        }
                    case .failed:
                        Text(L("welcome.cityNone")).font(OP.F.sub).foregroundStyle(OP.C.sub)
                    }
                }
                Section {
                    CategoryChips(selected: topics) { c, on in if on { topics.insert(c) } else { topics.remove(c) } }
                } header: { Text(L("welcome.topics")) } footer: { Text(L("welcome.topicsHint")) }
                Section {
                    ForEach(Activation.accessibilityNeeds, id: \.self) { n in
                        Toggle(Lk("access.need", n), isOn: Binding(get: { access.contains(n) }, set: { if $0 { access.insert(n) } else { access.remove(n) } }))
                    }
                } header: { Text(L("welcome.access")) } footer: { Text(L("welcome.accessHint")) }
                Section {
                    Picker(L("welcome.role"), selection: $role) {
                        Text(L("welcome.roleNone")).tag("")
                        ForEach(Activation.roles, id: \.self) { Text(L("welcome.roles.\($0)")).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: { Text(L("welcome.role")) } footer: { Text(L("welcome.roleHint")) }
                if let error { Section { InlineError(error: error) } }
                Section {
                    Button { Task { await save() } } label: {
                        if busy { ProgressView().tint(OP.C.onAccent) } else { Text(L("welcome.save")) }
                    }
                    .buttonStyle(.opPrimary)
                    .accessibilityIdentifier("welcome.save")
                    Button(L("welcome.skip")) { Task { await skip() } }
                        .buttonStyle(.opSecondary)
                        .accessibilityIdentifier("welcome.skip")
                }
                .listRowBackground(Color.clear)
                .disabled(busy)
            }
            .navigationTitle(L("welcome.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("welcome.skip")) { Task { await skip() } }.disabled(busy)
                }
            }
        }
        // Skip is the way out, so the choice is always recorded (or explicitly skipped).
        .interactiveDismissDisabled(true)
        .task { await prefill() }
    }

    private func prefill() async {
        guard !prefilled else { return }
        prefilled = true
        if let o = app.user?.onboarding {
            access = Set((o.accessibility ?? []).filter(Activation.accessibilityNeeds.contains))
            role = Activation.roles.contains(o.role ?? "") ? (o.role ?? "") : ""
        }
        hubs = .loading
        async let hubList = app.api.cityHubs()
        async let current = app.api.follows()
        let list = (try? await hubList) ?? []
        hubs = .loaded(list)
        if let f = try? await current {
            topics = Set(f.categories.filter(Activation.categories.contains))
            city = f.cities.first { c in list.contains { $0.slug == c.slug } }?.slug ?? ""
        }
    }

    private func save() async {
        busy = true; error = nil
        defer { busy = false }
        let body = OnboardingBody.choices(citySlug: city, locale: L10n.apiLocale,
                                          categories: Activation.categories.filter(topics.contains),
                                          accessibility: Activation.accessibilityNeeds.filter(access.contains), role: role)
        do {
            if let u = try await app.api.saveOnboarding(body) { app.updateUser(u) }
            app.followsDidChange()
            dismiss()
        } catch {
            self.error = error.asAPIError
        }
    }

    /// Skipping always closes the sheet; if the request fails the sheet may be offered again after the next sign-in.
    private func skip() async {
        busy = true
        if let u = try? await app.api.saveOnboarding(.skip) { app.updateUser(u) }
        busy = false
        dismiss()
    }
}

/// The twelve event categories as toggleable chips.
struct CategoryChips: View {
    let selected: Set<String>
    var disabled = false
    let onChange: (String, Bool) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: OP.S.xs)], alignment: .leading, spacing: OP.S.xs) {
            ForEach(Activation.categories, id: \.self) { c in
                FilterChip(title: L10n.category(c), isOn: Binding(get: { selected.contains(c) }, set: { onChange(c, $0) }))
                    .disabled(disabled)
            }
        }
        .padding(.vertical, OP.S.xs)
    }
}
