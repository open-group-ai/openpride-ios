import SwiftUI

struct QuietHoursScreen: View {
    let epoch: Int
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var enabled = false
    @State private var start = Date()
    @State private var end = Date()
    @State private var loaded = false
    @State private var saving = false
    @State private var issue: APIError?

    // Wall times in the member's city, independent of travel and the device's DST transition.
    private static let zone = TimeZone(secondsFromGMT: 0)!
    private static func time(_ raw: String) -> Date {
        let parts = raw.split(separator: ":").compactMap { Int($0) }
        let minutes = parts.count == 2 ? parts[0] * 60 + parts[1] : 0
        return Date(timeIntervalSince1970: Double(minutes * 60))
    }
    private static func string(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return String(format: "%02d:%02d", calendar.component(.hour, from: date), calendar.component(.minute, from: date))
    }

    var body: some View {
        Form {
            if let issue { InlineError(error: issue) }
            if loaded {
                Section {
                    Toggle(L("quiet.title"), isOn: $enabled)
                    if enabled {
                        DatePicker(L("quiet.start"), selection: $start, displayedComponents: .hourAndMinute)
                        DatePicker(L("quiet.end"), selection: $end, displayedComponents: .hourAndMinute)
                    }
                } footer: { FormFooter(L("quiet.help")) }
                Button(L("common.save")) { Task { await save() } }
                    .disabled(saving || (enabled && Self.string(start) == Self.string(end)))
            } else if issue == nil { ProgressView() }
            else { Button(L("state.retry")) { Task { await load() } } }
        }
        .environment(\.timeZone, Self.zone)
        .navigationTitle(L("quiet.title"))
        .task { await load() }
    }

    private func load() async {
        guard epoch == app.sessionEpoch else { return }
        issue = nil
        do {
            let prefs = try await app.api.quietPreferences()
            guard epoch == app.sessionEpoch else { return }
            enabled = prefs.quietStart != nil && prefs.quietEnd != nil && prefs.quietStart != prefs.quietEnd
            start = Self.time(enabled ? prefs.quietStart! : "22:00")
            end = Self.time(enabled ? prefs.quietEnd! : "08:00")
            loaded = true
        } catch { issue = error.asAPIError }
    }

    private func save() async {
        guard !saving, epoch == app.sessionEpoch else { return }
        saving = true; defer { saving = false }
        do {
            let prefs = try await app.api.quietPreferences()
            guard epoch == app.sessionEpoch else { return }
            let body = prefs.patch(start: enabled ? Self.string(start) : nil, end: enabled ? Self.string(end) : nil)
            try await app.api.sendIgnoringBody(.patch, "/api/v1/me", body: body)
            dismiss()
        } catch { issue = error.asAPIError }
    }
}
