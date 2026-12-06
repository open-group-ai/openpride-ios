import SwiftUI

/// `POST /api/v1/reports` — available signed in or out; reviewed by OpenPride moderators.
struct ReportSheet: View {
    let targetKind: String
    let targetId: String
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var reason = "harassment"
    @State private var details = ""
    @State private var sending = false
    @State private var sent = false
    @State private var error: APIError?

    static let reasons = ["harassment", "hate", "misgendering", "outing", "doxxing", "impersonation", "scam", "spam", "adult", "misinformation", "other"]

    var body: some View {
        NavigationStack {
            Form {
                if sent {
                    Section {
                        Label(L("report.sent"), systemImage: "checkmark.circle.fill").foregroundStyle(OP.C.green).font(OP.F.bodyBold)
                        Text(L("report.sentMessage")).font(OP.F.sub)
                    }
                } else {
                    FormSection(L("report.reason")) {
                        Picker(L("report.reason"), selection: $reason) {
                            ForEach(Self.reasons, id: \.self) { Text(L("report.reason.\($0)")).tag($0) }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                    FormSection(L("report.details")) {
                        TextField(L("report.detailsPlaceholder"), text: $details, prompt: .opPrompt(L("report.detailsPlaceholder")), axis: .vertical).lineLimit(3...8)
                    }
                    if let error { Section { InlineError(error: error) } }
                    Section { Text(L("report.note")).font(OP.F.caption).foregroundStyle(OP.C.sub) }
                }
            }
            .navigationTitle(L("report.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(sent ? L("common.close") : L("common.cancel")) { dismiss() } }
                if !sent {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("report.send")) { Task { await send() } }.disabled(sending)
                    }
                }
            }
        }
    }

    private func send() async {
        sending = true; error = nil; defer { sending = false }
        do {
            try await app.api.report(kind: targetKind, id: targetId, reason: reason, details: String(details.prefix(2000)))
            sent = true
        } catch { self.error = error.asAPIError }
    }
}
