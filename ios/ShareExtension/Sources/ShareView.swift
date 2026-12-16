import SwiftUI

struct ShareView: View {
    let model: ShareModel
    let done: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    content
                    if let link = model.link {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("share.link").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            Text(verbatim: link).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(3)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .navigationTitle(Text("share.navTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: done) { Text("share.done") }.accessibilityIdentifier("share.done")
                }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .working:
            HStack(spacing: 12) { ProgressView(); Text("share.saving") }
                .accessibilityIdentifier("share.working")
        case .noLink:
            message(icon: "link.badge.plus", title: "share.noLink.title", body: Text("share.noLink.body"), id: "share.noLink")
        case .signIn:
            message(icon: "person.crop.circle.badge.questionmark", title: "share.signIn.title", body: Text("share.signIn.body"), id: "share.signIn")
        case .failed(let code):
            message(icon: "exclamationmark.triangle", title: "share.failed.title", body: Text(Self.failure(code)), id: "share.failed")
        case .saved(let s) where s.state == "inbox":
            Label("share.inbox", systemImage: "tray.full")
        case .saved(let s):
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text(Self.stateTitle(s.state)).font(.headline)
                } icon: {
                    Image(systemName: s.state == "matched" ? "checkmark.seal.fill" : "doc.text")
                        .foregroundStyle(s.state == "matched" ? .green : .accentColor)
                }
                .accessibilityIdentifier("share.state.\(s.state)")
                Text(Self.summary(s)).font(.body).accessibilityIdentifier("share.summary")
                if s.resumed { Text("share.resumed").font(.footnote).foregroundStyle(.secondary) }
                Text(Self.next(s.state)).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func message(icon: String, title: LocalizedStringKey, body: Text, id: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon).font(.headline)
            body.font(.body).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }

    // MARK: Text

    static func stateTitle(_ state: String) -> String {
        switch state {
        case "matched": String(localized: "share.state.matched")
        case "draft": String(localized: "share.state.draft")
        default: String(localized: "share.state.manual")
        }
    }

    static func next(_ state: String) -> String {
        switch state {
        case "matched": String(localized: "share.next.matched")
        case "draft": String(localized: "share.next.draft")
        default: String(localized: "share.next.manual")
        }
    }

    /// "Title · date" for what the server recognised; the host when nothing was read from the page.
    static func summary(_ s: ShareCapture.Saved) -> String {
        let name = s.title ?? s.host
        let zone = s.timezone.flatMap(TimeZone.init(identifier:)) ?? .current
        guard let when = date(s.startsAt, zone: zone) else { return name }
        var style = Date.FormatStyle(date: .abbreviated, time: .shortened)
        style.timeZone = zone
        return "\(name) · \(when.formatted(style))"
    }

    static func failure(_ code: String?) -> String {
        switch code {
        case "offline": String(localized: "share.failed.offline")
        case "meeting_link": String(localized: "share.failed.meetingLink")
        case "not_https", "private_url", "invalid_url", "unsupported_url": String(localized: "share.failed.link")
        case "capture_disabled": String(localized: "share.failed.disabled")
        default: String(localized: "share.failed.generic")
        }
    }

    private static func date(_ s: String?, zone: TimeZone) -> Date? {
        guard let s else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: s) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: s) { return d }
        let wall = DateFormatter()
        wall.locale = Locale(identifier: "en_US_POSIX")
        wall.dateFormat = "yyyy-MM-dd'T'HH:mm"
        wall.timeZone = zone  // draft starts are wall-clock times in the event's zone
        return wall.date(from: s)
    }
}
