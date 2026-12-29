import AuthenticationServices
import SwiftUI

struct SignInScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var mode: Mode = .signIn
    @State private var email = ""
    @State private var password = ""
    @State private var displayName = ""
    @State private var acceptTerms = false
    @State private var apple: AppleChallenge?
    @State private var appleAttempt: AppleChallenge?
    @State private var busy = false
    @State private var error: APIError?
    @State private var safari: IdentifiableURL?
    @FocusState private var focus: Field?

    enum Field { case displayName, email, password }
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
                    PhotoPanel(photo: .pride, minHeight: 168) {
                        Text(mode == .signIn ? L("auth.signIn.title") : L("auth.signUp.title")).font(OP.F.hero)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("auth.title")
                    }
                    SegmentedChoice(label: L("auth.mode"), selection: $mode,
                                    options: [(Mode.signIn, L("auth.signIn")), (Mode.signUp, L("auth.signUp"))])
                        .accessibilityIdentifier("auth.mode")

                    VStack(spacing: OP.S.s) {
                        if mode == .signUp {
                            field(L("auth.displayName"), text: $displayName, focus: .displayName, next: .email)
                                .textContentType(.nickname)
                                .accessibilityIdentifier("auth.displayName")
                        }
                        field(L("auth.email"), text: $email, focus: .email, next: .password)
                            .textContentType(.username)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("auth.email")
                        SecureField(L("auth.password"), text: $password, prompt: .opPrompt(L("auth.password")))
                            .focused($focus, equals: .password)
                            .textContentType(mode == .signUp ? .newPassword : .password)
                            .modifier(FieldStyle())
                            .accessibilityIdentifier("auth.password")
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
                        .accessibilityIdentifier("auth.acceptTerms")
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

                    #if OPENPRIDE_APPLE_LOGIN
                    if mode == .signIn, let challenge = apple {
                        SignInWithAppleButton(.signIn) { request in
                            appleAttempt = challenge
                            request.nonce = challenge.nonce
                            request.state = challenge.nonce
                            error = nil
                        } onCompletion: { result in
                            let attempt = appleAttempt
                            appleAttempt = nil
                            guard let attempt, case .success(let authorization) = result,
                                  let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                                  credential.state == attempt.nonce,
                                  let data = credential.identityToken,
                                  let token = String(data: data, encoding: .utf8) else {
                                if case .failure(let e) = result, (e as? ASAuthorizationError)?.code == .canceled { return }
                                error = .invalid("invalid_credentials")
                                return
                            }
                            busy = true
                            apple = nil
                            Task {
                                defer { busy = false }
                                do {
                                    try await app.signInWithApple(ticket: attempt.ticket, token: token)
                                    password = ""
                                    dismiss()
                                } catch {
                                    self.error = error.asAPIError
                                }
                            }
                        }
                        .frame(height: 52)
                        .disabled(busy)
                    }
                    #endif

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
                ToolbarItem(placement: .cancellationAction) { Button(L("common.close")) { dismiss() }.accessibilityIdentifier("auth.close") }
            }
            #if OPENPRIDE_APPLE_LOGIN
            .task(id: mode == .signIn && !busy) {
                apple = nil
                guard mode == .signIn, !busy else { return }
                while !Task.isCancelled {
                    guard let challenge = try? await app.api.appleChallenge(),
                          challenge.matches(Bundle.main.bundleIdentifier), !Task.isCancelled else { return }
                    apple = challenge
                    do { try await Task.sleep(for: .seconds(240)) } catch { return }
                }
            }
            #endif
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

    /// Wraps onto more lines instead of scrolling sideways, so a long address stays fully visible at large
    /// text sizes (the accessibility audit reported the one-line field as clipped). Return moves to the next
    /// field instead of inserting a line break.
    private func field(_ title: String, text: Binding<String>, focus field: Field, next: Field) -> some View {
        TextField(title, text: Binding(get: { text.wrappedValue }, set: { value in
            if value.contains("\n") { focus = next }
            text.wrappedValue = value.replacingOccurrences(of: "\n", with: "")
        }), prompt: .opPrompt(title), axis: .vertical)
            .lineLimit(1...4)
            .focused($focus, equals: field)
            .submitLabel(.next)
            .modifier(FieldStyle())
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
