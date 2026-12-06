import SwiftUI

/// Localized label for an API enum value (`prefix.value`), falling back to a readable form.
func Lk(_ prefix: String, _ value: String?) -> String {
    guard let value, !value.isEmpty else { return "" }
    let key = "\(prefix).\(value)"
    let v = L(key)
    return v == key ? value.replacingOccurrences(of: "_", with: " ").capitalized : v
}

/// Compact trust badge: what kind of source backs a public record. Never a safety claim.
struct TrustBadge: View {
    let status: String?
    var body: some View {
        let s = status ?? "unverified"
        Badge(text: Lk("trust", s), systemImage: icon(s), tone: tone(s))
            .accessibilityLabel(Lf("trust.a11y", Lk("trust", s)))
    }
    private func icon(_ s: String) -> String {
        switch s {
        case "source_verified": "checkmark.seal"
        case "org_claimed": "building.2"
        case "community_reported": "person.2"
        default: "questionmark.circle"
        }
    }
    private func tone(_ s: String) -> Badge.Tone {
        switch s {
        case "source_verified": .success
        case "org_claimed": .accent
        case "community_reported": .neutral
        default: .warning
        }
    }
}

struct FreshnessBadge: View {
    let freshness: String?
    var body: some View {
        let f = freshness ?? "unknown"
        Badge(text: Lk("freshness", f), systemImage: f == "fresh" ? "clock" : "clock.badge.exclamationmark",
              tone: f == "fresh" ? .neutral : .warning)
    }
}

/// Provenance in plain language: source, licence, when it was checked and the next review.
struct ProvenanceView: View {
    let provenance: Provenance?
    var onOpenSource: ((URL) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: OP.S.xs) {
            HStack(spacing: OP.S.xs) {
                TrustBadge(status: provenance?.trustStatus)
                FreshnessBadge(freshness: provenance?.freshness)
            }
            Text(Lk("trust.explain", provenance?.trustStatus ?? "unverified")).font(OP.F.sub).foregroundStyle(OP.C.sub)
            if let a = provenance?.attribution?.nilIfEmpty { line(L("provenance.source"), a) }
            else if let p = provenance?.sourceProvider?.nilIfEmpty { line(L("provenance.source"), p) }
            if let l = provenance?.license?.nilIfEmpty { line(L("provenance.license"), l) }
            line(L("provenance.verified"), OPJSON.date(provenance?.verifiedAt).map { L10n.day($0) } ?? L("provenance.never"))
            line(L("provenance.checked"), OPJSON.date(provenance?.lastCheckedAt).map { L10n.day($0) } ?? L("provenance.unknown"))
            if let n = OPJSON.date(provenance?.nextReviewAt) { line(L("provenance.nextReview"), L10n.day(n)) }
            if let s = provenance?.canonicalUrl, let url = URL(string: s), url.scheme == "https" {
                Button { onOpenSource?(url) } label: { Label(L("provenance.openSource"), systemImage: "arrow.up.right.square") }
                    .font(OP.F.subBold).frame(minHeight: OP.S.touch)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func line(_ k: String, _ v: String) -> some View {
        (Text(k + ": ").font(OP.F.captionBold) + Text(v).font(OP.F.caption)).foregroundStyle(OP.C.sub)
    }
}

/// Correction, duplicate or stale-data report. Reviewed by a human moderator; never auto-applied.
struct CorrectionSheet: View {
    let entityKind: String
    let entityId: String
    let entityName: String
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var kind = "correction"
    @State private var text = ""
    @State private var sending = false
    @State private var error: APIError?
    @State private var done = false

    var body: some View {
        NavigationStack {
            Form {
                if done {
                    Section {
                        Label(L("correction.sent"), systemImage: "checkmark.circle").font(OP.F.bodyBold).foregroundStyle(OP.C.green)
                        Text(L("correction.sent.message")).font(OP.F.sub).foregroundStyle(OP.C.sub)
                    }
                } else if !app.isSignedIn {
                    ErrorStateView(error: .unauthorized)
                } else {
                    Section {
                        Text(entityName).font(OP.F.headline)
                        Picker(L("correction.kind"), selection: $kind) {
                            ForEach(["correction", "duplicate", "stale"], id: \.self) { Text(Lk("correction.kind", $0)).tag($0) }
                        }
                    }
                    Section {
                        TextField(L("correction.placeholder"), text: $text, prompt: .opPrompt(L("correction.placeholder")), axis: .vertical).lineLimit(4...10)
                            .accessibilityIdentifier("correction.body")
                    } footer: { FormFooter(L("correction.footer")) }
                    if let error { Section { InlineError(error: error) } }
                }
            }
            .navigationTitle(L("correction.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(done ? L("common.close") : L("common.cancel")) { dismiss() } }
                if !done && app.isSignedIn {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("correction.send")) { Task { await send() } }
                            .disabled(sending || text.trimmingCharacters(in: .whitespacesAndNewlines).count < 5)
                    }
                }
            }
        }
    }

    private func send() async {
        sending = true; error = nil; defer { sending = false }
        do {
            _ = try await app.api.fileCorrection(entityKind: entityKind, entityId: entityId, kind: kind,
                                                 body: String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000)))
            done = true
        } catch { self.error = error.asAPIError }
    }
}
