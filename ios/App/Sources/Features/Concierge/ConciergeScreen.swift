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
        var confirmError: APIError?
    }

    var turns: [Turn] = []
    var runId: String?
    var input = ""
    var sending = false

    func send(api: APIClient, city: String?) async {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
        input = ""
        sending = true
        turns.append(Turn(user: text))
        let index = turns.count - 1
        defer { sending = false }
        do {
            let r = try await api.concierge(message: String(text.prefix(2000)), runId: runId, locale: L10n.apiLocale, city: city)
            if let id = r.runId { runId = id }
            turns[index].response = r
        } catch {
            turns[index].error = error.asAPIError
        }
    }

    func confirm(turn index: Int, api: APIClient) async {
        guard turns.indices.contains(index), let runId, !turns[index].selected.isEmpty else { return }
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
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: OP.S.s) {
            PrideBar()
            Text(L("concierge.intro.title")).font(OP.F.h2)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("concierge.title")
            Text(L("concierge.intro.message")).font(OP.F.sub).foregroundStyle(OP.C.sub)
            NavigationLink(value: Route.workflows) {
                Label(L("workflows.open"), systemImage: "sparkles.rectangle.stack").font(OP.F.subBold)
                    .frame(maxWidth: .infinity, minHeight: OP.S.touch, alignment: .leading)
            }
            .accessibilityIdentifier("concierge.workflows")
            if !app.isSignedIn {
                Label(L("concierge.signedOutNote"), systemImage: "person.crop.circle.badge.questionmark").font(OP.F.caption).foregroundStyle(OP.C.sub)
            }
            if model.turns.isEmpty {
                VStack(alignment: .leading, spacing: OP.S.xs) {
                    ForEach(["concierge.example.1", "concierge.example.2", "concierge.example.3"], id: \.self) { k in
                        Button { model.input = L(k); inputFocused = true } label: {
                            Text(L(k)).font(OP.F.sub).multilineTextAlignment(.leading)
                                .padding(.horizontal, OP.S.s).frame(minHeight: OP.S.touch, alignment: .leading)
                                .background(OP.C.card, in: RoundedRectangle(cornerRadius: OP.R.sm))
                                .overlay(RoundedRectangle(cornerRadius: OP.R.sm).stroke(OP.C.line))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var composer: some View {
        HStack(spacing: OP.S.xs) {
            TextField(L("concierge.placeholder"), text: $model.input, prompt: .opPrompt(L("concierge.placeholder")), axis: .vertical)
                .lineLimit(1...4)
                .focused($inputFocused)
                .modifier(FieldStyle())
                .submitLabel(.send)
                .onSubmit { Task { await model.send(api: app.api, city: app.user?.city) } }
                .accessibilityIdentifier("concierge.input")
            Button { Task { await model.send(api: app.api, city: app.user?.city) } } label: {
                Image(systemName: "arrow.up.circle.fill").font(.title).frame(width: OP.S.touch, height: OP.S.touch)
            }
            .disabled(model.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.sending)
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

            ForEach(r.events) { e in
                NavigationLink(value: Route.event(e.slug)) { EventCard(event: e) }.buttonStyle(.plain)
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
                if a.isExecutable {
                    Toggle(isOn: Binding(
                        get: { model.turns[index].selected.contains(i) },
                        set: { on in
                            if on { model.turns[index].selected.insert(i) } else { model.turns[index].selected.remove(i) }
                        })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("concierge.action.\(a.type)")).font(OP.F.captionBold).foregroundStyle(OP.C.sub)
                            Text(a.label).font(OP.F.sub)
                        }
                    }
                    .tint(OP.C.accent)
                    .frame(minHeight: OP.S.touch)
                    .disabled(turn.receipt != nil || turn.confirming)
                } else {
                    Label(Lf("concierge.action.draftNote %@", a.label), systemImage: "doc.badge.ellipsis").font(OP.F.sub).foregroundStyle(OP.C.sub)
                }
            }
            if let e = turn.confirmError { InlineError(error: e) }
            if let receipt = turn.receipt {
                ReceiptView(receipt: receipt)
            } else {
                Button {
                    Task { await model.confirm(turn: index, api: app.api) }
                } label: {
                    if turn.confirming { ProgressView().tint(OP.C.onAccent) }
                    else { Text(Lf("concierge.confirm %lld", turn.selected.count)) }
                }
                .buttonStyle(.opPrimary)
                .disabled(turn.selected.isEmpty || turn.confirming || model.runId == nil)
                .accessibilityIdentifier("concierge.confirm")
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
