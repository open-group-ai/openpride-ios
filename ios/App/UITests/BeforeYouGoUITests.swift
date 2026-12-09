import XCTest

/// "Before you go" on a public dev event (read-only, signed out): every row is one VoiceOver element
/// whose label carries the status in words, in light/dark at the default size and at AX XL.
/// Screenshots are attached and, with `TEST_RUNNER_OP_SHOT_DIR=<dir>`, written there as PNGs.
@MainActor
final class BeforeYouGoUITests: XCTestCase {
    private let eventLink = "openpride://events/demo-queer-book-club"

    override func tearDown() async throws { XCUIDevice.shared.appearance = .light }

    func testLightDefault() throws { try run(dark: false, largeText: false) }
    func testDarkDefault() throws { try run(dark: true, largeText: false) }
    func testLightAccessibilityXL() throws { try run(dark: false, largeText: true) }
    func testDarkAccessibilityXL() throws { try run(dark: true, largeText: true) }

    private func run(dark: Bool, largeText: Bool) throws {
        XCUIDevice.shared.appearance = dark ? .dark : .light
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB", "-OPEnvironment", "dev", "-OPInitialLink", eventLink]
        if largeText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] }
        app.launch()
        defer { app.terminate() }

        let scroll = app.scrollViews["event.detail"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 30), "event detail did not open")
        let section = app.descendants(matching: .any)["event.beforeYouGo"]
        let title = app.staticTexts["Before you go"]
        for _ in 0..<25 where !(title.exists && title.isHittable) { scroll.swipeUp(velocity: .slow) }
        XCTAssertTrue(section.exists, "Before you go section missing")
        XCTAssertTrue(title.isHittable)

        // One combined element per row, status in words.
        let stepFree = app.descendants(matching: .any)["event.beforeYouGo.step_free"]
        XCTAssertTrue(stepFree.exists)
        XCTAssertTrue(stepFree.label.hasPrefix("Step-free entry. Only general venue information, not confirmed for this event"), stepFree.label)
        XCTAssertTrue(stepFree.label.contains("Venue information: "), stepFree.label)
        let seating = app.descendants(matching: .any)["event.beforeYouGo.seating"]
        XCTAssertEqual(seating.label, "Seating. Not confirmed")
        XCTAssertEqual(app.staticTexts.matching(identifier: "event.beforeYouGo.seating").count, 0, "row parts are not separate elements")

        bringToTop(title, in: scroll, app: app)
        let name = "before-you-go-\(dark ? "dark" : "light")-\(largeText ? "axxl" : "default")"
        shot("\(name)-1")
        let next = app.descendants(matching: .any)["event.beforeYouGo.nextAction"]
        for _ in 0..<25 where !(next.exists && next.isHittable) { scroll.swipeUp(velocity: .slow) }
        XCTAssertTrue(next.isHittable, "next action link not reachable")
        XCTAssertEqual(next.label, "Contact the organiser")
        shot("\(name)-2")
    }

    /// Drags the content so `element` sits just under the navigation bar.
    private func bringToTop(_ element: XCUIElement, in scroll: XCUIElement, app: XCUIApplication) {
        for _ in 0..<4 {
            let y = element.frame.minY
            let target: CGFloat = 130
            guard y > target + 20 else { return }
            let window = app.windows.firstMatch.frame
            let startY = min(window.maxY - 140, y)
            let start = scroll.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: window.midX, dy: startY))
            let end = scroll.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: window.midX, dy: max(target, startY - (y - target))))
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: 300, thenHoldForDuration: 0.3)
        }
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let s = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: s); a.name = name; a.lifetime = .keepAlways; add(a)
        if let dir = ProcessInfo.processInfo.environment["OP_SHOT_DIR"], !dir.isEmpty {
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }
}
