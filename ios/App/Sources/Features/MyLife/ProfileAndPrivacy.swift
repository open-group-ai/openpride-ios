import SwiftUI

struct ProfileEditorScreen: View {
    @Environment(AppModel.self) private var app
    @State private var displayName = ""
    @State private var chosenName = ""
    @State private var pronouns = ""
    @State private var bio = ""
    @State private var city = ""
    @State private var interests = ""
    @State private var languages = ""
    @State private var visibility: [String: String] = [:]
    @State private var loadedFor: String?
    @State private var saving = false
    @State private var saved = false
    @State private var error: APIError?

    var body: some View {
        MemberOnly {
            Form {
                Section(L("profile.public")) {
                    TextField(L("auth.displayName"), text: $displayName)
                    Text(L("profile.displayNameNote")).font(OP.F.caption).foregroundStyle(OP.C.sub)
                }
                fieldSection("chosen_name", L("profile.chosenName")) { TextField(L("profile.chosenName"), text: $chosenName) }
                fieldSection("pronouns", L("profile.pronouns")) { TextField(L("profile.pronouns.placeholder"), text: $pronouns) }
                fieldSection("bio", L("profile.bio")) { TextField(L("profile.bio"), text: $bio, axis: .vertical).lineLimit(3...8) }
                fieldSection("city", L("profile.city")) { TextField(L("profile.city"), text: $city) }
                fieldSection("interests", L("profile.interests")) { TextField(L("profile.commaSeparated"), text: $interests) }
                fieldSection("languages", L("profile.languages")) { TextField(L("profile.commaSeparated"), text: $languages) }
                if let error { Section { InlineError(error: error) } }
                if saved { Section { Label(L("profile.saved"), systemImage: "checkmark.circle.fill").foregroundStyle(OP.C.green) } }
                Section { Text(L("profile.visibilityNote")).font(OP.F.caption).foregroundStyle(OP.C.sub) }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("common.save")) { Task { await save() } }
                        .disabled(saving || displayName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear(perform: fill)
        }
        .navigationTitle(L("mylife.profile"))
    }

    private func fieldSection<F: View>(_ key: String, _ title: String, @ViewBuilder field: () -> F) -> some View {
        Section(title) {
            field()
            Picker(L("profile.visibleTo"), selection: Binding(get: { visibility[key] ?? "members" }, set: { visibility[key] = $0 })) {
                Text(L("visibility.public")).tag("public")
                Text(L("visibility.members")).tag("members")
                Text(L("visibility.private")).tag("private")
            }
        }
    }

    private func fill() {
        guard let u = app.user, loadedFor != u.id else { return }
        loadedFor = u.id
        displayName = u.displayName
        chosenName = u.chosenName ?? ""
        pronouns = u.pronouns ?? ""
        bio = u.bio ?? ""
        city = u.city ?? ""
        interests = (u.interests ?? []).joined(separator: ", ")
        languages = (u.languages ?? []).joined(separator: ", ")
        let v = u.visibility ?? ProfileVisibility()
        visibility = Dictionary(uniqueKeysWithValues: ProfileVisibility.fields.map { ($0, v.level($0)) })
    }

    private func list(_ s: String, max: Int) -> [String] {
        Array(s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(max))
    }

    private func save() async {
        saving = true; saved = false; error = nil; defer { saving = false }
        let patch = ProfilePatch(displayName: displayName.trimmingCharacters(in: .whitespaces),
                                 chosenName: chosenName, pronouns: pronouns, bio: bio, city: city,
                                 interests: list(interests, max: 20), languages: list(languages, max: 10),
                                 visibility: visibility)
        do {
            let r = try await app.api.updateProfile(patch)
            if let u = r.user { app.updateUser(u) }
            saved = true
        } catch { self.error = error.asAPIError }
    }
}

struct PrivacyScreen: View {
    @Environment(AppModel.self) private var app
    @State private var sessions: LoadState<[SessionInfo]> = .idle
    @State private var exporting = false
    @State private var exportFile: URL?
    @State private var deleteText = ""
    @State private var deleting = false
    @State private var error: APIError?
    @State private var safari: IdentifiableURL?

    var body: some View {
        MemberOnly {
            Form {
                Section(L("privacy.sessions")) {
                    StateSwitch(state: sessions, isEmpty: { $0.isEmpty }, emptyTitle: L("privacy.noSessions"), retry: loadSessions) { list in
                        ForEach(list) { s in
                            HStack {
                                VStack(alignment: .leading, spacing: OP.S.xxs) {
                                    Text(Self.device(s.userAgent)).font(OP.F.bodyBold)
                                    Text(Lf("privacy.lastSeen %@", L10n.relative(s.lastSeenAt))).font(OP.F.caption).foregroundStyle(OP.C.sub)
                                }
                                Spacer()
                                if s.current == true { Badge(text: L("privacy.thisDevice"), tone: .accent) }
                                else {
                                    Button(L("privacy.revoke"), role: .destructive) { Task { await revoke(s) } }
                                        .frame(minHeight: OP.S.touch)
                                }
                            }
                        }
                    }
                }
                Section {
                    NavigationLink(value: Route.blocks) {
                        Label(L("blocks.title"), systemImage: "hand.raised")
                    }
                    .frame(minHeight: OP.S.touch)
                    .accessibilityIdentifier("privacy.blocks")
                }
                Section {
                    if let exportFile {
                        ShareLink(item: exportFile) { Label(L("privacy.export.share"), systemImage: "square.and.arrow.up") }
                    } else {
                        Button { Task { await export() } } label: {
                            HStack { Label(L("privacy.export"), systemImage: "arrow.down.doc"); if exporting { Spacer(); ProgressView() } }
                        }
                        .disabled(exporting)
                    }
                } header: { Text(L("privacy.data")) } footer: { Text(L("privacy.export.note")) }
                Section {
                    Button(L("legal.privacy")) { safari = IdentifiableURL(url: app.environment.web("/privacy")) }
                    Button(L("legal.terms")) { safari = IdentifiableURL(url: app.environment.web("/terms")) }
                }
                Section {
                    Text(L("privacy.delete.message")).font(OP.F.sub)
                    TextField("DELETE", text: $deleteText)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .accessibilityLabel(L("privacy.delete.typeLabel"))
                    Button(role: .destructive) { Task { await deleteAccount() } } label: {
                        HStack { Text(L("privacy.delete.action")); if deleting { Spacer(); ProgressView() } }
                    }
                    .disabled(deleteText != "DELETE" || deleting)
                } header: { Text(L("privacy.delete.title")) }
                if let error { Section { InlineError(error: error) } }
            }
            .task(id: app.sessionEpoch) { await loadSessions() }
            .safariSheet($safari)
        }
        .navigationTitle(L("mylife.privacy"))
    }

    static func device(_ ua: String?) -> String {
        guard let ua, !ua.isEmpty else { return L("privacy.unknownDevice") }
        for (needle, name) in [("iPhone", "iPhone"), ("iPad", "iPad"), ("Android", "Android"), ("Macintosh", "Mac"), ("Windows", "Windows"), ("OpenPride", "OpenPride iOS")] where ua.contains(needle) {
            return name
        }
        return String(ua.prefix(40))
    }

    private func loadSessions() async {
        if sessions.value == nil { sessions = .loading }
        do { sessions = .loaded(try await app.api.sessions()) }
        catch is CancellationError {}
        catch { sessions = .failed(error.asAPIError) }
    }

    private func revoke(_ s: SessionInfo) async {
        error = nil
        do { try await app.api.revokeSession(s.id); await loadSessions() } catch { self.error = error.asAPIError }
    }

    private func export() async {
        exporting = true; error = nil; defer { exporting = false }
        do {
            let data = try await app.api.exportData()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("openpride-export.json")
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            app.privateTempFiles.append(url)
            exportFile = url
        } catch { self.error = error.asAPIError }
    }

    private func deleteAccount() async {
        guard deleteText == "DELETE" else { return }
        deleting = true; error = nil; defer { deleting = false }
        do { try await app.deleteAccount() } catch { self.error = error.asAPIError }
    }
}
