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
                // Photo tiles filter by city in one tap (tap again to clear), like the web city cards.
                HStack(spacing: OP.S.s) {
                    cityTile("Lisboa", "/img/lisboa.webp")
                    cityTile("Porto", "/img/porto.webp")
                }
                HStack(alignment: .center, spacing: OP.S.s) {
                    Text(L("discover.photoCredits")).font(.caption2).foregroundStyle(OP.C.sub)
                        .lineLimit(2).minimumScaleFactor(0.8).dynamicTypeSize(...DynamicTypeSize.xLarge)
                    Spacer(minLength: 0)
                    NavigationLink(value: Route.cities) {
                        Text(L("discover.allCities")).font(OP.F.subBold).foregroundStyle(OP.C.accent)
                            .multilineTextAlignment(.trailing)
                            .frame(minWidth: OP.S.touch, minHeight: OP.S.touch, alignment: .trailing)
                            .contentShape(Rectangle())
                    }
                        .accessibilityIdentifier("discover.cities")
                }
                // Side by side when they fit; stacked at large text sizes so labels never break mid-word.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: OP.S.s) { shortcuts }
                    VStack(spacing: OP.S.s) { shortcuts }
                }
                .buttonStyle(.plain)
                filterBar
                if case .loaded(let list) = events, list.isEmpty {
                    emptyCard
                } else {
                    WatchLink(scope: scope)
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

    private var scope: WatchScope {
        WatchScope(city: filters.city, category: filters.category.isEmpty ? nil : filters.category, free: filters.free)
    }

    /// Nothing listed: one card with what happened and one way forward (a private alert, or sign-in first).
    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: OP.S.s) {
            HStack(alignment: .top, spacing: OP.S.s) {
                Image(systemName: "calendar.badge.clock").font(.title3).foregroundStyle(OP.C.onAccent)
                    .frame(width: 44, height: 44).background(OP.C.accent, in: Circle()).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("events.empty.title")).font(OP.F.headline).foregroundStyle(OP.C.ink)
                    Text(filters.activeCount > 0 ? L("events.empty.filtered") : L("events.empty.message"))
                        .font(OP.F.sub).foregroundStyle(OP.C.sub).fixedSize(horizontal: false, vertical: true)
                }
            }
            WatchLink(scope: scope, prominent: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(OP.S.m)
        .background(OP.C.accentSoft, in: RoundedRectangle(cornerRadius: OP.R.lg))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("discover.empty")
    }

    private func cityTile(_ name: String, _ path: String) -> some View {
        let on = filters.city.caseInsensitiveCompare(name) == .orderedSame
        return Button { withAnimation(.snappy) { filters.city = on ? "" : name } } label: {
            Color.clear.frame(height: 116)
                .overlay {
                    AsyncImage(url: app.environment.web(path), transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
                        if let img = phase.image { img.resizable().scaledToFill() } else { OP.C.accentSoft }
                    }
                }
                .overlay { LinearGradient(colors: [.black.opacity(0.72), .clear], startPoint: .bottom, endPoint: .center) }
                .overlay(alignment: .bottomLeading) {
                    // A dark chip keeps the name ≥ 4.5:1 over any part of the photo (sky included).
                    Text(name).font(OP.F.h3).foregroundStyle(.white)
                        .padding(.horizontal, OP.S.s).padding(.vertical, 2)
                        .background(.black.opacity(0.62), in: Capsule())
                        .padding(OP.S.xs)
                }
                .overlay(alignment: .topTrailing) {
                    if on { Image(systemName: "checkmark.circle.fill").font(.title3).symbolRenderingMode(.palette)
                        .foregroundStyle(OP.C.onAccent, OP.C.accent).padding(OP.S.xs).transition(.scale.combined(with: .opacity)) }
                }
                .clipShape(RoundedRectangle(cornerRadius: OP.R.lg))
                .overlay(RoundedRectangle(cornerRadius: OP.R.lg).stroke(on ? OP.C.accent : Color.clear, lineWidth: 3))
                .contentShape(RoundedRectangle(cornerRadius: OP.R.lg))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("discover.city.\(name.lowercased())")
    }

    @ViewBuilder private var shortcuts: some View {
        NavigationLink(value: Route.organizations) { shortcut(L("discover.organizations"), "building.2") }
        NavigationLink(value: Route.resources) { shortcut(L("discover.resources"), "heart.text.square") }
    }

    private func shortcut(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(OP.F.subBold)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, OP.S.s)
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
