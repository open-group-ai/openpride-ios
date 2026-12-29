import XCTest

/// Walks through the main screens with sample answers and keeps a picture of each. No account and no network.
@MainActor
final class ScreensUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testLight() throws { try walk("light", ["-OPScheme", "light"]) }
    func testDark() throws { try walk("dark", ["-OPScheme", "dark"]) }
    func testPortuguese() throws { try walk("pt", language: "pt-PT") }
    func testLargeText() throws { try walk("large", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]) }

    private func walk(_ prefix: String, _ extra: [String] = [], language: String = "en") throws {
        var app = try launch(extra, language, signedIn: false)
        find(app, "concierge.entry")
        find(app, "event.card")
        picture("\(prefix)-welcome")
        find(app, "home.try").tap()
        find(app, "event.row")
        picture("\(prefix)-try")

        app = try launch(extra + ["-OPInitialLink", "openpride://me"], language, signedIn: false)
        find(app, "mylife.signIn").tap()
        find(app, "auth.submit")
        picture("\(prefix)-signin")

        app = try launch(extra, language)
        find(app, "event.card")
        picture("\(prefix)-home")
        app.swipeUp()
        picture("\(prefix)-home-more")

        for (name, link, id) in [("discover", "discover", "event.card"), ("community", "community", "community.section"),
                                 ("news", "news", "news.preview"), ("mylife", "me", "mylife.saved"),
                                 ("cities", "cities", "city.row"), ("city", "cities/lisboa", "city.follow"),
                                 ("event", "events/lantern-walk", "event.detail"), ("group", "groups/tuesday-choir", "group.detail"),
                                 ("concierge", "concierge", "concierge.title")] {
            app = try launch(extra + ["-OPInitialLink", "openpride://\(link)"], language)
            find(app, id)
            picture("\(prefix)-\(name)")
            guard ["discover", "mylife", "city", "event"].contains(name) else { continue }
            app.swipeUp()
            picture("\(prefix)-\(name)-more")
            if name == "event" {
                app.swipeUp()
                picture("\(prefix)-event-end")
            }
        }
    }

    // MARK: Helpers

    private func launch(_ extra: [String], _ language: String, signedIn: Bool = true) throws -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchEnvironment["OP_SAMPLES"] = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Samples", withExtension: nil)).path
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", language == "en" ? "en_GB" : "pt_PT"] + extra
        if signedIn { app.launchArguments += ["-OPQASession", "sample"] }
        app.launch()
        return app
    }

    @discardableResult
    private func find(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        let element = app.descendants(matching: .any)[id].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 20), "\(id) not found")
        return element
    }

    private func picture(_ name: String) {
        Thread.sleep(forTimeInterval: 0.8)
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        guard ProcessInfo.processInfo.environment["SHOTS"] != nil, let jpeg = shot.image.jpegData(compressionQuality: 0.6) else { return }
        print("OA-SHOT-BEGIN \(name).jpg\n\(jpeg.base64EncodedString(options: [.lineLength76Characters, .endLineWithLineFeed]))\nOA-SHOT-END")
    }
}
