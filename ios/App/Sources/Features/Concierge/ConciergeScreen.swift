import SwiftUI

/// Pride Concierge: natural-language requests → matched public items, plus proposed actions that
/// run only after the member ticks them and taps Confirm. The receipt shows what the server did.
@MainActor @Observable
final class ConciergeModel {
    struct Turn: Identifiable {
        let id = UUID()
        let user: String
        var response: ConciergeResponse?
        var error: APIError?
        var selected: Set<Int> = []
        var receipt: ConciergeReceipt?
        var confirming = false
        var cancelled = false
        var confirmError: APIError?
    }

    var turns: [Turn] = []
    var runId: String?
    var input = ""
    var sending = false

    func send(api: APIClient, city: String?) async {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending, turns.last?.confirming != true else { return }
        input = ""
        sending = true
        turns.append(Turn(user: text))
        let index = turns.count - 1
        defer { sending = false }
        do {
            let r = try await api.concierge(message: String(text.prefix(2000)), runId: runId, locale: L10n.apiLocale, city: city)
            try Task.checkCancellation()
            runId = r.runId
            turns[index].response = r
        } catch {
            if Task.isCancelled {
                turns.removeLast()
                if input.isEmpty { input = text }
                return
            }
            turns[index].error = error.asAPIError
        }
    }

    // Action indexes are meaningful only within the immutable response they came from.
    func currentRun(_ index: Int) -> String? {
        guard !sending, turns.indices.last == index, let turn = turns.last,
              !turn.confirming, !turn.cancelled, turn.receipt == nil,
              let id = turn.response?.runId, id == runId else { return nil }
        return id
    }

    func cancel(turn index: Int, api: APIClient) async {
        guard let id = currentRun(index) else { return }
        turns[index].confirming = true
        turns[index].confirmError = nil
        defer { turns[index].confirming = false }
        do {
            try await api.cancelConcierge(runId: id)
            turns[index].cancelled = true
            turns[index].selected = []
        } catch { turns[index].confirmError = error.asAPIError }
    }

    func confirm(turn index: Int, api: APIClient) async {
        guard let runId = currentRun(index), !turns[index].selected.isEmpty else { return }
        turns[index].confirming = true
        turns[index].confirmError = nil
        defer { turns[index].confirming = false }
        do {
            turns[index].receipt = try await api.confirmConcierge(runId: runId, actions: turns[index].selected.sorted())
        } catch {
            turns[index].confirmError = error.asAPIError
        }
    }
}

struct ConciergeScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model = ConciergeModel()
    @State private var request: Task<Void, Never>?

    private func submit() {
        guard request == nil else { return }
        request = Task {
            defer { request = nil }
            await model.send(api: app.api, city: app.user?.city)
        }
    }
    @FocusState private var inputFocused: Bool

    var body: some View {
        NavigationStack {
            // The composer follows the conversation in a stack (not a safe-area inset), so VoiceOver reads the
            // heading and the conversation first; as an inset it came first in the accessibility order.
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: OP.S.l) {
                            intro
                            ForEach(Array(model.turns.enumerated()), id: \.element.id) { i, turn in
                                TurnView(turn: turn, index: i, model: model, inputFocused: $inputFocused).id(turn.id)
                            }
                            if model.sending {
                                HStack(spacing: OP.S.xs) { ProgressView(); Text(L("concierge.thinking")).font(OP.F.sub).foregroundStyle(OP.C.sub) }
                                    .accessibilityElement(children: .combine)
                                Button(L("common.cancel")) { request?.cancel() }
                                    .buttonStyle(.opSecondary)
                            }
                        }
                        .padding(OP.S.gutter)
                        .frame(maxWidth: 760).frame(maxWidth: .infinity)
                    }
                    .onChange(of: model.turns.count) {
                        guard let last = model.turns.last?.id else { return }
                        if reduceMotion { proxy.scrollTo(last, anchor: .top) }
                        else { withAnimation { proxy.scrollTo(last, anchor: .top) } }
                    }
                }
                .background(OP.C.bg2)
                composer
            }
            .navigationTitle(L("concierge.title"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Route.self) { RouteView(route: $0) }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("common.close")) { dismiss() }.accessibilityIdentifier("concierge.close") } }
        }
        .onAppear {
            if let prompt = app.outingPrompt {
                model.input = prompt
                app.outingPrompt = nil
                submit()
            }
        }
        .onDisappear { request?.cancel() }
        .onChange(of: app.sessionEpoch) { request?.cancel(); model = ConciergeModel() }
    }

    @ViewBuilder private var intro: some View {
        if model.turns.isEmpty {
            VStack(alignment: .leading, spacing: OP.S.m) {
                PhotoPanel(photo: Photo.city(app.user?.city) ?? .pride, minHeight: 200) {
                    Text(L("concierge.intro.title")).font(OP.F.hero)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("concierge.title")
                }
                VStack(spacing: OP.S.xs) {
                    example("concierge.example.1", "sun.max.fill")
                    example("concierge.example.2", "figure.2.and.child.holdinghands")
                    example("concierge.example.3", "lifepreserver.fill")
                    NavigationLink(value: Route.workflows) { row(L("workflows.open"), "sparkles.rectangle.stack.fill", "chevron.right") }
                        .buttonStyle(.opPress)
                        .accessibilityIdentifier("concierge.workflows")
                }
                Label(L("concierge.intro.message"), systemImage: "lock").font(OP.F.caption).foregroundStyle(OP.C.sub)
            }
        }
    }

    /// One tap asks the question; there is nothing left to type.
    private func example(_ key: String, _ symbol: String) -> some View {
        Button { model.input = L(key); submit() } label: { row(L(key), symbol, "arrow.up") }
            .buttonStyle(.opPress)
    }

    private func row(_ text: String, _ symbol: String, _ trailing: String) -> some View {
        HStack(spacing: OP.S.s) {
            Image(systemName: symbol).foregroundStyle(OP.C.accent).frame(width: 28).accessibilityHidden(true)
            Text(text).font(OP.F.subBold).foregroundStyle(OP.C.ink).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: trailing).imageScale(.small).foregroundStyle(OP.C.sub).accessibilityHidden(true)
        }
        .padding(.horizontal, OP.S.m).padding(.vertical, OP.S.s)
        .frame(minHeight: 52)
        .background(OP.C.card, in: RoundedRectangle(cornerRadius: OP.R.lg))
        .overlay(RoundedRectangle(cornerRadius: OP.R.lg).stroke(OP.C.line))
        .contentShape(RoundedRectangle(cornerRadius: OP.R.lg))
    }

    private var composer: some View {
        HStack(spacing: OP.S.xs) {
            TextField(L("concierge.placeholder"), text: $model.input, prompt: .opPrompt(L("concierge.placeholder")), axis: .vertical)
                .lineLimit(1...4)
                .focused($inputFocused)
                .modifier(FieldStyle())
                .submitLabel(.send)
                .onSubmit { submit() }
                .accessibilityIdentifier("concierge.input")
            Button { submit() } label: {
                Image(systemName: "arrow.up.circle.fill").font(.title).frame(width: OP.S.touch, height: OP.S.touch)
            }
            .disabled(model.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.sending || model.turns.last?.confirming == true)
            .accessibilityLabel(L("concierge.send"))
        }
        .padding(OP.S.s)
        .background(.bar)
    }
}

private struct TurnView: View {
    let turn: ConciergeModel.Turn
    let index: Int
    let model: ConciergeModel
    var inputFocused: FocusState<Bool>.Binding
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: OP.S.s) {
            HStack {
                Spacer(minLength: OP.S.xxl)
                Text(turn.user).font(OP.F.body).foregroundStyle(OP.C.onAccent)
                    .padding(OP.S.s).background(OP.C.accent, in: RoundedRectangle(cornerRadius: OP.R.md))
                    .accessibilityLabel(Lf("concierge.you %@", turn.user))
            }
            if let e = turn.error { ErrorStateView(error: e) }
            if let r = turn.response { response(r) }
        }
    }

    @ViewBuilder private func response(_ r: ConciergeResponse) -> some View {
        VStack(alignment: .leading, spacing: OP.S.s) {
            HStack(spacing: OP.S.xs) {
                Image(systemName: "sparkles").foregroundStyle(OP.C.accent).accessibilityHidden(true)
                Text(L("concierge.title")).font(OP.F.captionBold)
                if !r.ai { Badge(text: L("concierge.basicMode"), systemImage: "bolt.slash", tone: .warning) }
            }
            if !r.reply.isEmpty { Text(r.reply).font(OP.F.body) }
            if !r.ai { Text(L("concierge.basicModeNote")).font(OP.F.caption).foregroundStyle(OP.C.sub) }
            if let w = r.suggestedWorkflow, WorkflowName(rawValue: w) != nil {
                NavigationLink(value: Route.workflows) {
                    Label(Lf("concierge.suggestedWorkflow", Lk("workflow", w)), systemImage: "checkmark.shield").font(OP.F.subBold)
                        .frame(minHeight: OP.S.touch, alignment: .leading)
                }
            }

            if let link = r.suggestedCaptureURL {
                NavigationLink(value: Route.capture(link)) {
                    Label(L("capture.navTitle"), systemImage: "link.badge.plus").font(OP.F.subBold)
                        .frame(minHeight: OP.S.touch, alignment: .leading)
                }
                .accessibilityHint(L("capture.concierge.hint"))
                .accessibilityIdentifier("concierge.saveLink")
            }

            if !r.missing.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: OP.S.xs) {
                        ForEach(r.missing, id: \.self) { m in
                            Button {
                                model.input = L("concierge.missing.\(m).prefill")
                                inputFocused.wrappedValue = true
                            } label: {
                                Label(L("concierge.missing.\(m)"), systemImage: "questionmark.circle")
                                    .font(OP.F.subBold).padding(.horizontal, OP.S.m).frame(minHeight: OP.S.touch)
                                    .background(OP.C.amberSoft, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint(L("concierge.missing.hint"))
                        }
                    }
                }
            }

            ForEach(Array(r.events.enumerated()), id: \.element.id) { i, e in
                NavigationLink(value: Route.event(e.slug)) { EventRow(event: e) }.buttonStyle(.opPress)
                if r.intent?["intent"]?.stringValue == "plan" ||
                    r.proposedActions.contains(where: { $0.type == "create_plan" && r.supportsPlan($0.eventIds) }) {
                    OutingFacts(event: e, previous: i > 0 ? r.events[i - 1] : nil)
                }
            }
            ForEach(r.resources) { res in
                VStack(alignment: .leading, spacing: OP.S.xxs) {
                    HStack { Text(res.name).font(OP.F.headline); if res.isDemo == true { DemoBadge() } }
                    if let d = res.description { Text(d).font(OP.F.sub).foregroundStyle(OP.C.sub).lineLimit(3) }
                }.opCard()
            }
            ForEach(r.news) { n in
                NavigationLink(value: Route.news(n.id)) { NewsRow(item: n) }.buttonStyle(.plain)
            }

            if model.currentRun(index) != nil, r.events.isEmpty, r.steps?.contains(where: { $0.label == "searched_events" }) == true,
               let scope = WatchScope.suggested(intent: r.intent, resolved: r.resolved) {
                WatchLink(scope: scope)
            }
            if !r.proposedActions.isEmpty { actions(r) }
            else if r.signedIn == false && !r.events.isEmpty {
                Button(L("concierge.signInForActions")) { app.presentSignIn() }.buttonStyle(.opSecondary)
            }
        }
        .padding(OP.S.m)
        .background(OP.C.card, in: RoundedRectangle(cornerRadius: OP.R.lg))
        .overlay(RoundedRectangle(cornerRadius: OP.R.lg).stroke(OP.C.line))
    }

    @ViewBuilder private func actions(_ r: ConciergeResponse) -> some View {
        VStack(alignment: .leading, spacing: OP.S.xs) {
            SectionHeader(title: L("concierge.actions.title"))
            Text(L("concierge.actions.note")).font(OP.F.caption).foregroundStyle(OP.C.sub)
            ForEach(Array(r.proposedActions.enumerated()), id: \.offset) { i, a in
                if a.isExecutable && (a.type != "create_plan" || r.supportsPlan(a.eventIds)) {
                    Toggle(isOn: Binding(
                        get: { model.turns[index].selected.contains(i) },
                        set: { on in
                            if on { model.turns[index].selected.insert(i) } else { model.turns[index].selected.remove(i) }
                        })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("concierge.action.\(a.type)")).font(OP.F.captionBold).foregroundStyle(OP.C.sub)
                            Text(a.label).font(OP.F.sub)
                            if a.type == "create_plan" {
                                if let title = a.title { Text(title).font(OP.F.bodyBold) }
                                if let notes = a.notes, !notes.isEmpty { Text(notes).font(OP.F.sub) }
                                if let start = a.startsOn { Text(start).font(OP.F.sub) }
                                ForEach(r.events.filter { a.eventIds?.contains($0.id) == true }) { event in
                                    Text(event.title + " · " + L10n.dateTime(OPJSON.date(event.startsAt), tz: event.timezone) + " · " + L10n.price(event))
                                }
                            }
                        }
                    }
                    .tint(OP.C.accent)
                    .frame(minHeight: OP.S.touch)
                    .disabled(model.currentRun(index) == nil)
                } else {
                    Label(Lf("concierge.action.draftNote %@", a.label), systemImage: "doc.badge.ellipsis").font(OP.F.sub).foregroundStyle(OP.C.sub)
                }
            }
            if let e = turn.confirmError {
                if ["proposal_changed", "nothing_to_confirm"].contains(e.code) { Text(L("watch.conflict")) }
                else { InlineError(error: e) }
            }
            if let receipt = turn.receipt {
                ReceiptView(receipt: receipt)
            } else if turn.cancelled {
                Text(L("watch.cancelledNote"))
            } else if r.runId != model.runId || index != model.turns.indices.last {
                Text(L("watch.superseded"))
            } else if r.proposedActions.contains(where: { $0.isExecutable }) {
                Button {
                    Task { await model.confirm(turn: index, api: app.api) }
                } label: {
                    if turn.confirming { ProgressView().tint(OP.C.onAccent) }
                    else { Text(Lf("concierge.confirm %lld", turn.selected.count)) }
                }
                .buttonStyle(.opPrimary)
                .disabled(turn.selected.isEmpty || model.currentRun(index) == nil)
                .accessibilityIdentifier("concierge.confirm")
                Button(L("watch.cancelActions")) { Task { await model.cancel(turn: index, api: app.api) } }
                    .disabled(model.currentRun(index) == nil)
                    .frame(minHeight: OP.S.touch)
            }
        }
        .padding(.top, OP.S.xs)
    }
}

struct ReceiptView: View {
    let receipt: ConciergeReceipt
    var body: some View {
        VStack(alignment: .leading, spacing: OP.S.xs) {
            Label(L("concierge.receipt.title"), systemImage: "checkmark.seal").font(OP.F.headline)
            if let d = OPJSON.date(receipt.executedAt) { Text(L10n.dateTime(d)).font(OP.F.caption).foregroundStyle(OP.C.sub) }
            ForEach(Array(receipt.results.enumerated()), id: \.offset) { _, r in
                HStack(alignment: .top, spacing: OP.S.xs) {
                    Image(systemName: r.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                        .foregroundStyle(r.ok ? OP.C.green : OP.C.red)
                        .accessibilityLabel(r.ok ? L("concierge.receipt.ok") : L("concierge.receipt.failed"))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("concierge.action.\(r.action)")).font(OP.F.subBold)
                        if let t = Self.detail(r) { Text(t).font(OP.F.caption).foregroundStyle(OP.C.sub) }
                    }
                }
                .accessibilityElement(children: .combine)
                if let id = r.savedPlanID {
                    NavigationLink(value: Route.plan(id)) {
                        Label(L("workflow.openPlan"), systemImage: "list.bullet.rectangle")
                    }
                    .buttonStyle(.opSecondary)
                }
            }
        }
        .padding(OP.S.m)
        .background(OP.C.bg2, in: RoundedRectangle(cornerRadius: OP.R.md))
    }

    static func detail(_ r: ReceiptResult) -> String? {
        guard let d = r.detail else { return nil }
        var parts: [String] = []
        if let t = d["title"]?.stringValue { parts.append(t) }
        if let s = d["status"]?.stringValue { parts.append(L("rsvp.status.\(s)")) }
        if let n = d["items"]?.stringValue { parts.append(Lf("plans.items %lld", Int(n) ?? 0)) }
        if let reason = (d["reason"] ?? d["error"])?.stringValue { parts.append(InlineError.text(.conflict(reason))) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}


extension ConciergeResponse {
    func supportsPlan(_ ids: [String]?) -> Bool {
        guard let ids, !ids.isEmpty, Set(ids).count == ids.count else { return false }
        return events.map(\.id) == ids && events.allSatisfy { $0.isDemo != true && $0.status == "published" }
    }
}

private struct OutingFacts: View {
    let event: Event
    let previous: Event?
    @State private var safari: IdentifiableURL?

    var body: some View {
        VStack(alignment: .leading, spacing: OP.S.xxs) {
            if previous != nil, let gap = event.gapMinutes, (0...525600).contains(gap) {
                Text(Lf("outing.gap", gap))
            }
            if let km = event.distance(after: previous) { Text(Lf("outing.km", km)) }
            if event.publicStop {
                if let station = event.metro?.station, (1...100).contains(station.count) {
                    Text(Lf("outing.metro", station))
                }
                if let temp = event.forecast?.temperature, (-70...70).contains(temp),
                   let rain = event.forecast?.precipitation, (0...100).contains(rain) {
                    Text(Lf("outing.weather", temp, rain))
                }
            }
            if let practical = event.practical {
                DisclosureGroup(L("practical.title")) {
                    BeforeYouGoSection(practical: practical) { safari = IdentifiableURL(url: $0) }
                }
            }
        }
        .font(OP.F.sub)
        .safariSheet($safari)
    }
}
