import MapKit
import SwiftUI

/// City Graph hubs. Lists registered cities; outside production this includes development data.
struct CitiesScreen: View {
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<[CityHubSummary]> = .idle

    var body: some View {
        ScrollView {
            StateSwitch(state: state, isEmpty: { $0.isEmpty }, emptyTitle: L("cities.empty.title"),
                        emptyMessage: L("cities.empty.message"), emptyIcon: "building.2", retry: load) { hubs in
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: OP.S.s)], spacing: OP.S.s) {
                    ForEach(hubs) { c in
                        NavigationLink(value: Route.city(c.slug)) { CityRow(city: c) }.buttonStyle(.opPress)
                    }
                }
            }
            .padding(OP.S.gutter)
        }
        .accessibilityIdentifier("cities.list")
        .background(OP.C.bg2)
        .navigationTitle(L("cities.title"))
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.cityHubs()) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }
}

private struct CityRow: View {
    let city: CityHubSummary
    var body: some View {
        PhotoPanel(photo: Photo.city(city.name) ?? .pride, minHeight: 150) {
            LaunchBadge(status: city.launchStatus)
            Text(city.name).font(OP.F.h1)
            Text([Lf("cities.upcoming", city.upcomingEvents ?? 0), Lf("cities.places", city.places ?? 0)].joined(separator: " · "))
                .font(OP.F.subBold)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("city.row")
    }
}

/// Pilot/live cities only in production; development hubs are labelled honestly.
struct LaunchBadge: View {
    let status: String?
    var body: some View {
        if let s = status, s != "live" {
            Badge(text: Lk("launch", s), systemImage: s == "pilot" ? "flag" : "hammer", tone: s == "pilot" ? .accent : .warning)
        }
    }
}

// MARK: City hub

struct CityHubScreen: View {
    let slug: String
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<CityHubResponse> = .idle
    @State private var accessible = false
    @State private var showQuality = false
    @State private var showMap = false
    @State private var correction: CityInfo?
    @State private var followingCity: Bool?
    @State private var followBusy = false
    @State private var followError: APIError?

    var body: some View {
        ScrollView {
            StateSwitch(state: state, retry: load) { hub in
                VStack(alignment: .leading, spacing: OP.S.l) {
                    header(hub)
                    FilterChip(title: L("filter.accessible"), isOn: $accessible)
                    section(L("city.thisWeek"), hub.thisWeek.isEmpty ? L("city.thisWeek.empty") : nil) {
                        ForEach(hub.thisWeek) { e in NavigationLink(value: Route.event(e.slug)) { EventRow(event: e) }.buttonStyle(.opPress) }
                    }
                    section(L("city.free"), hub.free.isEmpty ? L("city.free.empty") : nil) {
                        ForEach(hub.free) { e in NavigationLink(value: Route.event(e.slug)) { EventRow(event: e) }.buttonStyle(.opPress) }
                    }
                    section(L("city.places"), hub.places.isEmpty ? L("city.places.empty") : nil) {
                        ForEach(hub.places) { p in NavigationLink(value: Route.place(p.slug)) { PlaceRow(place: p) }.buttonStyle(.plain) }
                    }
                    section(L("discover.organizations"), hub.organizations.isEmpty ? L("city.orgs.empty") : nil) {
                        ForEach(hub.organizations) { o in
                            NavigationLink(value: Route.organization(o.slug ?? o.id)) { HubEntityRow(name: o.name, subtitle: o.kind.map { Lk("orgKind", $0) }, isDemo: o.isDemo, provenance: o.provenance) }
                                .buttonStyle(.plain)
                        }
                    }
                    section(L("discover.resources"), hub.resources.isEmpty ? L("city.resources.empty") : nil) {
                        ForEach(hub.resources) { r in
                            HubResourceRow(resource: r)
                        }
                    }
                    quality(hub)
                    notes(hub.notes)
                    Button { correction = hub.city } label: { Label(L("correction.title"), systemImage: "exclamationmark.bubble") }
                        .buttonStyle(.opSecondary)
                }
                .frame(maxWidth: 900, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .padding(OP.S.gutter)
        }
        .accessibilityIdentifier("city.hub")
        .background(OP.C.bg2)
        .navigationTitle(state.value?.city.name ?? L("cities.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if state.value != nil {
                ToolbarItem(placement: .secondaryAction) {
                    Button { showMap = true } label: { Label(L("city.map"), systemImage: "map") }
                }
            }
        }
        .task(id: accessible) { await load() }
        .task(id: app.sessionEpoch) { await loadFollow() }
        .refreshable { await load(); await loadFollow() }
        .sheet(isPresented: $showQuality) { if let h = state.value { QualitySheet(hub: h) } }
        .sheet(isPresented: $showMap) { CityMapSheet(slug: slug, cityName: state.value?.city.name ?? "", center: state.value?.city) }
        .sheet(item: $correction) { c in CorrectionSheet(entityKind: "city", entityId: c.id, entityName: c.name) }
    }

    private func header(_ hub: CityHubResponse) -> some View {
        VStack(alignment: .leading, spacing: OP.S.s) {
            PhotoPanel(photo: Photo.city(hub.city.name) ?? .pride, minHeight: 200) {
                AdaptiveRow {
                    LaunchBadge(status: hub.city.launchStatus)
                    if hub.city.isDemo == true { DemoBadge() }
                }
                Text(hub.city.name).font(OP.F.hero).accessibilityAddTraits(.isHeader)
                if let c = hub.counts {
                    Text([Lf("city.count.events", c.events ?? 0), Lf("city.count.places", c.places ?? 0)].joined(separator: " · "))
                        .font(OP.F.subBold)
                }
            }
            followButton(hub.city)
            if let followError { InlineError(error: followError) }
        }
    }

    /// How current the listings are. Useful to know, but not before the listings themselves.
    private func quality(_ hub: CityHubResponse) -> some View {
        Button { showQuality = true } label: {
            HStack(spacing: OP.S.s) {
                // Own ring instead of the system accessory gauge, whose dim track made the score fail
                // contrast in dark mode; the button's label already speaks the score.
                let score = hub.quality?.score ?? 0
                ZStack {
                    Circle().stroke(OP.C.line, lineWidth: 5)
                    Circle().trim(from: 0, to: CGFloat(min(max(score, 0), 100)) / 100)
                        .stroke(OP.C.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(score)").font(OP.F.captionBold).foregroundStyle(OP.C.ink).minimumScaleFactor(0.6)
                }
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("city.quality")).font(OP.F.subBold).foregroundStyle(OP.C.ink)
                    Text(freshnessLine(hub.freshness)).font(OP.F.caption).foregroundStyle(OP.C.sub).multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "info.circle").foregroundStyle(OP.C.accent)
            }
            .opCard()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Lf("city.quality.a11y", hub.quality?.score ?? 0))
        .accessibilityHint(L("city.quality.hint"))
    }

    /// Follow / Following (a topic follow). Signed-out members get the sign-in sheet.
    @ViewBuilder private func followButton(_ city: CityInfo) -> some View {
        if !app.isSignedIn {
            Button { app.presentSignIn() } label: { Label(L("cities.followSignIn"), systemImage: "bell") }
                .buttonStyle(.opSecondary)
                .accessibilityIdentifier("city.follow")
        } else {
            let on = followingCity == true
            Button { Task { await toggleFollow(city.slug) } } label: {
                if followBusy { ProgressView() } else { Label(on ? L("cities.following") : L("cities.follow"), systemImage: on ? "bell.fill" : "bell") }
            }
            .buttonStyle(.opSecondary)
            .disabled(followBusy || followingCity == nil)
            .accessibilityAddTraits(on ? [.isSelected] : [])
            .accessibilityIdentifier("city.follow")
        }
    }

    private func loadFollow() async {
        guard app.isSignedIn else { followingCity = nil; return }
        do {
            let f = try await app.api.follows()
            let s = state.value?.city.slug ?? slug
            followingCity = f.cities.contains { $0.slug == s || $0.slug == slug }
        } catch is CancellationError {
        } catch { followingCity = nil }
    }

    private func toggleFollow(_ citySlug: String) async {
        guard app.isSignedIn else { app.presentSignIn(); return }
        followBusy = true; followError = nil
        defer { followBusy = false }
        do {
            followingCity = try await app.api.setTopicFollow(.city, key: citySlug, following: followingCity != true)
            app.followsDidChange()
        } catch { followError = error.asAPIError }
    }

    private func freshnessLine(_ f: CityFreshness?) -> String {
        guard let f else { return L("provenance.unknown") }
        let last = OPJSON.date(f.lastCheckedAt).map { $0.formatted(.relative(presentation: .named)) } ?? L("provenance.unknown")
        return Lf("city.freshness.line", f.fresh ?? 0, (f.stale ?? 0) + (f.unknown ?? 0), last)
    }

    @ViewBuilder private func section<C: View>(_ title: String, _ empty: String?, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: OP.S.s) {
            SectionHeader(title: title)
            if let empty { Text(empty).font(OP.F.sub).foregroundStyle(OP.C.sub).opCard() }
            else { LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: OP.S.s)], spacing: OP.S.s) { content() } }
        }
    }

    @ViewBuilder private func notes(_ n: [String: String]?) -> some View {
        VStack(alignment: .leading, spacing: OP.S.xxs) {
            Label(L("city.notes.hours"), systemImage: "clock.badge.questionmark")
            Label(L("city.notes.accessibility"), systemImage: "figure.roll")
            Label(L("city.notes.safety"), systemImage: "shield.lefthalf.filled")
        }
        .font(OP.F.caption).foregroundStyle(OP.C.sub)
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.cityHub(slug, accessible: accessible)) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }
}

extension CityInfo: Identifiable {}

struct PlaceRow: View {
    let place: Place
    var body: some View {
        HubEntityRow(name: place.name,
                     subtitle: [Lk("placeKind", place.kind), place.neighborhood].compactMap { $0?.nilIfEmpty }.joined(separator: " · "),
                     isDemo: place.isDemo, provenance: place.provenance,
                     extra: place.accessibilityFacts.contains { $0.value } ? L("place.hasAccessibility") : nil)
    }
}

struct HubEntityRow: View {
    let name: String
    let subtitle: String?
    let isDemo: Bool?
    let provenance: Provenance?
    var extra: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: OP.S.xs) {
            Text(name).font(OP.F.headline).foregroundStyle(OP.C.ink).multilineTextAlignment(.leading)
            if let subtitle, !subtitle.isEmpty { Text(subtitle).font(OP.F.sub).foregroundStyle(OP.C.sub) }
            HStack(spacing: OP.S.xs) {
                TrustBadge(status: provenance?.trustStatus)
                if provenance?.freshness != "fresh" { FreshnessBadge(freshness: provenance?.freshness) }
                if isDemo == true { DemoBadge() }
            }
            if let extra { Label(extra, systemImage: "figure.roll").font(OP.F.caption).foregroundStyle(OP.C.sub) }
        }
        .opCard()
        .accessibilityElement(children: .combine)
    }
}

private struct HubResourceRow: View {
    let resource: HubResource
    @State private var safari: IdentifiableURL?
    var body: some View {
        VStack(alignment: .leading, spacing: OP.S.xs) {
            Text(resource.name).font(OP.F.headline)
            if let d = resource.description?.nilIfEmpty { Text(d).font(OP.F.sub).foregroundStyle(OP.C.sub).lineLimit(3) }
            HStack(spacing: OP.S.xs) {
                TrustBadge(status: resource.provenance?.trustStatus)
                if let c = resource.category { Badge(text: Lk("resource.category", c)) }
            }
            if let d = OPJSON.date(resource.lastVerifiedAt ?? resource.provenance?.lastCheckedAt) {
                Text(Lf("resource.lastVerified", L10n.day(d))).font(OP.F.caption).foregroundStyle(OP.C.sub)
            }
            if let s = resource.url, let url = URL(string: s), url.scheme == "https" {
                Button { safari = IdentifiableURL(url: url) } label: { Label(L("resource.open"), systemImage: "arrow.up.right.square") }
                    .font(OP.F.subBold).frame(minHeight: OP.S.touch)
            }
        }
        .opCard()
        .safariSheet($safari)
    }
}

/// How the score is computed: completeness, freshness and source confidence of listings only.
private struct QualitySheet: View {
    let hub: CityHubResponse
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(L("city.quality.explain")).font(OP.F.sub)
                    row(L("city.quality.score"), "\(hub.quality?.score ?? 0)/100")
                    row(L("city.quality.completeness"), pct(hub.quality?.completeness))
                    row(L("city.quality.freshness"), pct(hub.quality?.freshness))
                    row(L("city.quality.sources"), pct(hub.quality?.sourceConfidence))
                    row(L("city.quality.listings"), "\(hub.quality?.listings ?? 0) / \(hub.quality?.minimumListings ?? 0)")
                    if hub.quality?.meetsMinimumDensity == false {
                        Label(L("city.quality.notDense"), systemImage: "exclamationmark.triangle").font(OP.F.sub).foregroundStyle(OP.C.amber)
                    }
                } footer: { FormFooter(L("city.quality.noMembers")) }
                if let f = hub.freshness {
                    FormSection(L("city.freshness")) {
                        row(Lk("freshness", "fresh"), "\(f.fresh ?? 0)")
                        row(Lk("freshness", "aging"), "\(f.aging ?? 0)")
                        row(Lk("freshness", "stale"), "\(f.stale ?? 0)")
                        row(Lk("freshness", "unknown"), "\(f.unknown ?? 0)")
                        if let d = OPJSON.date(f.lastCheckedAt) { row(L("provenance.checked"), L10n.day(d)) }
                    }
                }
            }
            .opReadableListWidth()
            .navigationTitle(L("city.quality"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("common.close")) { dismiss() } } }
        }
    }
    private func pct(_ v: Double?) -> String { v.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "—" }
    private func row(_ k: String, _ v: String) -> some View {
        LabeledContent(k, value: v).font(OP.F.body)
    }
}

/// Public event and venue coordinates only. The member's own location is never requested or shown.
private struct CityMapSheet: View {
    let slug: String
    let cityName: String
    let center: CityInfo?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var state: LoadState<[MapPoint]> = .idle

    var body: some View {
        NavigationStack {
            SwiftUI.Group {
                switch state {
                case .idle, .loading: LoadingView()
                case .failed(let e): ErrorStateView(error: e, retry: load)
                case .loaded(let points):
                    Map(initialPosition: .region(region)) {
                        ForEach(points) { p in
                            Marker(p.name, systemImage: p.kind == "event" ? "calendar" : "mappin", coordinate: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lng))
                                .tint(p.kind == "event" ? OP.C.accent : OP.C.blue)
                        }
                    }
                    .mapControls { MapCompass(); MapScaleView() }
                    .safeAreaInset(edge: .bottom) {
                        VStack(alignment: .leading, spacing: OP.S.xs) {
                            Text(L("city.map.privacy")).font(OP.F.caption).foregroundStyle(OP.C.sub)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: OP.S.xs) {
                                    ForEach(points) { p in
                                        Button { open(p) } label: {
                                            Label(p.name, systemImage: p.kind == "event" ? "calendar" : "mappin").font(OP.F.captionBold)
                                                .padding(.horizontal, OP.S.s).frame(minHeight: OP.S.touch)
                                                .background(OP.C.card, in: Capsule()).overlay(Capsule().stroke(OP.C.line))
                                        }.buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .padding(OP.S.s)
                        .background(.regularMaterial)
                    }
                }
            }
            .navigationTitle(Lf("city.map.title", cityName))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("common.close")) { dismiss() } } }
            .task { await load() }
        }
    }

    private var region: MKCoordinateRegion {
        MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: center?.lat ?? 38.72, longitude: center?.lng ?? -9.14),
                           span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08))
    }

    private func open(_ p: MapPoint) {
        dismiss()
        app.push(p.kind == "event" ? .event(p.slug) : .place(p.slug))
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.cityMap(slug)) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }
}

// MARK: Place detail

struct PlaceDetailScreen: View {
    let slug: String
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<PlaceDetailResponse> = .idle
    @State private var safari: IdentifiableURL?
    @State private var correction = false
    @State private var passportKind: String?
    @State private var passportResult: String?
    @State private var showAddToPlan = false

    var body: some View {
        ScrollView {
            StateSwitch(state: state, retry: load) { d in
                let p = d.place
                VStack(alignment: .leading, spacing: OP.S.l) {
                    VStack(alignment: .leading, spacing: OP.S.xs) {
                        HStack(spacing: OP.S.xs) {
                            if let k = p.kind { Badge(text: Lk("placeKind", k), tone: .accent) }
                            if p.queerOwned == true { Badge(text: L("place.queerOwned"), systemImage: "heart") }
                            if p.isDemo == true { DemoBadge() }
                        }
                        Text(p.name).font(OP.F.h1)
                        if let where_ = [p.neighborhood, p.cityName].compactMap({ $0?.nilIfEmpty }).joined(separator: ", ").nilIfEmpty {
                            Label(where_, systemImage: "mappin.and.ellipse").font(OP.F.sub).foregroundStyle(OP.C.sub)
                        }
                        if let address = p.address?.nilIfEmpty {
                            let parts = address.components(separatedBy: ", ").map { part in
                                part == p.neighborhoodSlug ? (p.neighborhood ?? part) : part
                            }
                            Text(parts.joined(separator: ", ")).font(OP.F.sub).foregroundStyle(OP.C.sub).textSelection(.enabled)
                        }
                        if let desc = p.description?.nilIfEmpty { Text(desc).font(OP.F.body).padding(.top, OP.S.xs) }
                    }
                    ProvenanceView(provenance: p.provenance) { safari = IdentifiableURL(url: $0) }.opCard()
                    accessibility(p)
                    if let langs = p.languages, !langs.isEmpty {
                        Label(Lf("place.languages", L10n.languages(langs)), systemImage: "character.bubble").font(OP.F.sub)
                    }
                    if let w = p.website, let url = URL(string: w), url.scheme == "https" {
                        Button { safari = IdentifiableURL(url: url) } label: { Label(L("place.website"), systemImage: "safari") }.buttonStyle(.opSecondary)
                    }
                    if let events = d.events, !events.isEmpty {
                        SectionHeader(title: L("place.events"))
                        ForEach(events) { e in NavigationLink(value: Route.event(e.slug)) { EventRow(event: e) }.buttonStyle(.opPress) }
                    }
                    if let n = d.neighbours, !n.isEmpty { related(n) }
                    VStack(alignment: .leading, spacing: OP.S.xxs) {
                        Label(L("city.notes.hours"), systemImage: "clock.badge.questionmark")
                        Label(L("city.notes.safety"), systemImage: "shield.lefthalf.filled")
                    }.font(OP.F.caption).foregroundStyle(OP.C.sub)
                    passportActions(p)
                    if app.isSignedIn {
                        Button { showAddToPlan = true } label: { Label(L("addToPlan.action"), systemImage: "list.bullet.rectangle.portrait") }
                            .buttonStyle(.opSecondary)
                            .accessibilityIdentifier("place.addToPlan")
                    }
                    Button { correction = true } label: { Label(L("correction.title"), systemImage: "exclamationmark.bubble") }
                        .buttonStyle(.opSecondary)
                        .accessibilityIdentifier("place.suggestCorrection")
                }
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .padding(OP.S.gutter)
        }
        .background(OP.C.bg2)
        .navigationTitle(state.value?.place.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let p = state.value?.place {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: app.environment.web("/places/\(p.slug)")) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel(L("common.share"))
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .safariSheet($safari)
        .sheet(isPresented: $correction) {
            if let p = state.value?.place { CorrectionSheet(entityKind: "place", entityId: p.id, entityName: p.name) }
        }
        .sheet(isPresented: $showAddToPlan) {
            if let p = state.value?.place { AddToPlanSheet(kind: .place, refId: p.id, itemTitle: p.name) }
        }
        .alert(passportResult ?? "", isPresented: Binding(get: { passportResult != nil }, set: { if !$0 { passportResult = nil } })) {
            Button(L("common.ok"), role: .cancel) {}
        }
        .confirmationDialog(L("passport.checkin.confirm"), isPresented: Binding(get: { passportKind == "checkin_self" }, set: { if !$0 { passportKind = nil } }), titleVisibility: .visible) {
            Button(L("passport.checkin")) { Task { await addToPassport(kind: "checkin_self") } }
        } message: { Text(L("passport.checkin.explain")) }
    }

    @ViewBuilder private func accessibility(_ p: Place) -> some View {
        let facts = p.accessibilityFacts
        VStack(alignment: .leading, spacing: OP.S.xs) {
            SectionHeader(title: L("place.accessibility"))
            if facts.isEmpty {
                Text(L("place.accessibility.none")).font(OP.F.sub).foregroundStyle(OP.C.sub)
            } else {
                ForEach(facts) { f in
                    VStack(alignment: .leading, spacing: 2) {
                        Label(Lk("a11yfeature", f.normalizedFeature) + (f.value ? "" : " — " + L("common.no")),
                              systemImage: f.value ? "checkmark.circle" : "xmark.circle").font(OP.F.subBold)
                        if let e = f.evidence { Text(Lf("place.evidence", e)).font(OP.F.caption).foregroundStyle(OP.C.sub) }
                        if let d = OPJSON.date(f.checkedAt) { Text(Lf("place.checkedAt", L10n.day(d))).font(OP.F.caption).foregroundStyle(OP.C.sub) }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .opCard()
    }

    private func related(_ n: [GraphNeighbour]) -> some View {
        VStack(alignment: .leading, spacing: OP.S.xs) {
            SectionHeader(title: L("place.related"))
            ForEach(n) { g in
                if let route = route(for: g) {
                    NavigationLink(value: route) { relatedLabel(g) }.buttonStyle(.plain)
                } else {
                    relatedLabel(g)
                }
            }
        }
    }

    private func relatedLabel(_ g: GraphNeighbour) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(g.name).font(OP.F.bodyBold).foregroundStyle(OP.C.ink)
                Text(Lk("rel", g.rel)).font(OP.F.caption).foregroundStyle(OP.C.sub)
            }
            Spacer()
        }
        .frame(minHeight: OP.S.touch)
        .opCard()
    }

    private func route(for g: GraphNeighbour) -> Route? {
        guard let s = g.slug else { return nil }
        switch g.kind {
        case "place": return .place(s)
        case "event": return .event(s)
        case "organization": return .organization(s)
        case "city": return .city(s)
        default: return nil
        }
    }

    @ViewBuilder private func passportActions(_ p: Place) -> some View {
        if app.isSignedIn {
            VStack(alignment: .leading, spacing: OP.S.xs) {
                SectionHeader(title: L("passport.title"))
                HStack(spacing: OP.S.s) {
                    Button { Task { await addToPassport(kind: "saved") } } label: { Label(L("passport.save"), systemImage: "bookmark") }
                        .buttonStyle(.opSecondary)
                    Button { passportKind = "checkin_self" } label: { Label(L("passport.checkin"), systemImage: "hand.raised") }
                        .buttonStyle(.opSecondary)
                }
                Text(L("passport.private.note")).font(OP.F.caption).foregroundStyle(OP.C.sub)
            }
        }
    }

    private func addToPassport(kind: String) async {
        guard let p = state.value?.place else { return }
        let today = PassportErrors.localDay(Date())
        do {
            _ = try await app.api.addPassportEntry(PassportEntryBody(kind: kind, title: p.name, body: "", occurredOn: kind == "checkin_self" ? today : nil,
                                                                     refKind: "place", refId: p.id))
            passportResult = L(kind == "checkin_self" ? "passport.checkin.done" : "passport.save.done")
        } catch {
            passportResult = PassportErrors.message(error.asAPIError)
        }
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.place(slug)) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }
}
