import SwiftUI

/// People the member blocked or muted (GET /api/v1/me/blocks). Each row removes only its own kind.
struct BlocksScreen: View {
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<[BlockEntry]> = .idle
    @State private var busy: String?
    @State private var error: APIError?
    @State private var info: String?
    @State private var safari: IdentifiableURL?

    var body: some View {
        MemberOnly {
            List {
                Section {
                    Text(L("blocks.intro")).font(OP.F.sub).foregroundStyle(OP.C.sub)
                }
                Section {
                    switch state {
                    case .idle, .loading: LoadingView()
                    case .failed(let e): ErrorStateView(error: e, retry: load)
                    case .loaded(let list) where list.isEmpty: empty
                    case .loaded(let list): ForEach(list, id: \.rowId) { row($0) }
                    }
                    if let error { InlineError(error: error) }
                }
            }
            .opReadableListWidth()
            .task(id: app.sessionEpoch) { await load() }
            .refreshable { await load() }
            .safariSheet($safari)
            .alert(info ?? "", isPresented: Binding(get: { info != nil }, set: { if !$0 { info = nil } })) { Button(L("common.ok"), role: .cancel) {} }
        }
        .navigationTitle(L("blocks.title"))
    }

    private var empty: some View {
        VStack(spacing: OP.S.s) {
            EmptyStateView(title: L("blocks.empty"), message: L("blocks.emptyBody"), systemImage: "hand.raised")
            Button(L("legal.privacy")) { safari = IdentifiableURL(url: app.environment.web("/privacy")) }
                .frame(minHeight: OP.S.touch)
        }
        .frame(maxWidth: .infinity)
    }

    private func row(_ b: BlockEntry) -> some View {
        let name = b.displayName?.nilIfEmpty ?? L("blocks.unknownPerson")
        let isMute = b.kind == "mute"
        return HStack(spacing: OP.S.s) {
            VStack(alignment: .leading, spacing: OP.S.xxs) {
                Text(name).font(OP.F.bodyBold)
                Badge(text: Lk("blocks.kind", b.kind), systemImage: isMute ? "speaker.slash" : "hand.raised", tone: isMute ? .neutral : .warning)
            }
            Spacer()
            Button {
                Task { await remove(b) }
            } label: {
                if busy == b.rowId { ProgressView() } else { Text(isMute ? L("blocks.unmute") : L("blocks.unblock")) }
            }
            .buttonStyle(.borderless)
            .frame(minWidth: OP.S.touch, minHeight: OP.S.touch)
            .disabled(busy != nil)
            .accessibilityLabel(Lf(isMute ? "blocks.unmute.a11y %@" : "blocks.unblock.a11y %@", name))
        }
        .accessibilityIdentifier("blocks.row")
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.blocks()) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }

    private func remove(_ b: BlockEntry) async {
        busy = b.rowId; error = nil
        defer { busy = nil }
        do {
            try await app.api.removeBlock(userId: b.id, kind: b.kind)
            if case .loaded(var list) = state {
                list.removeAll { $0.rowId == b.rowId }
                state = .loaded(list)
            }
            info = L("blocks.done")
        } catch { self.error = error.asAPIError }
    }
}
