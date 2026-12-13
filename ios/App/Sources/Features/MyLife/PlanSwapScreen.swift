import SwiftUI

struct PlanSwapScreen: View {
    let plan: PlanInfo
    let item: PlanItem
    let epoch: Int
    let refresh: () async -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var options: LoadState<[PlanAlternative]> = .idle
    @State private var preview: SwapPreview?
    @State private var issue: APIError?
    @State private var working = false

    var body: some View {
        NavigationStack {
            List {
                if app.sessionEpoch == epoch {
                    Section { Text(item.displayTitle).font(OP.F.headline) }
                    if let issue { Section { InlineError(error: issue) } }
                    if let preview, let r = preview.proposal.replacements.first {
                        Section(L("swap.review")) {
                            facts(r.toTitle, r.toStartsAt, r.toVenueName, r.toCity)
                            if let raw = r.sourceUrl, let url = URL(string: raw), url.scheme == "https" {
                                Link(L("day.source"), destination: url)
                            }
                            if !preview.proposal.conflictsAfter.isEmpty {
                                Label(L("swap.conflict"), systemImage: "exclamationmark.triangle")
                            }
                            Text(L("swap.kept")).font(OP.F.sub)
                            Button(L("swap.confirm")) { Task { await confirm(preview) } }
                            Button(L("swap.back")) { self.preview = nil; issue = nil }
                        }
                    } else {
                        StateSwitch(state: options, isEmpty: { $0.isEmpty }, emptyTitle: L("swap.none"), retry: load) { list in
                            ForEach(list) { event in
                                Section {
                                    facts(event.title, event.startsAt, event.venueName, event.city)
                                    ForEach(event.why, id: \.self) { reason in
                                        Text(Lk("swap", reason)).font(OP.F.caption)
                                    }
                                    NavigationLink(L("swap.details")) { EventDetailScreen(ref: event.slug) }
                                    Button(L("swap.review")) { Task { await select(event) } }
                                }
                            }
                        }
                    }
                    if working { ProgressView() }
                }
            }
            .disabled(working)
            .navigationTitle(L("swap.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(L("common.cancel")) { dismiss() }.disabled(working) }
            .task { await load() }
            .interactiveDismissDisabled(working)
        }
    }

    private func facts(_ title: String, _ time: String, _ venue: String?, _ city: String?) -> some View {
        VStack(alignment: .leading, spacing: OP.S.s) {
            Text(title).font(OP.F.headline)
            if let date = OPJSON.date(time) { Text(L10n.dateTime(date)) }
            Text([venue, city].compactMap { $0 }.joined(separator: ", ").nilIfEmpty ?? L("recovery.unknown"))
        }
    }

    private func load() async {
        guard app.sessionEpoch == epoch else { return }
        options = .loading
        do { options = .loaded(try await app.api.alternatives(plan.id, item: item.id)) }
        catch { options = .failed(error.asAPIError) }
    }

    private func select(_ event: PlanAlternative) async {
        guard !working, epoch == app.sessionEpoch, let revision = plan.revision, let from = item.refId else { return }
        working = true; issue = nil; defer { working = false }
        do {
            let value = try await app.api.previewSwap(plan.id, item: item.id, event: event.id)
            guard value.matches(plan: plan.id, revision: revision, item: item.id, from: from, to: event.id)
            else { throw APIError.conflict("plan_changed") }
            preview = value
        } catch { issue = error.asAPIError }
    }

    private func confirm(_ value: SwapPreview) async {
        guard !working, epoch == app.sessionEpoch, preview?.id == value.id else { return }
        working = true; defer { working = false }
        do {
            try await app.api.confirmSwap(value)
            guard epoch == app.sessionEpoch else { return }
            await refresh()
            dismiss()
        } catch {
            issue = error.asAPIError
            if case .conflict = error.asAPIError { preview = nil; await load() }
        }
    }
}
