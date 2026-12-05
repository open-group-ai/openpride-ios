import SwiftUI

@main
struct OpenPrideApp: App {
    @State private var app: AppModel

    init() {
        FontStyle.register()
        FontStyle.applyAppearance()
        _app = State(initialValue: AppModel())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .tint(OP.C.accent)
                .task {
                    #if DEBUG
                    // QA only: `-OPInitialLink openpride://news` opens a screen without the system URL prompt.
                    if let s = UserDefaults.standard.string(forKey: "OPInitialLink"), let url = URL(string: s) { app.open(url) }
                    #endif
                    await app.restore()
                }
                .onOpenURL { app.open($0) }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL { app.open(url) }
                }
        }
    }
}
