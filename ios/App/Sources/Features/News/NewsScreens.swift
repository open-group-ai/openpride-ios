import SwiftUI

enum NewsTopics { static let all = ["rights", "culture", "sports", "community", "health", "politics", "world"] }

struct NewsListScreen: View {
    @Environment(AppModel.self) private var app
    @State private var topic = ""
    @State private var state: LoadState<[NewsItem]> = .idle

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OP.S.m) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: OP.S.xs) {
                        FilterChip(title: L("news.all"), isOn: Binding(get: { topic.isEmpty }, set: { if $0 { topic = "" } }))
                        ForEach(NewsTopics.all, id: \.self) { t in
                            FilterChip(title: L("news.topic.\(t)"), isOn: Binding(get: { topic == t }, set: { topic = $0 ? t : "" }))
                        }
                    }
                }
                StateSwitch(state: state, isEmpty: { $0.isEmpty }, emptyTitle: L("news.empty.title"),
                            emptyMessage: L("news.empty.message"), emptyIcon: "newspaper", retry: load) { items in
                    LazyVStack(spacing: OP.S.s) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, n in
                            NavigationLink(value: Route.news(n.id)) { NewsRow(item: n, lead: i == 0) }.buttonStyle(.opPress)
                        }
                    }
                }
            }
            .padding(OP.S.gutter)
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .background(OP.C.bg2)
        .navigationTitle(L("tab.news"))
        .refreshable { await load() }
        .task(id: topic) { await load() }
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.news(topic: topic)) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }
}

struct NewsRow: View {
    let item: NewsItem
    /// The newest story is larger; the rest show headline and source, with a short preview.
    var lead = false
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Short previews in the list; at accessibility sizes the preview is shown in full
    /// instead of being cut off after a few words.
    private var previewLines: Int? { typeSize.isAccessibilitySize ? nil : lead ? 4 : 2 }
    var body: some View {
        VStack(alignment: .leading, spacing: OP.S.xs) {
            if typeSize.isAccessibilitySize {
                // Stacked at accessibility sizes so the source, badges and date are not squeezed.
                VStack(alignment: .leading, spacing: OP.S.xs) { meta; date }
            } else {
                HStack(spacing: OP.S.xs) { meta; Spacer(); date }
            }
            Text(item.title).font(lead ? OP.F.h1 : OP.F.headline).foregroundStyle(OP.C.ink).multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if let s = item.localizedSummary(locale: L10n.apiLocale), !s.isEmpty {
                Text(s).font(OP.F.sub).foregroundStyle(OP.C.sub).lineLimit(previewLines)
                    .multilineTextAlignment(.leading)
                    .accessibilityIdentifier("news.preview")
                Label(L("news.aiSummary"), systemImage: "sparkles").font(OP.F.caption).foregroundStyle(OP.C.sub)
            } else if let e = item.excerpt, !e.isEmpty {
                Text(e).font(OP.F.sub).foregroundStyle(OP.C.sub).lineLimit(previewLines)
                    .accessibilityIdentifier("news.preview")
            }
        }
        .opCard()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var meta: some View {
        if let source = item.sourceName, !source.isEmpty {
            HStack(spacing: OP.S.xs) {
                InitialsAvatar(name: source, size: 28)
                Text(source).font(OP.F.captionBold).foregroundStyle(OP.C.ink)
            }
        }
        // Plain news needs no label; opinion, press releases and the like do.
        if let k = item.kind, k != "news" { Badge(text: L("news.kind.\(k)")) }
        if item.status == "retracted" { Badge(text: L("news.retracted"), tone: .warning) }
    }

    private var date: some View {
        Text(L10n.relative(item.publishedAt)).font(OP.F.caption).foregroundStyle(OP.C.sub)
    }
}

struct NewsDetailScreen: View {
    let id: String
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<NewsDetailResponse> = .idle
    @State private var safari: IdentifiableURL?
    @State private var showReport = false
    @State private var saved = false

    var body: some View {
        ScrollView {
            StateSwitch(state: state, retry: load) { d in content(d) }
                .padding(OP.S.gutter)
                .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .navigationTitle(L("tab.news"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .safariSheet($safari)
        .sheet(isPresented: $showReport) { ReportSheet(targetKind: "news", targetId: id) }
    }

    @ViewBuilder private func content(_ d: NewsDetailResponse) -> some View {
        let n = d.news
        VStack(alignment: .leading, spacing: OP.S.m) {
            HStack(spacing: OP.S.xs) {
                if let k = n.kind { Badge(text: L("news.kind.\(k)"), tone: .accent) }
                ForEach(n.topics ?? [], id: \.self) { Badge(text: L("news.topic.\($0)")) }
            }
            if n.status == "retracted" {
                Label(L("news.retractedNote"), systemImage: "exclamationmark.triangle").font(OP.F.subBold).foregroundStyle(OP.C.amber)
            }
            Text(n.title).font(OP.F.h1).accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: OP.S.s) {
              InitialsAvatar(name: n.sourceName ?? "", size: 44)
              VStack(alignment: .leading, spacing: OP.S.xxs) {
                Text(n.sourceName ?? "").font(OP.F.subBold).accessibilityLabel(Lf("news.source %@", n.sourceName ?? ""))
                if let owner = n.sourceOwner, !owner.isEmpty { Text(owner).font(OP.F.caption).foregroundStyle(OP.C.sub) }
                if let p = OPJSON.date(n.publishedAt) { Text(L10n.dateTime(p)).font(OP.F.caption).foregroundStyle(OP.C.sub) }
              }
            }
            if let s = n.localizedSummary(locale: L10n.apiLocale), !s.isEmpty {
                VStack(alignment: .leading, spacing: OP.S.xs) {
                    Label(L("news.aiSummary"), systemImage: "sparkles").font(OP.F.captionBold).foregroundStyle(OP.C.accent)
                    Text(s).font(OP.F.body)
                    Text(L("news.aiSummaryNote")).font(OP.F.caption).foregroundStyle(OP.C.sub)
                }
                .padding(OP.S.m)
                .background(OP.C.accentSoft, in: RoundedRectangle(cornerRadius: OP.R.md))
            } else if let e = n.excerpt, !e.isEmpty {
                Text(e).font(OP.F.body)
            }
            if let url = n.url.flatMap(URL.init(string:)) {
                Button { safari = IdentifiableURL(url: url) } label: {
                    Label(L("news.readOriginal"), systemImage: "safari")
                }
                .buttonStyle(.opPrimary)
                .accessibilityHint(L("a11y.opensWebsite"))
            }
            HStack(spacing: OP.S.s) {
                Button { Task { await toggleSave(n) } } label: {
                    Label(saved ? L("event.saved") : L("event.save"), systemImage: saved ? "bookmark.fill" : "bookmark")
                }.buttonStyle(.opSecondary)
                if let url = n.url.flatMap(URL.init(string:)) {
                    ShareLink(item: url) { Label(L("common.share"), systemImage: "square.and.arrow.up") }.buttonStyle(.opSecondary)
                }
            }
            if let c = d.corrections, !c.isEmpty {
                SectionHeader(title: L("news.corrections"))
                ForEach(c, id: \.self) { corr in
                    VStack(alignment: .leading, spacing: OP.S.xxs) {
                        Text(corr.note).font(OP.F.sub)
                        Text(L10n.relative(corr.createdAt)).font(OP.F.caption).foregroundStyle(OP.C.sub)
                    }.opCard()
                }
            }
            if let r = d.related, !r.isEmpty {
                SectionHeader(title: L("news.related"))
                ForEach(r) { item in
                    NavigationLink(value: Route.news(item.id)) {
                        VStack(alignment: .leading, spacing: OP.S.xxs) {
                            Text(item.sourceName ?? "").font(OP.F.captionBold).foregroundStyle(OP.C.accent)
                            Text(item.title).font(OP.F.subBold)
                        }.opCard()
                    }.buttonStyle(.plain)
                }
            }
            Button { showReport = true } label: { Label(L("report.action"), systemImage: "flag").font(OP.F.sub).frame(minHeight: OP.S.touch) }
                .foregroundStyle(OP.C.sub)
        }
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.newsItem(id)) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }

    private func toggleSave(_ n: NewsItem) async {
        guard app.isSignedIn else { app.presentSignIn(); return }
        let want = !saved
        saved = want
        do { saved = try await app.api.setSaved(kind: "news", id: n.id, saved: want) } catch { saved = !want }
    }
}
