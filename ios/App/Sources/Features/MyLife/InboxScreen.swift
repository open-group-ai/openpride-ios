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
                                Text([d.startsAt, d.timezone, d.venue, d.price, d.currency, d.accessibility]
                                    .compactMap { $0 }.joined(separator: " · "))
                                if let url = item.sourceUrl.flatMap(URL.init(string:)), url.scheme == "https" {
                                    Link(url.host ?? url.absoluteString, destination: url)
                                }
                                if !d.cancelled {
                                    Button(L("watch.plan")) { Task { await plan(item.id) } }
                                        .frame(minHeight: OP.S.touch)
                                }
                                ShareLink(item: [d.title, d.startsAt, d.venue, item.sourceUrl].compactMap { $0 }.joined(separator: "\n"))
                            }.opCard()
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
