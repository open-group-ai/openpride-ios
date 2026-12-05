import SafariServices
import SwiftUI

// MARK: Brand

/// Thin six-colour pride spectrum. Decorative only (hidden from VoiceOver).
struct PrideBar: View {
    var height: CGFloat = 4
    var body: some View {
        HStack(spacing: 0) { ForEach(0..<OP.C.spectrum.count, id: \.self) { OP.C.spectrum[$0] } }
            .frame(height: height)
            .clipShape(Capsule())
            .accessibilityHidden(true)
    }
}

// MARK: Buttons

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(OP.F.button)
            .foregroundStyle(OP.C.onAccent)
            .frame(maxWidth: .infinity, minHeight: OP.S.touch)
            .padding(.horizontal, OP.S.m)
            .background(OP.C.accent.opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.4), in: RoundedRectangle(cornerRadius: OP.R.md))
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(OP.F.button)
            .foregroundStyle(OP.C.ink)
            .frame(maxWidth: .infinity, minHeight: OP.S.touch)
            .padding(.horizontal, OP.S.m)
            .background(configuration.isPressed ? OP.C.bg3 : OP.C.bg2, in: RoundedRectangle(cornerRadius: OP.R.md))
            .overlay(RoundedRectangle(cornerRadius: OP.R.md).stroke(OP.C.line))
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle { static var opPrimary: PrimaryButtonStyle { .init() } }
extension ButtonStyle where Self == SecondaryButtonStyle { static var opSecondary: SecondaryButtonStyle { .init() } }

/// Toggleable filter chip (≥44pt tall).
struct FilterChip: View {
    let title: String
    @Binding var isOn: Bool
    var body: some View {
        Button { isOn.toggle() } label: {
            Text(title)
                .font(OP.F.subBold)
                .foregroundStyle(isOn ? OP.C.onAccent : OP.C.ink)
                .padding(.horizontal, OP.S.m)
                .frame(minHeight: OP.S.touch)
                .background(isOn ? OP.C.accent : OP.C.bg2, in: Capsule())
                .overlay(Capsule().stroke(isOn ? Color.clear : OP.C.line))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }
}

// MARK: Badges

struct Badge: View {
    enum Tone { case accent, neutral, warning, success }
    let text: String
    var systemImage: String? = nil
    var tone: Tone = .neutral

    var body: some View {
        HStack(spacing: OP.S.xxs) {
            if let systemImage { Image(systemName: systemImage).imageScale(.small) }
            Text(text)
        }
        .font(OP.F.captionBold)
        .foregroundStyle(fg)
        .padding(.horizontal, OP.S.xs)
        .padding(.vertical, OP.S.xxs)
        .background(bg, in: Capsule())
    }
    private var fg: Color {
        switch tone { case .accent: OP.C.accent; case .neutral: OP.C.sub; case .warning: OP.C.amber; case .success: OP.C.green }
    }
    private var bg: Color {
        switch tone { case .accent: OP.C.accentSoft; case .neutral: OP.C.bg2; case .warning: OP.C.amberSoft; case .success: OP.C.bg2 }
    }
}

struct DemoBadge: View {
    var body: some View { Badge(text: L("badge.demo"), systemImage: "flask", tone: .warning).accessibilityLabel(L("badge.demo.a11y")) }
}

// MARK: Cards & sections

struct CardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(OP.S.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OP.C.card, in: RoundedRectangle(cornerRadius: OP.R.lg))
            .overlay(RoundedRectangle(cornerRadius: OP.R.lg).stroke(OP.C.line))
    }
}
extension View { func opCard() -> some View { modifier(CardModifier()) } }

struct SectionHeader: View {
    let title: String
    var body: some View {
        Text(title).font(OP.F.h3).foregroundStyle(OP.C.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: Event card

struct EventCard: View {
    let event: Event
    var body: some View {
        VStack(alignment: .leading, spacing: OP.S.xs) {
            HStack(spacing: OP.S.xs) {
                if let c = event.category { Badge(text: L10n.category(c), tone: .accent) }
                if event.isDemo == true { DemoBadge() }
                if event.isCancelled { Badge(text: L("event.cancelled"), tone: .warning) }
                Spacer(minLength: 0)
            }
            Text(event.title).font(OP.F.headline).foregroundStyle(OP.C.ink).multilineTextAlignment(.leading)
            Label(L10n.dateTime(event.startDate), systemImage: "calendar").font(OP.F.sub).foregroundStyle(OP.C.sub)
            if let place = [event.venueName, event.city].compactMap({ $0 }).filter({ !$0.isEmpty }).joined(separator: " · ").nilIfEmpty {
                Label(place, systemImage: "mappin.and.ellipse").font(OP.F.sub).foregroundStyle(OP.C.sub)
            }
            HStack(spacing: OP.S.xs) {
                Text(L10n.price(event)).font(OP.F.subBold).foregroundStyle(OP.C.ink)
                if event.familyFriendly == true { Badge(text: L("event.family"), systemImage: "figure.2.and.child.holdinghands") }
                if event.alcoholFree == true { Badge(text: L("event.alcoholFree"), systemImage: "drop") }
            }
            if event.isExternal { Text(L("event.externalSource")).font(OP.F.caption).foregroundStyle(OP.C.sub) }
        }
        .opCard()
        .accessibilityElement(children: .combine)
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

// MARK: States

enum LoadState<T> {
    case idle, loading, loaded(T), failed(APIError)

    var value: T? { if case .loaded(let v) = self { return v }; return nil }
    var isLoading: Bool { if case .loading = self { return true }; return false }
}

struct LoadingView: View {
    var body: some View {
        ProgressView(L("state.loading"))
            .font(OP.F.sub)
            .frame(maxWidth: .infinity, minHeight: 160)
            .accessibilityLabel(L("state.loading"))
    }
}

struct EmptyStateView: View {
    let title: String
    var message: String? = nil
    var systemImage: String = "sparkles"
    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            if let message { Text(message) }
        }
        .frame(minHeight: 200)
    }
}

struct ErrorStateView: View {
    let error: APIError
    var retry: (() async -> Void)?
    @Environment(AppModel.self) private var app

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: icon)
        } description: {
            Text(message)
        } actions: {
            if error == .unauthorized {
                Button(L("auth.signIn")) { app.presentSignIn() }.buttonStyle(.opPrimary).frame(maxWidth: 240)
            } else if let retry {
                Button(L("state.retry")) { Task { await retry() } }.buttonStyle(.opSecondary).frame(maxWidth: 240)
            }
        }
        .frame(minHeight: 220)
    }

    private var icon: String {
        switch error {
        case .offline: "wifi.slash"
        case .unauthorized: "person.crop.circle.badge.questionmark"
        case .forbidden: "lock"
        case .notFound: "questionmark.folder"
        default: "exclamationmark.triangle"
        }
    }
    private var title: String {
        switch error {
        case .offline: L("state.offline.title")
        case .unauthorized: L("state.unauthorized.title")
        case .forbidden: L("state.forbidden.title")
        case .notFound: L("state.notFound.title")
        case .rateLimited: L("state.rateLimited.title")
        default: L("state.error.title")
        }
    }
    private var message: String {
        switch error {
        case .offline: L("state.offline.message")
        case .unauthorized: L("state.unauthorized.message")
        case .forbidden: L("state.forbidden.message")
        case .notFound: L("state.notFound.message")
        case .rateLimited: L("state.rateLimited.message")
        default: L("state.error.message")
        }
    }
}

/// Renders loading / failed / empty / loaded for a `LoadState`, never hiding a failure as empty.
struct StateSwitch<T, Content: View>: View {
    let state: LoadState<T>
    var isEmpty: (T) -> Bool = { _ in false }
    var emptyTitle: String = L("state.empty.title")
    var emptyMessage: String? = nil
    var emptyIcon: String = "sparkles"
    var retry: (() async -> Void)? = nil
    @ViewBuilder var content: (T) -> Content

    var body: some View {
        switch state {
        case .idle, .loading: LoadingView()
        case .failed(let e): ErrorStateView(error: e, retry: retry)
        case .loaded(let v):
            if isEmpty(v) { EmptyStateView(title: emptyTitle, message: emptyMessage, systemImage: emptyIcon) }
            else { content(v) }
        }
    }
}

struct OfflineBanner: View {
    var body: some View {
        Label(L("state.offline.banner"), systemImage: "wifi.slash")
            .font(OP.F.subBold)
            .foregroundStyle(OP.C.onInk)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(OP.C.ink)
            .accessibilityAddTraits(.isStaticText)
    }
}

/// Inline error message for a failed write (keeps the screen usable).
struct InlineError: View {
    let error: APIError
    var body: some View {
        Label(Self.text(error), systemImage: "exclamationmark.circle")
            .font(OP.F.sub).foregroundStyle(OP.C.red)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
    static func text(_ e: APIError) -> String {
        if let c = e.code {
            let key = "error.\(c)"
            let v = L(key)
            if v != key { return v }
        }
        switch e {
        case .offline: return L("state.offline.title")
        case .unauthorized: return L("state.unauthorized.title")
        default: return L("state.error.title")
        }
    }
}

// MARK: Safari

struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let c = SFSafariViewController.Configuration()
        c.entersReaderIfAvailable = false
        let vc = SFSafariViewController(url: url, configuration: c)
        vc.preferredControlTintColor = UIColor(OP.C.accent)
        return vc
    }
    func updateUIViewController(_ vc: SFSafariViewController, context: Context) {}
}

struct IdentifiableURL: Identifiable, Hashable { let url: URL; var id: String { url.absoluteString } }

extension View {
    func safariSheet(_ item: Binding<IdentifiableURL?>) -> some View {
        sheet(item: item) { SafariView(url: $0.url).ignoresSafeArea() }
    }
}

extension Error {
    var asAPIError: APIError { (self as? APIError) ?? .transport(localizedDescription) }
}

// MARK: Readable width

/// Keeps full-width lists at a readable line length on iPad (and in wide split-view panes)
/// by adding symmetric horizontal content margins. Compact widths keep the system margins.
private struct ReadableListWidth: ViewModifier {
    let maxWidth: CGFloat
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var width: CGFloat = 0
    func body(content: Content) -> some View {
        if sizeClass == .regular {
            content
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .contentMargins(.horizontal, max((width - maxWidth) / 2, OP.S.gutter), for: .scrollContent)
        } else {
            content
        }
    }
}

extension View {
    func opReadableListWidth(_ maxWidth: CGFloat = 760) -> some View { modifier(ReadableListWidth(maxWidth: maxWidth)) }
}
