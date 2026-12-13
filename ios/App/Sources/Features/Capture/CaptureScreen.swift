import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// "Save an event from a link" (`/capture`, `/capture?url=…`, `/capture/r/<token>`).
/// Guests get the server's guest-safe preview and a sign-in prompt. Members create a private capture
/// and get one next action per state: matched → add the verified event to a plan; draft → review the
/// fields read from the page (unknown stays unknown) → add; manual → fill in what they know → add;
/// confirmed → receipt with a link to the plan. A shared link is previewed, never saved silently.
struct CaptureScreen: View {
    var initialURL: String? = nil
    var resumeToken: String? = nil

    @Environment(AppModel.self) private var app
    @State private var model = CaptureModel()
    @State private var form = DraftForm()
    @State private var target: CapturePlanTarget = .new
    @State private var newPlanTitle = ""
    @State private var safari: IdentifiableURL?
    @State private var confirmDiscard = false
    @State private var pasteEmpty = false
    @State private var started = false
    @State private var linkCopied = false
    @FocusState private var linkFocused: Bool

    var body: some View {
        List {
            if resumeToken != nil && model.capture == nil {
                resumeSections
            } else if let c = model.capture {
                captureSections(c)
            } else {
                entrySections
            }
        }
        .opReadableListWidth()
        .navigationTitle(L(resumeToken != nil && model.capture == nil ? "capture.resumeTitle" : "capture.navTitle"))
        .navigationBarTitleDisplayMode(.inline)
        .safariSheet($safari)
        .task(id: "\(app.sessionEpoch)-\(app.isRestoring)") { await start() }
        .onChange(of: model.capture?.id) { _, _ in seedForm() }
        .onChange(of: model.capture?.revision) { _, _ in seedForm() }
        .confirmationDialog(L("capture.discard.confirm"), isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button(L("capture.discard"), role: .destructive) { Task { await discard() } }
                .accessibilityIdentifier("capture.discard.confirm")
        }
    }

    // MARK: Lifecycle

    private func start() async {
        guard !app.isRestoring else { return }
        if let token = resumeToken {
            if app.isSignedIn, model.capture == nil { await model.resume(token: token, app.api) }
        } else if !started {
            started = true
            if let u = initialURL, model.input.isEmpty {
                model.input = u
                await model.runCheck(app.api)
            }
        }
        if app.isSignedIn {
            if model.capture == nil { await model.loadRecent(app.api) }
            if model.capture != nil, model.capture?.state != .confirmed { await model.loadPlans(app.api) }
        }
    }

    private func seedForm() {
        guard let c = model.capture else { return }
        form = DraftForm(c)
        if c.state != .confirmed, app.isSignedIn, model.plans.value == nil { Task { await model.loadPlans(app.api) } }
    }

    private func discard() async {
        if await model.discard(app.api) {
            form = DraftForm(); target = .new; newPlanTitle = ""
            await model.loadRecent(app.api)
        }
    }

    // MARK: Entry (paste + preview)

    @ViewBuilder private var entrySections: some View {
        // Once a link is previewed, the preview is what matters: the intro steps aside so it stays in view.
        if model.check == nil { Section {
            VStack(alignment: .leading, spacing: OP.S.xs) {
                Label(L("capture.eyebrow"), systemImage: "link").font(OP.F.captionBold).foregroundStyle(OP.C.accent)
                Text(L("capture.title")).font(OP.F.h2).foregroundStyle(OP.C.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text(L("capture.lead")).font(OP.F.sub).foregroundStyle(OP.C.sub)
            }
            .padding(.vertical, OP.S.xxs)
        } }
        Section {
            TextField(text: $model.input, prompt: .opPrompt("https://")) { Text(L("capture.urlLabel")) }
                .font(OP.F.body)
                .keyboardType(.URL)
                .textContentType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($linkFocused)
                .onSubmit { Task { await model.runCheck(app.api) } }
                .frame(minHeight: OP.S.touch)
                .accessibilityLabel(L("capture.urlLabel"))
                .accessibilityIdentifier("capture.url")
            AdaptiveRow(spacing: OP.S.s) {
                // System Paste control: the tap itself authorises the read, so iOS shows no "Allow Paste" prompt
                // (a custom button's UIPasteboard read is prompted, and denied when the prompt cannot show).
                PasteButton(supportedContentTypes: [.url, .plainText]) { providers in
                    Task { @MainActor in applyPasted(await Self.pastedText(providers)) }
                }
                .labelStyle(.titleAndIcon)
                .buttonBorderShape(.capsule)
                .tint(OP.C.accent)
                .frame(minHeight: OP.S.touch)
                .accessibilityHint(L("capture.paste.a11y"))
                .accessibilityIdentifier("capture.paste")
                Button { linkFocused = false; Task { await model.runCheck(app.api) } } label: {
                    if model.busy && model.check == nil { ProgressView().tint(OP.C.onAccent).accessibilityLabel(L("capture.checking")) }
                    else { Text(L("capture.check")) }
                }
                .buttonStyle(.opPrimary)
                .disabled(model.busy || model.input.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityIdentifier("capture.check")
            }
            .listRowBackground(Color.clear)
            if pasteEmpty { Text(L("capture.paste.empty")).font(OP.F.caption).foregroundStyle(OP.C.sub) }
            if let e = model.error, model.check == nil { InlineError(error: e).accessibilityIdentifier("capture.error") }
        } header: { FormHeader(L("capture.urlLabel")) } footer: { FormFooter(L("capture.urlHint")) }

        if let check = model.check { previewSections(check) }

        if app.isSignedIn, !model.recent.isEmpty {
            Section {
                ForEach(model.recent) { r in
                    Button { Task { await model.open(id: r.id, app.api) } } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(CaptureFlow.value(of: "title", in: r.fields) ?? r.host ?? r.url)
                                    .font(OP.F.headline).foregroundStyle(OP.C.ink).lineLimit(2)
                                Text(L("capture.state.\(r.state.rawValue)")).font(OP.F.caption).foregroundStyle(OP.C.sub)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").foregroundStyle(OP.C.sub).accessibilityHidden(true)
                        }
                        .frame(minHeight: OP.S.touch)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                }
            } header: { ListSectionHeader(title: L("capture.recent")) }
        }

        Section {
            Label(L("capture.privacy"), systemImage: "checkmark.shield").font(OP.F.caption).foregroundStyle(OP.C.sub)
        }
    }

    @ViewBuilder private func previewSections(_ check: CaptureCheck) -> some View {
        Section {
            VStack(alignment: .leading, spacing: OP.S.xs) {
                Text(L("capture.willSend")).font(OP.F.subBold).foregroundStyle(OP.C.ink)
                Text(check.url).font(.system(.footnote, design: .monospaced)).foregroundStyle(OP.C.ink)
                    .textSelection(.enabled)
                    .padding(OP.S.xs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(OP.C.bg2, in: RoundedRectangle(cornerRadius: OP.R.sm))
                    .accessibilityIdentifier("capture.cleanUrl")
                if check.removed.isEmpty {
                    Text(L("capture.noneRemoved")).font(OP.F.caption).foregroundStyle(OP.C.sub)
                } else {
                    Label(Lf("capture.removed %lld %@", check.removed.count, check.removed.joined(separator: ", ")), systemImage: "scissors")
                        .font(OP.F.caption).foregroundStyle(OP.C.sub)
                        .accessibilityIdentifier("capture.removed")
                }
            }
            .padding(.vertical, OP.S.xxs)
            .accessibilityElement(children: .combine)
        } header: { FormHeader(check.host) }

        if let e = check.event {
            Section { EventFactsView(event: e) }
        } else if !app.isSignedIn {
            Section { Text(L("capture.guestNoMatch")).font(OP.F.sub).foregroundStyle(OP.C.ink) }
        }

        Section {
            switch model.nextAction(signedIn: app.isSignedIn) {
            case .signInToSave:
                Text(L("capture.signInToSave")).font(OP.F.sub).foregroundStyle(OP.C.sub)
                Button(L("auth.signIn")) { app.presentSignIn() }
                    .buttonStyle(.opPrimary)
                    .accessibilityIdentifier("capture.signIn")
            default:
                Button { Task { await model.createCapture(app.api) } } label: {
                    if model.busy { ProgressView().tint(OP.C.onAccent).accessibilityLabel(L("capture.checking")) }
                    else { Text(L("capture.save")) }
                }
                .buttonStyle(.opPrimary)
                .disabled(model.busy)
                .accessibilityIdentifier("capture.create")
                if let e = model.error { InlineError(error: e) }
            }
        }
        .listRowBackground(Color.clear)
    }

    private func applyPasted(_ text: String?) {
        if let link = CaptureFlow.sharedLink([text]) ?? text?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty {
            model.input = link
            pasteEmpty = false
        } else {
            pasteEmpty = true
        }
    }

    /// The pasted link (URL first) or text, from what the Paste control hands over.
    private static func pastedText(_ providers: [NSItemProvider]) async -> String? {
        for p in providers {
            if p.canLoadObject(ofClass: URL.self), let url = await load(URL.self, from: p) { return url.absoluteString }
            if p.canLoadObject(ofClass: String.self), let text = await load(String.self, from: p) { return text }
        }
        return nil
    }

    private static func load<T: _ObjectiveCBridgeable>(_ type: T.Type, from p: NSItemProvider) async -> T?
    where T._ObjectiveCType: NSItemProviderReading {
        await withCheckedContinuation { cont in _ = p.loadObject(ofClass: type) { value, _ in cont.resume(returning: value) } }
    }

    // MARK: Resume

    @ViewBuilder private var resumeSections: some View {
        if !app.isRestoring && !app.isSignedIn {
            Section {
                Text(L("capture.resumeSignIn")).font(OP.F.body)
                Button(L("auth.signIn")) { app.presentSignIn() }.buttonStyle(.opPrimary)
                    .accessibilityIdentifier("capture.resume.signIn")
            }
        } else if let e = model.resumeError {
            Section {
                Label(L(e.code == "expired" ? "capture.resumeExpired" : (e == .offline ? "state.offline.title" : "capture.resumeInvalid")),
                      systemImage: "exclamationmark.triangle")
                    .font(OP.F.bodyBold)
                    .accessibilityIdentifier("capture.resume.error")
                NavigationLink(value: Route.capture(nil)) { Text(L("capture.startNew")) }
                    .frame(minHeight: OP.S.touch)
            }
        } else {
            Section { LoadingView() }
        }
    }

    // MARK: Capture

    @ViewBuilder private func captureSections(_ c: Capture) -> some View {
        Section {
            VStack(alignment: .leading, spacing: OP.S.xs) {
                AdaptiveRow {
                    Badge(text: L("capture.state.\(c.state.rawValue)"), systemImage: stateIcon(c.state), tone: c.state == .confirmed || c.state == .matched ? .success : .accent)
                        .accessibilityIdentifier("capture.state")
                    if let host = c.host { Text(host).font(OP.F.captionBold).foregroundStyle(OP.C.sub) }
                }
                Text(c.url).font(.system(.footnote, design: .monospaced)).foregroundStyle(OP.C.ink).lineLimit(3)
                    .textSelection(.enabled)
            }
            .accessibilityElement(children: .combine)
            if LinkPolicy.captureRefusal(c.url) == nil, let url = URL(string: c.url), url.scheme == "https" {
                Button { safari = IdentifiableURL(url: url) } label: { Label(L("capture.openSource"), systemImage: "safari") }
                    .frame(minHeight: OP.S.touch)
                    .accessibilityHint(L("a11y.opensWebsite"))
            }
        } header: { FormHeader(L("capture.source")) }

        if let n = model.notice {
            Section {
                Label(n, systemImage: "arrow.triangle.2.circlepath").font(OP.F.sub).foregroundStyle(OP.C.amber)
                    .accessibilityIdentifier("capture.notice")
            }
        }

        switch model.nextAction(signedIn: app.isSignedIn) {
        case .viewReceipt:
            receiptSection(c)
        case .addMatchedToPlan:
            if let e = c.event { Section { EventFactsView(event: e) } }
            if CaptureFlow.canConfirm(c, hasUnsavedEdits: false) { planSection(c) }
            else if c.event?.isCancelled != true { Section { Text(L("capability.unavailable")) } }
        case .completeDraft, .fillManually:
            draftSections(c)
            if c.fields.cancelled != true && c.state != .unknown { planSection(c) }
        default:
            EmptyView()
        }

        if model.canHandOff, app.isSignedIn { handoffSection }

        if c.state != .confirmed {
            Section {
                if let d = OPJSON.date(c.expiresAt) {
                    Text(Lf("capture.expires %@", L10n.dateTime(d))).font(OP.F.caption).foregroundStyle(OP.C.sub)
                }
                Button(role: .destructive) { confirmDiscard = true } label: { Label(L("capture.discard"), systemImage: "trash") }
                    .frame(minHeight: OP.S.touch)
                    .disabled(model.busy)
                    .accessibilityIdentifier("capture.discard")
            }
        } else {
            Section {
                Button { model.reset(); form = DraftForm(); target = .new; newPlanTitle = ""; Task { await model.loadRecent(app.api); await model.loadPlans(app.api) } } label: {
                    Label(L("capture.startNew"), systemImage: "link.badge.plus")
                }
                .frame(minHeight: OP.S.touch)
                .accessibilityIdentifier("capture.startNew")
            }
        }
    }

    // MARK: Continue on another device

    /// A short-lived resume link for this account only. Shared with the system share sheet or copied;
    /// "Stop sharing" revokes it immediately.
    @ViewBuilder private var handoffSection: some View {
        Section {
            if let h = model.handoff, let link = h.link {
                VStack(alignment: .leading, spacing: OP.S.xs) {
                    Text(L("capture.handoff.ready")).font(OP.F.bodyBold).foregroundStyle(OP.C.ink)
                    Text(link.absoluteString)
                        .font(OP.F.caption.monospaced()).foregroundStyle(OP.C.sub)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("capture.handoff.link")
                    if let d = h.expiry {
                        Text(Lf("capture.handoff.expires %@", L10n.time(d)))
                            .font(OP.F.caption).foregroundStyle(OP.C.sub)
                            .accessibilityIdentifier("capture.handoff.expires")
                    }
                    Text(L("capture.handoff.private")).font(OP.F.caption).foregroundStyle(OP.C.sub)
                }
                .padding(.vertical, OP.S.xs)
                ShareLink(item: link, subject: Text(L("capture.handoff.subject"))) {
                    Label(L("capture.handoff.share"), systemImage: "square.and.arrow.up")
                }
                .frame(minHeight: OP.S.touch)
                .accessibilityIdentifier("capture.handoff.share")
                Button {
                    UIPasteboard.general.url = link
                    linkCopied = true
                } label: {
                    Label(L(linkCopied ? "capture.handoff.copied" : "capture.handoff.copy"), systemImage: linkCopied ? "checkmark" : "doc.on.doc")
                }
                .frame(minHeight: OP.S.touch)
                .accessibilityIdentifier("capture.handoff.copy")
                Button(role: .destructive) { linkCopied = false; Task { await model.stopHandoff(app.api) } } label: {
                    Label(L("capture.handoff.stop"), systemImage: "link.badge.minus")
                }
                .frame(minHeight: OP.S.touch)
                .disabled(model.busy)
                .accessibilityIdentifier("capture.handoff.stop")
            } else {
                Button { linkCopied = false; Task { await model.startHandoff(app.api) } } label: {
                    Label(L("capture.handoff.start"), systemImage: "iphone.and.arrow.forward")
                }
                .frame(minHeight: OP.S.touch)
                .disabled(model.busy)
                .accessibilityIdentifier("capture.handoff.start")
            }
        } header: {
            ListSectionHeader(title: L("capture.handoff.title"))
        } footer: {
            if model.handoff == nil { Text(L("capture.handoff.hint")).font(OP.F.caption) }
        }
    }

    private func stateIcon(_ s: CaptureState) -> String {
        switch s {
        case .matched: "checkmark.seal"
        case .draft: "doc.text"
        case .manual, .unknown: "square.and.pencil"
        case .confirmed: "checkmark.circle"
        }
    }

    @ViewBuilder private func receiptSection(_ c: Capture) -> some View {
        if let r = c.receipt {
            Section {
                VStack(alignment: .leading, spacing: OP.S.xs) {
                    Label(L("capture.done"), systemImage: "checkmark.circle.fill").font(OP.F.h3).foregroundStyle(OP.C.green)
                        .accessibilityIdentifier("capture.done")
                    Text(Lf("capture.doneBody %@", L10n.dateTime(OPJSON.date(r.confirmedAt) ?? Date()))).font(OP.F.sub).foregroundStyle(OP.C.sub)
                }
                .accessibilityElement(children: .combine)
                Button { app.navigate(.route(.plan(r.planId))) } label: { Label(L("capture.openPlan"), systemImage: "list.bullet.rectangle") }
                    .buttonStyle(.opPrimary)
                    .listRowBackground(Color.clear)
                    .accessibilityIdentifier("capture.openPlan")
            }
        }
    }

    // MARK: Draft

    @ViewBuilder private func draftSections(_ c: Capture) -> some View {
        let fromPage = CaptureFlow.fromPage(c).map { L("capture.field.\($0)") }
        Section {
            if c.state == .manual || c.state == .unknown {
                Label(L("capture.manual"), systemImage: "exclamationmark.bubble").font(OP.F.sub).foregroundStyle(OP.C.ink)
            } else {
                Text(fromPage.isEmpty ? L("capture.draftHint") : Lf("capture.fromPage %@", fromPage.joined(separator: ", ")))
                    .font(OP.F.sub).foregroundStyle(OP.C.sub)
            }
            if c.fields.cancelled == true {
                Label(L("capture.sourceCancelled"), systemImage: "exclamationmark.triangle.fill").font(OP.F.subBold).foregroundStyle(OP.C.red)
            }

            field(c, "title") {
                TextField(text: $form.title, prompt: .opPrompt(L("capture.field.title"))) { Text(L("capture.field.title")) }
                    .accessibilityIdentifier("capture.field.title")
            }
            field(c, "starts_at") {
                VStack(alignment: .leading, spacing: OP.S.xs) {
                    Toggle(L("capture.startKnown"), isOn: $form.hasStart.animation())
                        .onChange(of: form.hasStart) { _, on in
                            if on && form.timezone.trimmingCharacters(in: .whitespaces).isEmpty { form.timezone = TimeZone.current.identifier }
                        }
                        .accessibilityIdentifier("capture.startKnown")
                    if form.hasStart {
                        DatePicker(L("capture.field.starts_at"), selection: $form.start)
                            .environment(\.timeZone, TimeZone(identifier: form.timezone) ?? .current)
                    }
                }
            }
            field(c, "timezone") {
                TextField(text: $form.timezone, prompt: .opPrompt(L("capture.tzHint"))) { Text(L("capture.field.timezone")) }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            field(c, "venue") {
                TextField(text: $form.venue, prompt: .opPrompt(L("capture.field.venue"))) { Text(L("capture.field.venue")) }
            }
            field(c, "notes") {
                TextField(text: $form.notes, prompt: .opPrompt(L("capture.field.notes")), axis: .vertical) { Text(L("capture.field.notes")) }
                    .lineLimit(2...6)
            }

            if c.fields.isFree != nil || c.fields.price != nil {
                Text(c.fields.isFree == true ? L("capture.free")
                     : Lf("capture.price %@", [c.fields.price, c.fields.currency].compactMap { $0 }.joined(separator: " ")))
                    .font(OP.F.sub) + Text(" · \(L("capture.checkSource"))").font(OP.F.caption).foregroundStyle(OP.C.sub)
            }
            let missing = CaptureFlow.missing(c)
            if !missing.isEmpty {
                Text(Lf("capture.unknown %@", missing.map { L("capture.field.\($0)") }.joined(separator: ", ")))
                    .font(OP.F.caption).foregroundStyle(OP.C.sub)
                    .accessibilityIdentifier("capture.unknown")
            }
            if form.isDirty(c) {
                Button { Task { await model.save(form.patch(revision: c.revision), app.api) } } label: {
                    if model.busy { ProgressView() } else { Text(L("capture.saveDraft")) }
                }
                .buttonStyle(.opSecondary)
                .disabled(model.busy || form.title.trimmingCharacters(in: .whitespaces).isEmpty && CaptureFlow.value(of: "title", in: c.fields) != nil)
                .listRowBackground(Color.clear)
                .accessibilityIdentifier("capture.saveDraft")
            }
        } header: { FormHeader(L("capture.draftTitle")) }
    }

    /// A draft field with its origin: read from the page, edited by the member, or still unknown.
    private func field<Content: View>(_ c: Capture, _ name: String, @ViewBuilder content: () -> Content) -> some View {
        let origin = CaptureFlow.origin(of: name, in: c)
        return VStack(alignment: .leading, spacing: OP.S.xxs) {
            HStack(spacing: OP.S.xs) {
                Text(L("capture.field.\(name)")).font(OP.F.captionBold).foregroundStyle(OP.C.sub)
                    .textCase(nil)
                Spacer(minLength: 0)
                switch origin {
                case .page: Badge(text: L("capture.origin.page"), systemImage: "doc.text.magnifyingglass", tone: .accent)
                case .member: Badge(text: L("capture.origin.member"), systemImage: "person", tone: .neutral)
                case .unknown: Badge(text: L("capture.origin.unknown"), systemImage: "questionmark.circle", tone: .warning)
                }
            }
            .accessibilityElement(children: .combine)
            content().font(OP.F.body)
        }
        .padding(.vertical, OP.S.xxs)
    }

    // MARK: Plan

    @ViewBuilder private func planSection(_ c: Capture) -> some View {
        let dirty = c.isEditable && form.isDirty(c)
        Section {
            switch model.plans {
            case .idle, .loading:
                HStack(spacing: OP.S.s) { ProgressView(); Text(L("state.loading")).font(OP.F.sub) }
            case .failed(let e):
                InlineError(error: e)
                Button(L("state.retry")) { Task { await model.loadPlans(app.api) } }
            case .loaded(let plans):
                Picker(selection: $target) {
                    Text(L("capture.newPlan")).tag(CapturePlanTarget.new)
                    ForEach(plans) { p in Text(p.title).tag(CapturePlanTarget.existing(p.id)) }
                } label: { Text(L("capture.plan")).font(OP.F.body) }
                .onChange(of: target) { _, _ in model.targetChanged() }
                .accessibilityIdentifier("capture.plan")
            }
            if target == .new {
                TextField(text: $newPlanTitle,
                          prompt: .opPrompt(CaptureFlow.value(of: "title", in: c.fields) ?? c.event?.title ?? L("capture.defaultPlan"))) {
                    Text(L("capture.newPlanTitle"))
                }
                .accessibilityLabel(L("capture.newPlanTitle"))
                .accessibilityIdentifier("capture.newPlanTitle")
            }
            Button { Task { await model.confirm(target: target, newPlanTitle: newPlanTitle, defaultTitle: L("capture.defaultPlan"), app.api) } } label: {
                if model.busy { ProgressView().tint(OP.C.onAccent).accessibilityLabel(L("capture.saving")) }
                else { Label(L("capture.confirm"), systemImage: "calendar.badge.plus") }
            }
            .buttonStyle(.opPrimary)
            .disabled(model.busy || !CaptureFlow.canConfirm(c, hasUnsavedEdits: dirty))
            .listRowBackground(Color.clear)
            .accessibilityIdentifier("capture.confirm")
            if dirty {
                Text(L("capture.saveFirst")).font(OP.F.caption).foregroundStyle(OP.C.sub)
            } else if c.isEditable && CaptureFlow.value(of: "title", in: c.fields) == nil {
                Text(L("error.title_required")).font(OP.F.caption).foregroundStyle(OP.C.sub)
            }
            if let e = model.error { InlineError(error: e).accessibilityIdentifier("capture.error") }
        } header: { FormHeader(L("capture.addTitle")) } footer: { FormFooter(L("capture.privateNote")) }
    }
}

/// Verified facts of the matched OpenPride event.
struct EventFactsView: View {
    let event: CaptureEventFacts
    var body: some View {
        VStack(alignment: .leading, spacing: OP.S.xs) {
            Label(L("capture.matched"), systemImage: "checkmark.seal.fill").font(OP.F.captionBold).foregroundStyle(OP.C.green)
            Text(event.title).font(OP.F.h3).foregroundStyle(OP.C.ink).accessibilityIdentifier("capture.event.title")
            if let d = OPJSON.date(event.startsAt) {
                Label(L10n.dateTime(d, tz: event.timezone), systemImage: "calendar").font(OP.F.sub).foregroundStyle(OP.C.sub)
            }
            if let place = [event.venueName, event.city].compactMap({ $0?.nilIfEmpty }).joined(separator: ", ").nilIfEmpty {
                Label(place, systemImage: "mappin.and.ellipse").font(OP.F.sub).foregroundStyle(OP.C.sub)
            }
            if event.isCancelled {
                Label(L("capture.cancelled"), systemImage: "exclamationmark.triangle.fill").font(OP.F.subBold).foregroundStyle(OP.C.red)
            }
            if let v = OPJSON.date(event.lastVerifiedAt) {
                Text(Lf("capture.verified %@", L10n.dateTime(v))).font(OP.F.caption).foregroundStyle(OP.C.sub)
            }
        }
        .padding(.vertical, OP.S.xxs)
        .accessibilityElement(children: .combine)
        NavigationLink(value: Route.event(event.slug)) { Text(L("capture.openEvent")).font(OP.F.bodyBold) }
            .frame(minHeight: OP.S.touch)
            .accessibilityIdentifier("capture.openEvent")
    }
}

/// Editable copy of the draft fields. Empty means unknown; nothing is pre-filled that the server did not send.
struct DraftForm: Equatable {
    var title = ""
    var hasStart = false
    var start = Date()
    var timezone = ""
    var venue = ""
    var notes = ""
    private var originalStart: String?

    init() {}

    init(_ c: Capture) {
        let d = c.fields
        title = d.title ?? ""
        timezone = d.timezone ?? ""
        venue = d.venue ?? ""
        notes = d.notes ?? ""
        originalStart = d.startsAt?.nilIfEmpty
        if let s = CaptureFlow.date(fromDraft: d.startsAt, timezone: d.timezone) { hasStart = true; start = s }
    }

    private var startString: String? { hasStart ? CaptureFlow.draftString(from: start, timezone: timezone.nilIfEmpty) : nil }

    func isDirty(_ c: Capture) -> Bool {
        guard c.isEditable else { return false }
        let d = c.fields
        let startChanged: Bool = {
            switch (originalStart, startString) {
            case (nil, nil): return false
            case (let o?, let n?): return CaptureFlow.date(fromDraft: o, timezone: d.timezone) != CaptureFlow.date(fromDraft: n, timezone: timezone.nilIfEmpty)
            default: return true
            }
        }()
        return title.trimmingCharacters(in: .whitespaces) != (d.title ?? "")
            || timezone.trimmingCharacters(in: .whitespaces) != (d.timezone ?? "")
            || venue.trimmingCharacters(in: .whitespaces) != (d.venue ?? "")
            || notes != (d.notes ?? "")
            || startChanged
    }

    func patch(revision: Int) -> CapturePatch {
        let tz = timezone.trimmingCharacters(in: .whitespaces).nilIfEmpty
        // Keep the server's original string when the member did not change the start.
        let start: String? = {
            guard hasStart else { return nil }
            if let o = originalStart, CaptureFlow.date(fromDraft: o, timezone: tz) == self.start { return o }
            return CaptureFlow.draftString(from: self.start, timezone: tz)
        }()
        return CapturePatch(revision: revision,
                            title: title.trimmingCharacters(in: .whitespaces).nilIfEmpty,
                            startsAt: start,
                            timezone: tz,
                            venue: venue.trimmingCharacters(in: .whitespaces).nilIfEmpty,
                            notes: String(notes.prefix(1000)))
    }
}
