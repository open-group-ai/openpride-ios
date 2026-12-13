import SwiftUI

enum EventCategories {
    static let all = ["pride", "party", "culture", "arts", "sports", "community", "workshop",
                      "volunteering", "family", "wellbeing", "education", "activism"]
}

struct DiscoverScreen: View {
    @Environment(AppModel.self) private var app
    @State private var filters = EventFilters()
    @State private var searchText = ""
    @State private var events: LoadState<[Event]> = .idle
    @State private var cities: [CityCount] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OP.S.m) {
                NavigationLink(value: Route.cities) {
                    HStack(spacing: OP.S.s) {
                        Image(systemName: "building.2.crop.circle").font(.title2).foregroundStyle(OP.C.accent).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("cities.title")).font(OP.F.headline).foregroundStyle(OP.C.ink)
                            Text(L("cities.subtitle")).font(OP.F.caption).foregroundStyle(OP.C.sub).multilineTextAlignment(.leading)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(OP.C.sub).accessibilityHidden(true)
                    }
                    .opCard()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("discover.cities")
                HStack(spacing: OP.S.s) {
                    NavigationLink(value: Route.organizations) { shortcut(L("discover.organizations"), "building.2") }
                    NavigationLink(value: Route.resources) { shortcut(L("discover.resources"), "heart.text.square") }
                }
                .buttonStyle(.plain)
                filterBar
                WatchLink(scope: WatchScope(city: filters.city, category: filters.category.isEmpty ? nil : filters.category, free: filters.free))
                StateSwitch(state: events, isEmpty: { $0.isEmpty }, emptyTitle: L("events.empty.title"),
                            emptyMessage: filters.activeCount > 0 ? L("events.empty.filtered") : L("events.empty.message"),
                            emptyIcon: "calendar", retry: load) { list in
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: OP.S.s)], spacing: OP.S.s) {
                        ForEach(list) { e in
                            NavigationLink(value: Route.event(e.slug)) { EventCard(event: e) }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(OP.S.gutter)
        }
        .background(OP.C.bg2)
        .navigationTitle(L("tab.discover"))
        .searchable(text: $searchText, prompt: L("events.search"))
        .onSubmit(of: .search) { filters.q = searchText }
        .onChange(of: searchText) { _, new in if new.isEmpty { filters.q = "" } }
        .refreshable { await load() }
        .task(id: filters) { await load() }
        .task { cities = (try? await app.api.cities()) ?? [] }
    }

    private func shortcut(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(OP.F.subBold)
            .frame(maxWidth: .infinity, minHeight: OP.S.touch)
            .background(OP.C.card, in: RoundedRectangle(cornerRadius: OP.R.md))
            .overlay(RoundedRectangle(cornerRadius: OP.R.md).stroke(OP.C.line))
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: OP.S.xs) {
                Menu {
                    Button(L("filter.anyCity")) { filters.city = "" }
                    ForEach(cities) { c in Button("\(c.city) (\(c.events ?? 0))") { filters.city = c.city } }
                } label: {
                    menuLabel(filters.city.isEmpty ? L("filter.city") : filters.city, active: !filters.city.isEmpty, icon: "mappin")
                }
                .accessibilityLabel(L("filter.city"))
                Menu {
                    Button(L("filter.anyCategory")) { filters.category = "" }
                    ForEach(EventCategories.all, id: \.self) { c in Button(L10n.category(c)) { filters.category = c } }
                } label: {
                    menuLabel(filters.category.isEmpty ? L("filter.category") : L10n.category(filters.category), active: !filters.category.isEmpty, icon: "square.grid.2x2")
                }
                .accessibilityLabel(L("filter.category"))
                FilterChip(title: L("filter.free"), isOn: $filters.free)
                FilterChip(title: L("filter.family"), isOn: $filters.family)
                FilterChip(title: L("filter.alcoholFree"), isOn: $filters.alcoholFree)
                FilterChip(title: L("filter.accessible"), isOn: $filters.accessible)
            }
        }
    }

    private func menuLabel(_ text: String, active: Bool, icon: String) -> some View {
        Label(text, systemImage: icon)
            .font(OP.F.subBold)
            .foregroundStyle(active ? OP.C.onAccent : OP.C.ink)
            .padding(.horizontal, OP.S.m)
            .frame(minHeight: OP.S.touch)
            .background(active ? OP.C.accent : OP.C.bg2, in: Capsule())
            .overlay(Capsule().stroke(active ? Color.clear : OP.C.line))
    }

    private func load() async {
        if events.value == nil { events = .loading }
        do { events = .loaded(try await app.api.events(filters)) }
        catch is CancellationError { }
        catch { events = .failed(error.asAPIError) }
    }
}
