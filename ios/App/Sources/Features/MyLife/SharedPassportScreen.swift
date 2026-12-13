import SwiftUI

/// Read-only view of one shared Pride Passport entry, opened from `/passport/shared/:token`.
/// Public: no sign-in, no member identity, no other entries. The token is never stored.
/// A 404 means the owner revoked the link, turned the Passport off, or the token is invalid.
struct SharedPassportScreen: View {
    let token: String
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<SharedPassportEntry> = .idle

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OP.S.m) {
                Label(L("passport.shared.title"), systemImage: "book.closed")
                    .font(OP.F.subBold).foregroundStyle(OP.C.accent)
                switch state {
                case .idle, .loading: LoadingView()
                case .failed(.notFound):
                    EmptyStateView(title: L("passport.shared.gone.title"), message: L("passport.shared.gone.message"), systemImage: "link.badge.plus")
                        .accessibilityIdentifier("passport.shared.gone")
                case .failed(let e): ErrorStateView(error: e, retry: load)
                case .loaded(let e): entry(e)
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(OP.S.gutter)
        }
        .background(OP.C.bg2)
        .navigationTitle(L("passport.shared.nav"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
    }

    private func entry(_ e: SharedPassportEntry) -> some View {
        VStack(alignment: .leading, spacing: OP.S.s) {
            HStack(spacing: OP.S.xs) {
                Badge(text: Lk("passport.kind", e.kind), systemImage: PassportErrors.icon(e.kind), tone: e.kind == "checkin_self" ? .warning : .accent)
                if let d = OPJSON.date(e.occurredOn) {
                    // occurred_on is a calendar day; show it as that day, not shifted by the viewer's time zone.
                    Text(d.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: TimeZone(identifier: "UTC")!)))
                        .font(OP.F.caption).foregroundStyle(OP.C.sub)
                }
            }
            Text(e.title).font(OP.F.h1).accessibilityAddTraits(.isHeader)
            if let b = e.body?.nilIfEmpty { Text(b).font(OP.F.body) }
            if let ref = e.ref {
                if let r = e.refRoute {
                    NavigationLink(value: r) {
                        Label("\(L("passport.shared.relatesTo")) \(ref.name)", systemImage: "arrow.right.circle").font(OP.F.subBold)
                    }
                } else {
                    Text("\(L("passport.shared.relatesTo")) \(ref.name)").font(OP.F.sub)
                }
            }
            if e.isSelfReported {
                Label(L("passport.shared.selfReported"), systemImage: "person.fill.questionmark").font(OP.F.caption).foregroundStyle(OP.C.amber)
            }
            Label(L("passport.shared.privacy"), systemImage: "lock").font(OP.F.caption).foregroundStyle(OP.C.sub)
        }
        .opCard()
        .accessibilityElement(children: .contain)
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.sharedPassportEntry(token: token)) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }
}
