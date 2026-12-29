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
            .frame(maxWidth: .infinity, minHeight: OP.S.touch)
            .padding(.horizontal, OP.S.m)
            // Disabled uses solid neutral colours (5.4:1) instead of a faded accent, which left
            // white text on a pale violet below the contrast minimum.
            .foregroundStyle(enabled ? OP.C.onAccent : OP.C.sub)
            .background(enabled ? OP.C.accent.opacity(configuration.isPressed ? 0.85 : 1) : OP.C.bg3, in: RoundedRectangle(cornerRadius: OP.R.md))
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

/// Segmented choice with segments at least 44pt tall (the system segmented control is 32pt,
/// below the minimum hit area). Each segment is a button with the selected trait.
struct SegmentedChoice<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value
    let options: [(value: Value, title: String)]

    var body: some View {
        HStack(spacing: OP.S.xxs) {
            ForEach(options.indices, id: \.self) { i in
                let option = options[i]
                let isOn = option.value == selection
                Button { selection = option.value } label: {
                    Text(option.title)
                        .font(OP.F.subBold)
                        .foregroundStyle(isOn ? OP.C.onAccent : OP.C.ink)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, OP.S.xs)
                        .padding(.vertical, OP.S.xxs)
                        .frame(maxWidth: .infinity, minHeight: OP.S.touch)
                        .background(isOn ? OP.C.accent : Color.clear, in: RoundedRectangle(cornerRadius: OP.R.sm))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? [.isSelected] : [])
                .accessibilityHint(Lf("a11y.segment %lld %lld", i + 1, options.count))
            }
        }
        .padding(OP.S.xxs)
        .background(OP.C.bg2, in: RoundedRectangle(cornerRadius: OP.R.md))
        .overlay(RoundedRectangle(cornerRadius: OP.R.md).stroke(OP.C.line))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// A row of small items (badges, price) that becomes a column at accessibility text sizes,
/// so nothing is squeezed into a clipped sliver.
struct AdaptiveRow<Content: View>: View {
    var spacing: CGFloat = OP.S.xs
    @ViewBuilder var content: () -> Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: spacing) { content() }
        } else {
            HStack(spacing: spacing) { content() }
        }
    }
}

// MARK: Badges

struct Badge: View {
    enum Tone { case accent, neutral, warning, success }
    let text: String
    var systemImage: String? = nil
    var tone: Tone = .neutral
    /// Spoken text when the visible word needs more context. It sits on the text itself so the
    /// text stays a real accessibility element (the audit can locate it and check its contrast).
    var spokenText: String? = nil

    var body: some View {
        HStack(spacing: OP.S.xxs) {
            // The icon repeats the text, so VoiceOver reads only the text.
            if let systemImage { Image(systemName: systemImage).imageScale(.small).accessibilityHidden(true) }
            Text(text).fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(spokenText ?? text)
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
    var body: some View {
        // Reads the visible word plus its meaning ("Demo, demo content"), so the spoken label
        // still starts with the text on screen.
        Badge(text: L("badge.demo"), systemImage: "flask", tone: .warning,
              spokenText: "\(L("badge.demo")), \(L("badge.demo.a11y"))")
    }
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

/// Grouped-list section header in the app's secondary text colour (the system header grey on the
/// grouped background is just under the 4.5:1 contrast minimum).
struct ListSectionHeader: View {
    let title: String
    var body: some View {
        Text(title).font(OP.F.captionBold).foregroundStyle(OP.C.sub).textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Form/List section header in the app's secondary text colour. The system header colour measured
/// below 4.5:1 on the grouped background ("Contrast nearly passed" in the accessibility audit).
struct FormHeader: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title).foregroundStyle(OP.C.sub).accessibilityAddTraits(.isHeader)
    }
}

/// Form/List section footer in the app's secondary text colour (the system footer colour is below 4.5:1).
struct FormFooter: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).foregroundStyle(OP.C.sub) }
}

/// A titled Form/List section whose header uses `FormHeader`.
struct FormSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content
    init(_ title: String, @ViewBuilder content: @escaping () -> Content) { self.title = title; self.content = content }
    var body: some View { Section { content() } header: { FormHeader(title) } }
}

extension Text {
    /// Text-field placeholder in the secondary text colour; the system placeholder grey is about 2.5:1.
    static func opPrompt(_ s: String) -> Text { Text(s).foregroundStyle(OP.C.sub) }
}

struct SectionHeader: View {
    let title: String
    var body: some View {
        Text(title).font(OP.F.h3).foregroundStyle(OP.C.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: Event card

/// Cover, date and price at a glance; title, time and place below. Everything else waits on the event page.
struct EventCard: View {
    let event: Event
    /// The first card of a page may stand taller.
    var coverHeight: CGFloat = 132

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            EventCover(event: event).frame(height: coverHeight)
                .overlay(alignment: .bottomLeading) { DayTile(date: event.startDate, tz: event.timezone).padding(OP.S.s) }
                .overlay(alignment: .bottomTrailing) { EventPrice(event: event).padding(OP.S.s) }
            VStack(alignment: .leading, spacing: OP.S.xxs) {
                EventFlags(event: event)
                Text(event.title).font(OP.F.h3).foregroundStyle(OP.C.ink).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(event.whenAndWhere).font(OP.F.sub).foregroundStyle(OP.C.sub).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(OP.S.m)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(OP.C.card)
        .clipShape(RoundedRectangle(cornerRadius: OP.R.lg))
        .overlay(RoundedRectangle(cornerRadius: OP.R.lg).stroke(OP.C.line))
        .contentShape(RoundedRectangle(cornerRadius: OP.R.lg))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("event.card")
    }
}

/// The same event as one line of a list.
struct EventRow: View {
    let event: Event
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: OP.S.s) {
            if !typeSize.isAccessibilitySize {
                EventCover(event: event, small: true).frame(width: 76, height: 76)
                    .clipShape(RoundedRectangle(cornerRadius: OP.R.md))
            }
            VStack(alignment: .leading, spacing: 3) {
                EventFlags(event: event)
                Text(event.title).font(OP.F.headline).foregroundStyle(OP.C.ink).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(L10n.dateTime(event.startDate, tz: event.timezone)).font(OP.F.subBold).foregroundStyle(OP.C.accent)
                Text([event.place, L10n.price(event)].compactMap { $0 }.joined(separator: " · "))
                    .font(OP.F.sub).foregroundStyle(OP.C.sub).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
        }
        .padding(OP.S.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OP.C.card, in: RoundedRectangle(cornerRadius: OP.R.lg))
        .overlay(RoundedRectangle(cornerRadius: OP.R.lg).stroke(OP.C.line))
        .contentShape(RoundedRectangle(cornerRadius: OP.R.lg))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("event.row")
    }
}

struct EventPrice: View {
    let event: Event
    /// A price nobody stated is said in words on the event page, not in a corner of the picture.
    private var known: Bool { L10n.price(event) != L("attend.priceUnknown") }
    var body: some View {
        if known { label }
    }
    private var label: some View {
        Text(L10n.price(event)).font(OP.F.subBold).foregroundStyle(OP.C.ink)
            .padding(.horizontal, OP.S.s).padding(.vertical, 6)
            .background(OP.C.card, in: Capsule())
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// Only what changes the decision to go: sample data, cancelled, online.
private struct EventFlags: View {
    let event: Event
    var body: some View {
        if event.isDemo == true || event.isCancelled || event.attendFormat == .online || event.attendFormat == .hybrid {
            AdaptiveRow {
                if event.isCancelled { Badge(text: L("event.cancelled"), tone: .warning) }
                if event.attendFormat == .online || event.attendFormat == .hybrid {
                    Badge(text: L(event.attendFormat.labelKey), systemImage: "globe")
                }
                if event.isDemo == true { DemoBadge() }
            }
        }
    }
}

extension Event {
    var place: String? { [venueName, city].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ").nilIfEmpty }
    var whenAndWhere: String {
        [L10n.dateTime(startDate, tz: timezone).nilIfEmpty, place].compactMap { $0 }.joined(separator: " · ")
    }
}

/// One tall card, then lines: the next event stands out and the rest stays easy to scan.
struct EventStack: View {
    let events: [Event]
    var body: some View {
        LazyVStack(spacing: OP.S.s) {
            ForEach(Array(events.enumerated()), id: \.element.id) { i, event in
                NavigationLink(value: Route.event(event.slug)) {
                    if i == 0 { EventCard(event: event, coverHeight: 168) } else { EventRow(event: event) }
                }
                .buttonStyle(.opPress)
            }
        }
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
        VStack(spacing: OP.S.s) {
            Image(systemName: systemImage).font(.title).accessibilityHidden(true)
            Text(title).font(OP.F.headline).accessibilityAddTraits(.isHeader)
            if let message { Text(message).font(OP.F.body).foregroundStyle(OP.C.sub) }
        }
        .multilineTextAlignment(.center)
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
        .padding()
        .padding(.top, OP.S.l)
        .frame(minHeight: 200)
    }
}

struct ErrorStateView: View {
    let error: APIError
    var retry: (() async -> Void)?
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: OP.S.s) {
            Image(systemName: icon).font(.title).accessibilityHidden(true)
            Text(title).font(OP.F.headline).accessibilityAddTraits(.isHeader)
            Text(message).font(OP.F.body).foregroundStyle(OP.C.sub)
            if error == .unauthorized {
                Button(L("auth.signIn")) { app.presentSignIn() }.buttonStyle(.opPrimary)
            } else if let retry {
                Button(L("state.retry")) { Task { await retry() } }.buttonStyle(.opSecondary)
            }
        }
        .multilineTextAlignment(.center)
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
        .padding()
        .padding(.top, OP.S.l)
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

/// Keeps full-width lists at a readable line length on iPad (and in wide split-view panes):
/// the list is centred in the safe area at `maxWidth`, with the grouped background filling the
/// rest. Compact widths are unchanged.
private struct ReadableListWidth: ViewModifier {
    let maxWidth: CGFloat
    @Environment(\.horizontalSizeClass) private var sizeClass
    func body(content: Content) -> some View {
        if sizeClass == .regular {
            content
                .frame(maxWidth: maxWidth)
                .frame(maxWidth: .infinity)
                .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        } else {
            content
        }
    }
}

extension View {
    func opReadableListWidth(_ maxWidth: CGFloat = 760) -> some View { modifier(ReadableListWidth(maxWidth: maxWidth)) }
}
