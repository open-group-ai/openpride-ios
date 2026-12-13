import SwiftUI

/// Pride Concierge verified workflows: plan → confirm → execute → verify → receipt.
/// Nothing that writes runs until the member confirms; unavailable integrations are shown as such.
struct WorkflowsScreen: View {
    @Environment(AppModel.self) private var app
    @State private var runs: LoadState<[WorkflowRun]> = .idle
    @State private var tools: [ToolInfo] = []
    @State private var starting: WorkflowName?
    @State private var openedRun: String?

    var body: some View {
        MemberOnly {
            List {
                Section {
                    ForEach(WorkflowName.allCases) { w in
                        Button { starting = w } label: {
                            HStack(alignment: .top, spacing: OP.S.s) {
                                Image(systemName: w.systemImage).foregroundStyle(OP.C.accent).frame(width: 28).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L("workflow.\(w.rawValue)")).font(OP.F.bodyBold).foregroundStyle(OP.C.ink)
                                    Text(L("workflow.\(w.rawValue).desc")).font(OP.F.caption).foregroundStyle(OP.C.sub).multilineTextAlignment(.leading)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: OP.S.touch, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("workflow.\(w.rawValue)")
                    }
                } header: { FormHeader(L("workflows.start")) } footer: { FormFooter(L("workflows.footer")) }

                FormSection(L("workflows.recent")) {
                    switch runs {
                    case .idle, .loading: LoadingView()
                    case .failed(let e): ErrorStateView(error: e, retry: load)
                    case .loaded(let list):
                        if list.isEmpty { Text(L("workflows.recent.empty")).font(OP.F.sub).foregroundStyle(OP.C.sub) }
                        ForEach(list) { r in
                            NavigationLink(value: Route.workflowRun(r.id)) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Lk("workflow", r.workflow)).font(OP.F.bodyBold)
                                    HStack(spacing: OP.S.xs) {
                                        RunStateBadge(state: r.state)
                                        Text(L10n.relative(r.updatedAt)).font(OP.F.caption).foregroundStyle(OP.C.sub)
                                    }
                                }
                            }
                        }
                    }
                }

                let unavailable = tools.filter { !$0.isAvailable }
                Section {
                    if tools.isEmpty { Text(L("workflows.tools.loading")).font(OP.F.sub).foregroundStyle(OP.C.sub) }
                    else if unavailable.isEmpty { Text(L("workflows.tools.allAvailable")).font(OP.F.sub) }
                    ForEach(unavailable) { t in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack { Text(t.name).font(OP.F.subBold); Spacer(); CapabilityBadge(status: t.capabilityStatus) }
                            if let d = t.description { Text(d).font(OP.F.caption).foregroundStyle(OP.C.sub) }
                        }
                        .accessibilityElement(children: .combine)
                    }
                } header: { FormHeader(L("workflows.tools")) } footer: { FormFooter(L("workflows.tools.footer")) }
            }
            .opReadableListWidth()
            .task(id: app.sessionEpoch) { await load() }
            .refreshable { await load() }
            .navigationDestination(item: $openedRun) { WorkflowRunScreen(runId: $0) }
            .sheet(item: $starting) { w in
                WorkflowStartSheet(workflow: w) { run in
                    starting = nil
                    openedRun = run.id
                }
            }
        }
        .navigationTitle(L("workflows.title"))
    }

    private func load() async {
        if runs.value == nil { runs = .loading }
        do { runs = .loaded(try await app.api.workflowRuns()) }
        catch is CancellationError {}
        catch { runs = .failed(error.asAPIError) }
        tools = (try? await app.api.conciergeTools()) ?? tools
    }
}

struct RunStateBadge: View {
    let state: String
    var body: some View {
        let tone: Badge.Tone = switch state {
        case "completed": .success
        case "awaiting_confirmation": .accent
        case "failed", "cancelled": .warning
        default: .neutral
        }
        Badge(text: Lk("runState", state), tone: tone)
    }
}

struct CapabilityBadge: View {
    let status: String?
    var body: some View {
        let s = status ?? "unavailable"
        Badge(text: Lk("capability", s), systemImage: ["available", "internal"].contains(s) ? "checkmark.circle" : "xmark.octagon",
              tone: ["available", "internal"].contains(s) ? .success : .warning)
    }
}

// MARK: Start

private struct WorkflowStartSheet: View {
    let workflow: WorkflowName
    var onStarted: (WorkflowRun) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var city = ""
    @State private var hubs: [CityHubSummary] = []
    @State private var useDates = false
    @State private var from = Date()
    @State private var to = Date().addingTimeInterval(2 * 86400)
    @State private var title = ""
    @State private var freeOnly = false
    @State private var accessibleOnly = false
    @State private var useBudget = false
    @State private var budget = 30.0
    @State private var text = ""
    @State private var url = ""
    @State private var category = ""
    @State private var query = ""
    @State private var brief = ""
    @State private var sending = false
    @State private var error: APIError?
    /// One key per sheet so a double tap or retry replays instead of starting twice.
    @State private var idempotencyKey = APIClient.newIdempotencyKey()

    private static let resourceCategories = ["support", "rights", "legal", "housing", "education", "wellbeing", "youth", "crisis"]

    var body: some View {
        NavigationStack {
            Form {
                Section { Text(L("workflow.\(workflow.rawValue).desc")).font(OP.F.sub).foregroundStyle(OP.C.sub) }
                switch workflow {
                case .planWeekend, .planWithFriends, .exploreCity:
                    Section {
                        Picker(L("filter.city"), selection: $city) {
                            Text(L("workflow.field.myCity")).tag("")
                            ForEach(hubs) { Text($0.name).tag($0.name) }
                        }
                        if workflow != .exploreCity {
                            TextField(L("workflow.field.title"), text: $title, prompt: .opPrompt(L("workflow.field.title")))
                            Toggle(L("workflow.field.dates"), isOn: $useDates)
                            if useDates {
                                DatePicker(L("workflow.field.from"), selection: $from, displayedComponents: .date)
                                DatePicker(L("workflow.field.to"), selection: $to, in: from..., displayedComponents: .date)
                            }
                        }
                        Toggle(L("filter.free"), isOn: $freeOnly)
                        Toggle(L("filter.accessible"), isOn: $accessibleOnly)
                        if workflow == .planWeekend {
                            Toggle(L("workflow.field.budget"), isOn: $useBudget)
                            if useBudget {
                                Stepper(value: $budget, in: 0...500, step: 5) {
                                    Text(budget.formatted(.currency(code: "EUR").precision(.fractionLength(0))))
                                }
                            }
                        }
                    } footer: {
                        if workflow == .planWithFriends { Text(L("workflow.friends.footer")) }
                    }
                case .organizeEvent:
                    Section {
                        TextField(L("workflow.field.eventText"), text: $text, prompt: .opPrompt(L("workflow.field.eventText")), axis: .vertical).lineLimit(4...12)
                        TextField(L("workflow.field.url"), text: $url, prompt: .opPrompt(L("workflow.field.url"))).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    } footer: { FormFooter(L("workflow.organize.footer")) }
                case .findResource:
                    Section {
                        Picker(L("filter.category"), selection: $category) {
                            Text(L("filter.anyCategory")).tag("")
                            ForEach(Self.resourceCategories, id: \.self) { Text(Lk("resource.category", $0)).tag($0) }
                        }
                        TextField(L("workflow.field.query"), text: $query, prompt: .opPrompt(L("workflow.field.query")))
                    } footer: { FormFooter(L("workflow.resource.footer")) }
                case .creatorCampaign:
                    Section {
                        TextField(L("workflow.field.brief"), text: $brief, prompt: .opPrompt(L("workflow.field.brief")), axis: .vertical).lineLimit(3...8)
                    } footer: { FormFooter(L("workflow.campaign.footer")) }
                }
                if let error { Section { InlineError(error: error) } }
            }
            .navigationTitle(L("workflow.\(workflow.rawValue)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("common.cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("workflows.run")) { Task { await start() } }.disabled(sending || !isValid)
                        .accessibilityIdentifier("workflow.run")
                }
            }
            .task { hubs = (try? await app.api.cityHubs()) ?? [] }
        }
    }

    private var isValid: Bool {
        switch workflow {
        case .organizeEvent: return !text.trimmingCharacters(in: .whitespaces).isEmpty || URL(string: url)?.scheme?.hasPrefix("http") == true
        case .creatorCampaign: return brief.trimmingCharacters(in: .whitespaces).count >= 5
        default: return true
        }
    }

    func input() -> [String: JSONValue] {
        var i: [String: JSONValue] = [:]
        func put(_ k: String, _ s: String) { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty { i[k] = .string(t) } }
        switch workflow {
        case .planWeekend, .planWithFriends, .exploreCity:
            put("city", city)
            if freeOnly { i["freeOnly"] = .bool(true) }
            if accessibleOnly { i["accessibleOnly"] = .bool(true) }
            if workflow != .exploreCity {
                put("title", String(title.prefix(120)))
                if useDates { i["from"] = .string(PassportErrors.localDay(from)); i["to"] = .string(PassportErrors.localDay(max(from, to))) }
            }
            if workflow == .planWeekend && useBudget { i["budgetMax"] = .number(budget) }
        case .organizeEvent:
            put("text", String(text.prefix(12000)))
            if URL(string: url)?.scheme?.hasPrefix("http") == true { put("url", url) }
        case .findResource:
            put("category", category); put("q", String(query.prefix(80)))
        case .creatorCampaign:
            put("brief", String(brief.prefix(2000)))
        }
        return i
    }

    private func start() async {
        sending = true; error = nil; defer { sending = false }
        do {
            let r = try await app.api.startWorkflow(workflow, input: input(), idempotencyKey: idempotencyKey)
            onStarted(r.run)
        } catch { self.error = error.asAPIError }
    }
}

// MARK: Run

struct WorkflowRunScreen: View {
    let runId: String
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<WorkflowRun> = .idle
    @State private var deselected: Set<Int> = []
    @State private var working = false
    @State private var actionError: APIError?
    /// Invite links and similar secrets returned exactly once by confirm; memory only.
    @State private var returnedOnce: JSONValue?
    @State private var confirmCancel = false

    var body: some View {
        MemberOnly {
            List {
                switch state {
                case .idle, .loading: LoadingView()
                case .failed(let e): ErrorStateView(error: e, retry: load)
                case .loaded(let r): content(r)
                }
            }
            .opReadableListWidth()
            .task(id: app.sessionEpoch) { returnedOnce = nil; await load() }
            .refreshable { await load() }
            .confirmationDialog(L("workflow.cancel.confirm"), isPresented: $confirmCancel, titleVisibility: .visible) {
                Button(L("workflow.cancel"), role: .destructive) { Task { await cancel() } }
            }
        }
        .navigationTitle(state.value.map { Lk("workflow", $0.workflow) } ?? L("workflows.title"))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func content(_ r: WorkflowRun) -> some View {
        Section {
            HStack { RunStateBadge(state: r.state); if let o = r.output?.outcome { Badge(text: Lk("outcome", o)) } }
            if let reply = r.output?.reply { Text(reply).font(OP.F.body) }
            if let m = r.output?.missing, !m.isEmpty {
                Label(Lf("workflow.missing", m.map { Lk("missing", $0) }.joined(separator: ", ")), systemImage: "questionmark.circle")
                    .font(OP.F.sub).foregroundStyle(OP.C.amber)
            }
            if let e = r.error, !e.isNull { Label(e.field("message")?.stringValue ?? e.stringValue ?? L("state.error.message"), systemImage: "exclamationmark.triangle").font(OP.F.sub).foregroundStyle(OP.C.red) }
        }
        FindingsSection(findings: r.output?.findings)
        if let steps = r.steps, !steps.isEmpty {
            FormSection(L("workflow.progress")) {
                ForEach(steps) { s in
                    HStack(spacing: OP.S.s) {
                        Image(systemName: stepIcon(s.state)).foregroundStyle(s.state == "failed" ? OP.C.red : s.state == "succeeded" ? OP.C.green : OP.C.sub)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Lk("tool", s.tool)).font(OP.F.sub)
                            Text([Lk("phase", s.phase), Lk("stepState", s.state)].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(OP.F.caption).foregroundStyle(OP.C.sub)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        if r.awaitingConfirmation, let proposals = r.output?.proposals, !proposals.isEmpty {
            Section {
                ForEach(proposals) { p in
                    Toggle(isOn: Binding(get: { !deselected.contains(p.seq) }, set: { on in if on { deselected.remove(p.seq) } else { deselected.insert(p.seq) } })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.label ?? Lk("tool", p.tool)).font(OP.F.bodyBold)
                            Text(Lk("tool", p.tool)).font(OP.F.caption).foregroundStyle(OP.C.sub)
                        }
                    }
                }
                Button { Task { await confirm(proposals, digest: r.confirmDigest) } } label: {
                    HStack { if working { ProgressView() }; Text(L("workflow.confirm")) }.frame(maxWidth: .infinity)
                }
                .buttonStyle(.opPrimary)
                .disabled(working || proposals.allSatisfy { deselected.contains($0.seq) })
                .accessibilityIdentifier("workflow.confirm")
                Button(L("workflow.cancel"), role: .destructive) { confirmCancel = true }.disabled(working)
            } header: { FormHeader(L("workflow.proposals")) } footer: { FormFooter(L("workflow.proposals.footer")) }
        }
        if r.canResume {
            Section {
                Button { Task { await resume() } } label: { Label(L("workflow.resume"), systemImage: "arrow.clockwise") }.disabled(working)
            } footer: { FormFooter(Lf("workflow.attempts", r.attempts ?? 0, r.maxAttempts ?? 0)) }
        }
        if let once = returnedOnce?.objectValue, !once.isEmpty { returnedOnceSection(once) }
        if let receipt = r.receipt { receiptSection(receipt) }
        if let actionError { Section { InlineError(error: actionError) } }
    }

    private func stepIcon(_ s: String) -> String {
        switch s {
        case "succeeded": "checkmark.circle.fill"
        case "failed": "xmark.circle.fill"
        case "pending": "circle.dotted"
        case "skipped", "cancelled": "minus.circle"
        default: "circle"
        }
    }

    @ViewBuilder private func returnedOnceSection(_ once: [String: JSONValue]) -> some View {
        Section {
            ForEach(once.keys.sorted(), id: \.self) { k in
                let v = once[k]!
                if let planId = v.field("plan_id")?.stringValue ?? v.field("planId")?.stringValue {
                    NavigationLink(value: Route.plan(planId)) { Label(L("workflow.openPlan"), systemImage: "list.bullet.rectangle") }
                }
                if v.field("token") != nil, let s = v.field("url")?.stringValue, let url = URL(string: s) {
                    ShareLink(item: url) { Label(L("plan.invite.share"), systemImage: "square.and.arrow.up") }
                }
            }
        } footer: { FormFooter(L("plan.invite.once")) }
    }

    @ViewBuilder private func receiptSection(_ rc: WorkflowReceipt) -> some View {
        Section {
            if let a = rc.authorization {
                Text(Lf("receipt.authorized", Lk("auth.method", a.method ?? "explicit_member_confirmation"),
                        OPJSON.date(a.confirmedAt).map { L10n.dateTime($0) } ?? "—")).font(OP.F.caption).foregroundStyle(OP.C.sub)
            }
            ForEach(rc.actions) { a in
                VStack(alignment: .leading, spacing: OP.S.xxs) {
                    HStack {
                        Image(systemName: a.verification?.ok == true ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(a.verification?.ok == true ? OP.C.green : OP.C.amber).accessibilityHidden(true)
                        Text(Lk("tool", a.tool)).font(OP.F.bodyBold)
                    }
                    Text([Lk("stepState", a.state), a.provider ?? "", OPJSON.date(a.at).map { L10n.dateTime($0) } ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(OP.F.caption).foregroundStyle(OP.C.sub)
                    Text(a.verification?.ok == true ? L("receipt.verified") : L("receipt.notVerified")).font(OP.F.caption)
                        .foregroundStyle(a.verification?.ok == true ? OP.C.green : OP.C.amber)
                    if let planId = a.result?.field("plan_id")?.stringValue ?? a.result?.field("planId")?.stringValue {
                        NavigationLink(value: Route.plan(planId)) { Text(L("workflow.openPlan")).font(OP.F.subBold) }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        } header: { FormHeader(L("concierge.receipt.title")) } footer: { FormFooter(L("receipt.footer")) }
    }

    // MARK: Actions

    private func confirm(_ proposals: [WorkflowProposal], digest: String?) async {
        working = true; actionError = nil; defer { working = false }
        let chosen = proposals.map(\.seq).filter { !deselected.contains($0) }
        do {
            let r = try await app.api.confirmWorkflow(runId, steps: chosen.count == proposals.count ? nil : chosen, digest: digest)
            returnedOnce = r.returnedOnce
            state = .loaded(r.run)
            await load()
        } catch { actionError = error.asAPIError }
    }
    private func cancel() async {
        working = true; actionError = nil; defer { working = false }
        do { _ = try await app.api.cancelWorkflow(runId); await load() } catch { actionError = error.asAPIError }
    }
    private func resume() async {
        working = true; actionError = nil; defer { working = false }
        do { let r = try await app.api.resumeWorkflow(runId); returnedOnce = r.returnedOnce ?? returnedOnce; await load() }
        catch { actionError = error.asAPIError }
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.workflowRun(runId)) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }
}

/// Renders what the workflow found: public events, places, resources and orgs, plus capability
/// and data-quality notes. Unknown keys are not shown rather than dumped as raw JSON.
private struct FindingsSection: View {
    let findings: JSONValue?

    var body: some View {
        if let f = findings {
            let groups: [(String, String)] = [("itinerary", "workflow.findings.itinerary"), ("thisWeek", "city.thisWeek"), ("events", "workflow.findings.events"),
                                              ("places", "city.places"), ("alternatives", "workflow.findings.alternatives"),
                                              ("organizations", "discover.organizations"), ("resources", "discover.resources"),
                                              ("duplicates", "workflow.findings.duplicates")]
            ForEach(groups, id: \.0) { key, title in
                if let items = f.field(key)?.arrayValue, !items.isEmpty {
                    FormSection(L(title)) {
                        ForEach(Array(items.prefix(12).enumerated()), id: \.offset) { _, item in row(item) }
                    }
                }
            }
            if let cap = f.field("capability")?.objectValue, !cap.isEmpty {
                Section {
                    ForEach(cap.keys.sorted(), id: \.self) { k in
                        HStack { Text(Lk("capabilityArea", k)).font(OP.F.sub); Spacer(); CapabilityBadge(status: cap[k]?.stringValue) }
                    }
                } header: { FormHeader(L("workflows.tools")) } footer: { FormFooter(L("workflow.capability.footer")) }
            }
            if let draft = f.field("draft")?.objectValue, !draft.isEmpty {
                FormSection(L("workflow.findings.draft")) {
                    ForEach(draft.keys.sorted(), id: \.self) { k in
                        if let v = draft[k]?.stringValue, !v.isEmpty { LabeledContent(Lk("draftField", k), value: v).font(OP.F.sub) }
                    }
                }
            }
            if let stale = f.field("stale_or_unknown")?.arrayValue ?? f.field("staleOrUnknown")?.arrayValue, !stale.isEmpty {
                Section { Label(Lf("workflow.findings.stale", stale.count), systemImage: "clock.badge.exclamationmark").font(OP.F.sub).foregroundStyle(OP.C.amber) }
            }
        }
    }

    @ViewBuilder private func row(_ item: JSONValue) -> some View {
        let name = (item.field("title") ?? item.field("name"))?.stringValue ?? "—"
        let slug = item.field("slug")?.stringValue
        let isPlace = item.field("kind")?.stringValue.map { ["venue", "bar", "cafe", "restaurant", "club", "cultural", "bookshop", "shop", "community_center", "health", "park", "other"].contains($0) } ?? false
        let when = OPJSON.date((item.field("starts_at") ?? item.field("startsAt"))?.stringValue)
        let trust = item.field("provenance").flatMap { $0.field("trust_status") ?? $0.field("trustStatus") }?.stringValue
        let label = VStack(alignment: .leading, spacing: 2) {
            Text(name).font(OP.F.bodyBold).foregroundStyle(OP.C.ink)
            if let when { Text(L10n.dateTime(when)).font(OP.F.caption).foregroundStyle(OP.C.sub) }
            if let trust { TrustBadge(status: trust) }
        }
        if let slug, item.field("starts_at") != nil || item.field("startsAt") != nil {
            NavigationLink(value: Route.event(slug)) { label }
        } else if let slug, isPlace {
            NavigationLink(value: Route.place(slug)) { label }
        } else {
            label
        }
    }
}
