import SwiftUI

/// Lists the member's plans (`GET /api/v1/me/plans`) and adds one event or place to the chosen plan
/// (`POST /api/v1/plans/:id/items`). Shows what the server answered: the created item, or its error.
struct AddToPlanSheet: View {
    enum Kind: String { case event, place }
    let kind: Kind
    let refId: String
    let itemTitle: String
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var plans: LoadState<[Plan]> = .idle
    @State private var addingTo: String?
    @State private var added: Plan?
    @State private var error: APIError?
    @State private var errorPlan: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(itemTitle, systemImage: kind == .event ? "calendar" : "mappin.and.ellipse").font(OP.F.bodyBold)
                } footer: { FormFooter(L("addToPlan.footer")) }
                if let added {
                    Section {
                        Label(Lf("addToPlan.added %@", added.title), systemImage: "checkmark.circle.fill")
                            .font(OP.F.bodyBold).foregroundStyle(OP.C.green)
                            .accessibilityIdentifier("addToPlan.added")
                        Button { openPlan(added) } label: { Label(L("addToPlan.openPlan"), systemImage: "arrow.right.circle") }
                    }
                }
                switch plans {
                case .idle, .loading: LoadingView()
                case .failed(let e): ErrorStateView(error: e, retry: load)
                case .loaded(let list) where list.isEmpty:
                    EmptyStateView(title: L("plans.empty.title"), message: L("addToPlan.empty"), systemImage: "list.bullet.rectangle")
                    Section { Button { openPlans() } label: { Label(L("addToPlan.goToPlans"), systemImage: "list.bullet.rectangle") } }
                case .loaded(let list):
                    FormSection(L("addToPlan.choose")) {
                        ForEach(list) { p in row(p) }
                    }
                }
            }
            .navigationTitle(L("addToPlan.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L("common.done")) { dismiss() } }
            }
            .task { await load() }
            .refreshable { await load() }
        }
    }

    private func row(_ p: Plan) -> some View {
        VStack(alignment: .leading, spacing: OP.S.xxs) {
            Button { Task { await add(to: p) } } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.title).font(OP.F.headline).foregroundStyle(OP.C.ink).multilineTextAlignment(.leading)
                        if let d = OPJSON.date(p.startsOn) { Text(L10n.day(d)).font(OP.F.caption).foregroundStyle(OP.C.sub) }
                    }
                    Spacer()
                    if addingTo == p.id { ProgressView() }
                    else if added?.id == p.id { Image(systemName: "checkmark").foregroundStyle(OP.C.green).accessibilityLabel(L("addToPlan.addedShort")) }
                    else { Image(systemName: "plus.circle").foregroundStyle(OP.C.accent).accessibilityHidden(true) }
                }
                .frame(minHeight: OP.S.touch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(addingTo != nil)
            .accessibilityHint(L("addToPlan.hint"))
            if errorPlan == p.id, let error { InlineError(error: error) }
        }
    }

    private func add(to p: Plan) async {
        addingTo = p.id; error = nil; errorPlan = nil
        defer { addingTo = nil }
        do {
            try await app.api.addPlanItem(planId: p.id, kind: kind.rawValue, refId: refId)
            added = p
        } catch is CancellationError {
        } catch {
            self.error = error.asAPIError
            errorPlan = p.id
        }
    }

    private func openPlan(_ p: Plan) {
        dismiss()
        app.navigate(.route(.plan(p.id)))
    }

    private func openPlans() {
        dismiss()
        app.navigate(.route(.plans))
    }

    private func load() async {
        if plans.value == nil { plans = .loading }
        do { plans = .loaded(try await app.api.plans()) }
        catch is CancellationError {}
        catch { plans = .failed(error.asAPIError) }
    }
}
