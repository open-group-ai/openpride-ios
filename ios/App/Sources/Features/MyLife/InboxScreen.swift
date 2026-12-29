import SwiftUI

private struct InboxResponse: Decodable {
    struct Item: Identifiable, Decodable {
        struct Facts: Decodable {
            let title, venue, startsAt, timezone, price, currency, accessibility: String?
            let cancelled: Bool
        }
        let id: String
        let sourceUrl: String?
        let facts: Facts
    }
    let items: [Item]
}

struct InboxScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scene
    @State private var state: LoadState<[InboxResponse.Item]> = .idle

    var body: some View {
        MemberOnly {
            ScrollView {
                StateSwitch(state: state, isEmpty: { $0.isEmpty }, emptyTitle: L("tab.inbox"),
                            emptyMessage: L("inbox.empty"), emptyIcon: "tray", retry: load) { items in
                    LazyVStack(alignment: .leading) {
                        ForEach(items) { item in
                            VStack(alignment: .leading, spacing: OP.S.s) {
                                let d = item.facts
                                Text(d.title ?? item.sourceUrl ?? L("tab.inbox")).font(OP.F.headline)
                                let when = Self.when(d.startsAt, d.timezone)
                                ForEach(Self.facts(d, when: when), id: \.text) { f in
                                    Label(f.text, systemImage: f.symbol).font(OP.F.sub).foregroundStyle(OP.C.sub)
                                }
                                if let url = item.sourceUrl.flatMap(URL.init(string:)), url.scheme == "https" {
                                    Link(destination: url) { Label(url.host ?? url.absoluteString, systemImage: "link").font(OP.F.subBold) }
                                        .frame(minHeight: OP.S.touch)
                                }
                                AdaptiveRow {
                                    if !d.cancelled {
                                        Button(L("watch.plan")) { Task { await plan(item.id) } }.buttonStyle(.opSecondary)
                                    }
                                    ShareLink(item: [d.title, when, d.venue, item.sourceUrl].compactMap { $0 }.joined(separator: "\n")) {
                                        Label(L("common.share"), systemImage: "square.and.arrow.up")
                                    }
                                    .buttonStyle(.opSecondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .opCard()
                        }
                    }.padding()
                }
            }
            .navigationTitle(L("tab.inbox"))
            .task { await load() }
            .refreshable { await load() }
            .onChange(of: scene) { _, value in if value == .active { Task { await load() } } }
        }
    }

    /// The date in the event's own time zone; words the source gave that are no date stay as they are.
    private static func when(_ value: String?, _ timezone: String?) -> String? {
        guard let value, let date = OPJSON.date(value) else { return value }
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()
        if let zone = timezone.flatMap(TimeZone.init(identifier:)) { style.timeZone = zone }
        return date.formatted(style)
    }

    private static func facts(_ d: InboxResponse.Item.Facts, when: String?) -> [(text: String, symbol: String)] {
        [(when, "calendar"), (d.venue, "mappin.and.ellipse"),
         (d.price.map { [$0, d.currency].compactMap { $0 }.joined(separator: " ") }, "eurosign.circle"),
         (d.accessibility, "figure.roll")]
            .compactMap { f in f.0?.nilIfEmpty.map { ($0, f.1) } }
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do {
            let response: InboxResponse = try await app.api.send(.get, "/api/v1/me/inbox")
            state = .loaded(response.items)
        } catch is CancellationError {} catch { state = .failed(error.asAPIError) }
    }

    private func plan(_ id: String) async {
        struct Receipt: Decodable { let planId: String }
        do {
            let result: Receipt = try await app.api.send(.post, "/api/v1/me/inbox/\(id)/plan", body: [String:String]())
            app.push(.plan(result.planId))
        } catch { state = .failed(error.asAPIError) }
    }
}
