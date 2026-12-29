import SwiftUI

@main
struct OpenPrideApp: App {
    @State private var app: AppModel

    init() {
        FontStyle.register()
        FontStyle.applyAppearance()
        #if DEBUG && targetEnvironment(simulator)
        _app = State(initialValue: SampleAPI.appModel())
        #else
        _app = State(initialValue: AppModel())
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .tint(OP.C.accent)
                #if DEBUG && targetEnvironment(simulator)
                .preferredColorScheme(SampleAPI.scheme)
                #endif
                .task {
                    #if DEBUG
                    // QA only: `-OPInitialLink openpride://news` opens a screen without the system URL prompt.
                    if let s = UserDefaults.standard.string(forKey: "OPInitialLink"), let url = URL(string: s) { app.open(url) }
                    // QA only, never production: `-OPQASession <cookie>` signs the simulator into a dev test account.
                    if app.environment != .production, let c = UserDefaults.standard.string(forKey: "OPQASession"), !c.isEmpty {
                        app.credentials.saveCookie(name: "__Host-op_session", value: c)
                    }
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
