import SwiftUI

enum PassportErrors {
    static func message(_ e: APIError) -> String {
        switch e.code {
        case "passport_paused": return L("passport.error.paused")
        case "passport_disabled": return L("passport.error.disabled")
        case "ref_not_found": return L("passport.error.ref")
        default: return L("state.error.message")
        }
    }
    static func icon(_ kind: String) -> String {
        switch kind {
        case "saved": "bookmark"
        case "experience": "sparkles"
        case "note": "note.text"
        case "checkin_self": "hand.raised"
        case "milestone": "flag"
        default: "circle"
        }
    }
    /// `yyyy-MM-dd` in the member's own time zone (the day they chose, not UTC).
    static func localDay(_ d: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }
}

/// Pride Passport: a private, member-owned collection. Nothing here is public, inferred or
/// location-based; a check-in is an explicit, self-reported entry. Sharing is per item and revocable.
struct PassportScreen: View {
    @Environment(AppModel.self) private var app
    @State private var state: LoadState<PassportResponse> = .idle
    @State private var showAdd = false
    @State private var showSettings = false
    @State private var shareLinks: [String: URL] = [:]   // entry id → link, in memory only (shown once)
    @State private var actionError: String?
    @State private var busy: String?

    var body: some View {
        MemberOnly {
            List {
                Section {
                    Label(L("passport.private.banner"), systemImage: "lock.fill").font(OP.F.sub).foregroundStyle(OP.C.sub)
                }
                switch state {
                case .idle, .loading: LoadingView()
                case .failed(let e): ErrorStateView(error: e, retry: load)
                case .loaded(let p):
                    if !p.settings.enabled || p.settings.paused {
                        Section {
                            Label(p.settings.enabled ? L("passport.paused.banner") : L("passport.disabled.banner"), systemImage: "pause.circle")
                                .font(OP.F.subBold).foregroundStyle(OP.C.amber)
                        }
                    }
                    if p.entries.isEmpty {
                        EmptyStateView(title: L("passport.empty.title"), message: L("passport.empty.message"), systemImage: "book.closed")
                    } else {
                        FormSection(L("passport.entries")) {
                            ForEach(p.entries) { e in entryRow(e) }
                        }
                    }
                }
            }
            .opReadableListWidth()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel(L("passport.add"))
                        .disabled(state.value.map { !$0.settings.enabled || $0.settings.paused } ?? true)
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button { showSettings = true } label: { Label(L("passport.settings"), systemImage: "gearshape") }
                }
            }
            .task(id: app.sessionEpoch) { shareLinks = [:]; await load() }
            .refreshable { await load() }
            .sheet(isPresented: $showAdd) { PassportAddSheet { await load() } }
            .sheet(isPresented: $showSettings, onDismiss: { Task { await load() } }) {
                if let s = state.value?.settings { PassportSettingsSheet(settings: s) }
            }
            .alert(actionError ?? "", isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
                Button(L("common.ok"), role: .cancel) {}
            }
        }
        .navigationTitle(L("passport.title"))
    }

    private func entryRow(_ e: PassportEntry) -> some View {
        VStack(alignment: .leading, spacing: OP.S.xs) {
            HStack(spacing: OP.S.xs) {
                Badge(text: Lk("passport.kind", e.kind), systemImage: icon(e.kind), tone: e.isSelfReportedCheckIn ? .warning : .accent)
                if e.shared == true { Badge(text: L("passport.shared"), systemImage: "link") }
            }
            Text(e.title).font(OP.F.headline)
            if let b = e.body?.nilIfEmpty { Text(b).font(OP.F.sub).foregroundStyle(OP.C.sub) }
            if let d = OPJSON.date(e.occurredOn ?? e.createdAt) { Text(L10n.day(d)).font(OP.F.caption).foregroundStyle(OP.C.sub) }
            if e.isSelfReportedCheckIn {
                Label(L("passport.selfReported"), systemImage: "person.fill.questionmark").font(OP.F.caption).foregroundStyle(OP.C.amber)
            }
            if let refRoute = route(e) {
                NavigationLink(value: refRoute) { Text(L("passport.openRef")).font(OP.F.subBold) }
            }
            HStack(spacing: OP.S.s) {
                if let link = shareLinks[e.id] {
                    ShareLink(item: link) { Label(L("passport.shareLink"), systemImage: "square.and.arrow.up") }
                        .font(OP.F.subBold)
                }
                if e.shared == true {
                    Button(role: .destructive) { Task { await revoke(e) } } label: { Label(L("passport.revoke"), systemImage: "link.badge.plus") }
                        .font(OP.F.subBold)
                } else {
                    Button { Task { await share(e) } } label: { Label(L("passport.createLink"), systemImage: "link") }
                        .font(OP.F.subBold)
                        .disabled(busy == e.id)
                }
            }
            .buttonStyle(.borderless)
            .frame(minHeight: OP.S.touch)
            if shareLinks[e.id] != nil { Text(L("passport.shareOnce")).font(OP.F.caption).foregroundStyle(OP.C.sub) }
        }
        .padding(.vertical, OP.S.xxs)
        .swipeActions {
            Button(role: .destructive) { Task { await delete(e) } } label: { Label(L("common.delete"), systemImage: "trash") }
        }
        .accessibilityElement(children: .contain)
    }

    private func icon(_ k: String) -> String { PassportErrors.icon(k) }

    private func route(_ e: PassportEntry) -> Route? {
        guard let id = e.refId else { return nil }
        switch e.refKind {
        case "event": return .event(id)
        case "place": return .place(id)
        case "organization": return .organization(id)
        case "plan": return .plan(id)
        case "news": return .news(id)
        default: return nil
        }
    }

    private func share(_ e: PassportEntry) async {
        busy = e.id; defer { busy = nil }
        do {
            let r = try await app.api.sharePassportEntry(e.id)
            if let url = URL(string: r.url) { shareLinks[e.id] = url }
            await load()
        } catch { actionError = PassportErrors.message(error.asAPIError) }
    }
    private func revoke(_ e: PassportEntry) async {
        do { try await app.api.revokePassportShare(e.id); shareLinks[e.id] = nil; await load() }
        catch { actionError = PassportErrors.message(error.asAPIError) }
    }
    private func delete(_ e: PassportEntry) async {
        do { try await app.api.deletePassportEntry(e.id); shareLinks[e.id] = nil; await load() }
        catch { actionError = PassportErrors.message(error.asAPIError) }
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do { state = .loaded(try await app.api.passport()) }
        catch is CancellationError {}
        catch { state = .failed(error.asAPIError) }
    }
}

/// New private entry. A check-in is labelled as self-reported and never uses the device location.
private struct PassportAddSheet: View {
    var onSaved: () async -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var kind = "experience"
    @State private var title = ""
    @State private var text = ""
    @State private var hasDate = true
    @State private var date = Date()
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(L("passport.kind"), selection: $kind) {
                        ForEach(["experience", "note", "checkin_self", "milestone"], id: \.self) { Text(Lk("passport.kind", $0)).tag($0) }
                    }
                    if kind == "checkin_self" {
                        Label(L("passport.checkin.explain"), systemImage: "person.fill.questionmark").font(OP.F.caption).foregroundStyle(OP.C.amber)
                    }
                    TextField(L("passport.field.title"), text: $title, prompt: .opPrompt(L("passport.field.title"))).accessibilityIdentifier("passport.title")
                    TextField(L("passport.field.body"), text: $text, prompt: .opPrompt(L("passport.field.body")), axis: .vertical).lineLimit(3...8)
                    Toggle(L("passport.field.hasDate"), isOn: $hasDate)
                    if hasDate { DatePicker(L("passport.field.date"), selection: $date, in: ...Date().addingTimeInterval(86400 * 366), displayedComponents: .date) }
                } footer: { FormFooter(L("passport.private.note")) }
                if let error { Section { Text(error).foregroundStyle(OP.C.red) } }
            }
            .navigationTitle(L("passport.add"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("common.cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("common.save")) { Task { await save() } }
                        .disabled(saving || title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() async {
        saving = true; error = nil; defer { saving = false }
        do {
            _ = try await app.api.addPassportEntry(PassportEntryBody(
                kind: kind, title: String(title.trimmingCharacters(in: .whitespaces).prefix(140)),
                body: String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(4000)),
                occurredOn: hasDate ? PassportErrors.localDay(date) : nil, refKind: nil, refId: nil))
            await onSaved()
            dismiss()
        } catch { self.error = PassportErrors.message(error.asAPIError) }
    }
}

/// Enable / pause / retention, export and delete-all. Disabling revokes every share link server-side.
private struct PassportSettingsSheet: View {
    @State var settings: PassportSettings
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var error: String?
    @State private var exportFile: URL?
    @State private var exporting = false
    @State private var confirmDelete = false
    @State private var deletedCount: Int?

    private static let retentionOptions: [Int?] = [nil, 30, 90, 365, 730]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(L("passport.settings.enabled"), isOn: Binding(get: { settings.enabled }, set: { v in Task { await update(enabled: v) } }))
                    Toggle(L("passport.settings.paused"), isOn: Binding(get: { settings.paused }, set: { v in Task { await update(paused: v) } }))
                        .disabled(!settings.enabled)
                    Picker(L("passport.settings.retention"), selection: Binding(get: { settings.retentionDays }, set: { v in Task { await update(retention: v) } })) {
                        ForEach(Self.retentionOptions, id: \.self) { d in
                            Text(d.map { Lf("passport.retention.days", $0) } ?? L("passport.retention.forever")).tag(d)
                        }
                    }
                } footer: { FormFooter(L("passport.settings.footer")) }
                Section {
                    if let exportFile {
                        ShareLink(item: exportFile) { Label(L("privacy.export.share"), systemImage: "square.and.arrow.up") }
                    } else {
                        Button { Task { await export() } } label: {
                            HStack { Label(L("passport.export"), systemImage: "arrow.down.doc"); if exporting { Spacer(); ProgressView() } }
                        }.disabled(exporting)
                    }
                    Button(role: .destructive) { confirmDelete = true } label: { Label(L("passport.deleteAll"), systemImage: "trash") }
                    if let deletedCount { Text(Lf("passport.deleted", deletedCount)).font(OP.F.sub).foregroundStyle(OP.C.green) }
                } header: { FormHeader(L("privacy.data")) } footer: { FormFooter(L("passport.export.note")) }
                if let error { Section { Text(error).foregroundStyle(OP.C.red) } }
            }
            .disabled(saving)
            .navigationTitle(L("passport.settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("common.close")) { dismiss() } } }
            .confirmationDialog(L("passport.deleteAll.confirm"), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(L("passport.deleteAll"), role: .destructive) { Task { await deleteAll() } }
            } message: { Text(L("passport.deleteAll.message")) }
        }
    }

    private func update(enabled: Bool? = nil, paused: Bool? = nil, retention: Int?? = nil) async {
        saving = true; error = nil; defer { saving = false }
        do {
            settings = try await app.api.updatePassportSettings(PassportSettingsBody(
                enabled: enabled, paused: paused, retentionDays: retention ?? nil, sendRetention: retention != nil))
        } catch { self.error = PassportErrors.message(error.asAPIError) }
    }

    private func export() async {
        exporting = true; error = nil; defer { exporting = false }
        do {
            let data = try await app.api.exportPassport()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("openpride-passport.json")
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            app.privateTempFiles.append(url)
            exportFile = url
        } catch { self.error = PassportErrors.message(error.asAPIError) }
    }

    private func deleteAll() async {
        saving = true; error = nil; defer { saving = false }
        do { deletedCount = try await app.api.deleteAllPassport() }
        catch { self.error = PassportErrors.message(error.asAPIError) }
    }
}
