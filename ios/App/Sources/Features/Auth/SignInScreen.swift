import SwiftUI

struct SignInScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var mode: Mode = .signIn
    @State private var email = ""
    @State private var password = ""
    @State private var displayName = ""
    @State private var acceptTerms = false
    @State private var busy = false
    @State private var error: APIError?
    @State private var safari: IdentifiableURL?

    enum Mode: String, CaseIterable { case signIn, signUp }

    private var canSubmit: Bool {
        let okEmail = email.contains("@") && email.contains(".")
        switch mode {
        case .signIn: return okEmail && !password.isEmpty && !busy
        case .signUp: return okEmail && password.count >= 10 && !displayName.trimmingCharacters(in: .whitespaces).isEmpty && acceptTerms && !busy
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: OP.S.l) {
                    PrideBar()
                    Text(mode == .signIn ? L("auth.signIn.title") : L("auth.signUp.title")).font(OP.F.h1)
                    SegmentedChoice(label: L("auth.mode"), selection: $mode,
                                    options: [(Mode.signIn, L("auth.signIn")), (Mode.signUp, L("auth.signUp"))])

                    VStack(spacing: OP.S.s) {
                        if mode == .signUp {
                            field(L("auth.displayName"), text: $displayName)
                                .textContentType(.nickname)
                        }
                        field(L("auth.email"), text: $email)
                            .textContentType(.username)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField(L("auth.password"), text: $password)
                            .textContentType(mode == .signUp ? .newPassword : .password)
                            .modifier(FieldStyle())
                        if mode == .signUp {
                            Text(L("auth.password.hint")).font(OP.F.caption).foregroundStyle(OP.C.sub)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    if mode == .signUp {
                        Toggle(isOn: $acceptTerms) {
                            Text(L("auth.acceptTerms")).font(OP.F.sub)
                        }
                        .tint(OP.C.accent)
                    }

                    if let error { InlineError(error: error) }

                    Button {
                        Task { await submit() }
                    } label: {
                        if busy { ProgressView().tint(OP.C.onAccent) } else { Text(mode == .signIn ? L("auth.signIn") : L("auth.signUp")) }
                    }
                    .buttonStyle(.opPrimary)
                    .disabled(!canSubmit)
                    .accessibilityIdentifier("auth.submit")

                    AdaptiveRow(spacing: OP.S.m) {
                        legalLink(L("legal.privacy"), "/privacy")
                        legalLink(L("legal.terms"), "/terms")
                    }

                    Text(L("auth.notDating")).font(OP.F.caption).foregroundStyle(OP.C.sub)
                }
                .padding(OP.S.gutter)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(OP.C.bg)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("common.close")) { dismiss() } }
            }
            .safariSheet($safari)
            .onChange(of: mode) { error = nil }
        }
    }

    /// Text link with a full 44pt hit area (the bare text was only ~18pt tall).
    private func legalLink(_ title: String, _ path: String) -> some View {
        Button { safari = IdentifiableURL(url: app.environment.web(path)) } label: {
            Text(title).font(OP.F.subBold)
                .frame(minWidth: OP.S.touch, minHeight: OP.S.touch, alignment: .leading)
                .contentShape(Rectangle())
        }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text).modifier(FieldStyle())
    }

    private func submit() async {
        busy = true; error = nil
        defer { busy = false }
        do {
            switch mode {
            case .signIn: try await app.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
            case .signUp: try await app.signUp(email: email.trimmingCharacters(in: .whitespaces), password: password, displayName: displayName.trimmingCharacters(in: .whitespaces))
            }
            password = ""
            dismiss()
        } catch {
            self.error = error.asAPIError
        }
    }
}

struct FieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(OP.F.body)
            .padding(.horizontal, OP.S.m)
            .frame(minHeight: OP.S.touch + 4)
            .background(OP.C.bg2, in: RoundedRectangle(cornerRadius: OP.R.sm))
            .overlay(RoundedRectangle(cornerRadius: OP.R.sm).stroke(OP.C.line))
    }
}
