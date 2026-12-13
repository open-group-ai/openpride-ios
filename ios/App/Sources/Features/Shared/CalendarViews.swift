import SwiftUI
import UIKit

/// Result of an "Add to Calendar" tap. Denied access offers a direct link to the app's page in
/// Settings, where the member can turn on calendar access ("Add Events Only").
private struct CalendarOutcomeAlert: ViewModifier {
    @Binding var outcome: CalendarWriter.Outcome?
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content.alert(title, isPresented: Binding(get: { outcome != nil }, set: { if !$0 { outcome = nil } })) {
            if outcome == .denied {
                Button(L("calendar.openSettings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .accessibilityIdentifier("calendar.openSettings")
                Button(L("common.cancel"), role: .cancel) {}
            } else {
                Button(L("common.ok"), role: .cancel) {}
            }
        } message: {
            Text(message)
        }
    }

    private var title: String {
        switch outcome {
        case .added: L("calendar.added.title")
        case .alreadyAdded: L("plan.calendar.already.title")
        case .denied: L("calendar.denied.title")
        case .nothingToAdd: L("plan.calendar.noTimes")
        case .failed, .none: L("calendar.failed.title")
        }
    }

    private var message: String {
        switch outcome {
        case .added(let n): Lf("plan.calendar.added", n)
        case .alreadyAdded: L("plan.calendar.already.message")
        case .denied: L("calendar.denied.message")
        case .nothingToAdd: ""
        case .failed(let reason): Lf("calendar.failed.message %@", reason)
        case .none: ""
        }
    }
}

extension View {
    func calendarOutcomeAlert(_ outcome: Binding<CalendarWriter.Outcome?>) -> some View {
        modifier(CalendarOutcomeAlert(outcome: outcome))
    }
}
