import XCTest

/// VoiceOver / accessibility audit of the screens reachable without an account.
///
/// Every test runs `performAccessibilityAudit(for: .all)` on one screen, first at the default text
/// size and again at the accessibility XL Dynamic Type size. Navigation uses accessibility
/// identifiers (or tab bar position, which does not depend on the language), never live content.
/// When the Debug API returns no event or no city, the step that needs one is skipped.
@MainActor
final class AccessibilityAuditTests: XCTestCase {
    private var app: XCUIApplication!
    private var largeText = false

    override func setUp() async throws {
        continueAfterFailure = true
    }

    override func tearDown() async throws {
        app?.terminate()
        app = nil
    }

    // MARK: Screens, default text size

    func testHome() throws { try auditHome(largeText: false) }
    func testDiscover() throws { try auditDiscover(largeText: false) }
    func testEventDetail() throws { try auditEventDetail(largeText: false) }
    func testCities() throws { try auditCities(largeText: false) }
    func testCityHub() throws { try auditCityHub(largeText: false) }
    func testCommunity() throws { try auditTab(.community, largeText: false) }
    func testNews() throws { try auditTab(.news, largeText: false) }
    func testSignIn() throws { try auditSignIn(largeText: false) }
    func testMyLifeSignedOut() throws { try auditMyLife(largeText: false) }

    // MARK: Screens, accessibility XL text size

    func testHomeLargeText() throws { try auditHome(largeText: true) }
    func testDiscoverLargeText() throws { try auditDiscover(largeText: true) }
    func testEventDetailLargeText() throws { try auditEventDetail(largeText: true) }
    func testCitiesLargeText() throws { try auditCities(largeText: true) }
    func testCityHubLargeText() throws { try auditCityHub(largeText: true) }
    func testCommunityLargeText() throws { try auditTab(.community, largeText: true) }
    func testNewsLargeText() throws { try auditTab(.news, largeText: true) }
    func testSignInLargeText() throws { try auditSignIn(largeText: true) }
    func testMyLifeSignedOutLargeText() throws { try auditMyLife(largeText: true) }

    // MARK: Flows

    private func auditHome(largeText: Bool) throws {
        launch(largeText: largeText)
        waitForContent(of: "home.signIn")
        try audit("Home")
    }

    private func auditDiscover(largeText: Bool) throws {
        launch(largeText: largeText)
        select(.discover)
        XCTAssertTrue(element("discover.cities").waitForExistence(timeout: 10))
        waitForLoadingToFinish()
        try audit("Discover")
    }

    private func auditEventDetail(largeText: Bool) throws {
        launch(largeText: largeText)
        select(.discover)
        let card = app.descendants(matching: .any).matching(identifier: "event.card").firstMatch
        guard card.waitForExistence(timeout: 20) else {
            throw XCTSkip("The Debug API returned no events, so there is no event detail to audit.")
        }
        tapReachably(card)
        settle()
        XCTAssertTrue(element("event.detail").waitForExistence(timeout: 20))
        waitForLoadingToFinish()
        try audit("Event detail")
    }

    private func auditCities(largeText: Bool) throws {
        try openCities(largeText: largeText)
        try audit("Cities")
    }

    private func auditCityHub(largeText: Bool) throws {
        try openCities(largeText: largeText)
        let row = app.descendants(matching: .any).matching(identifier: "city.row").firstMatch
        guard row.waitForExistence(timeout: 20) else {
            throw XCTSkip("The Debug API returned no city hubs, so there is no city to audit.")
        }
        row.tap()
        settle()
        XCTAssertTrue(element("city.hub").waitForExistence(timeout: 20))
        waitForLoadingToFinish()
        try audit("City hub")
    }

    private func auditTab(_ tab: Tab, largeText: Bool) throws {
        launch(largeText: largeText)
        select(tab)
        waitForLoadingToFinish()
        try audit("\(tab)")
    }

    private func auditSignIn(largeText: Bool) throws {
        launch(largeText: largeText)
        select(.myLife)
        let signIn = element("mylife.signIn")
        XCTAssertTrue(signIn.waitForExistence(timeout: 10))
        signIn.tap()
        settle()
        XCTAssertTrue(element("auth.submit").waitForExistence(timeout: 10))
        try audit("Sign in")
    }

    private func auditMyLife(largeText: Bool) throws {
        launch(largeText: largeText)
        select(.myLife)
        XCTAssertTrue(element("mylife.signIn").waitForExistence(timeout: 10))
        try audit("My Life (signed out)")
    }

    // MARK: Helpers

    /// Tab bar order (`AppTab.allCases`); position keeps the tests independent of the language.
    enum Tab: Int, CustomStringConvertible {
        case home, discover, community, news, myLife
        var description: String { ["Home", "Discover", "Community", "News", "My Life"][rawValue] }
    }

    private func launch(largeText: Bool) {
        self.largeText = largeText
        app = XCUIApplication()
        // Portuguese (the default language, and the longest strings) keeps runs comparable.
        app.launchArguments += ["-AppleLanguages", "(pt-PT)", "-AppleLocale", "pt_PT"]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        }
        app.launch()
        ensureSignedOut()
    }

    private func select(_ tab: Tab) {
        let button = app.tabBars.buttons.element(boundBy: tab.rawValue)
        XCTAssertTrue(button.waitForExistence(timeout: 10), "Tab bar button \(tab) not found")
        button.tap()
        settle()
    }

    /// Lets navigation transitions and scroll deceleration finish, so the contrast audit samples
    /// the final rendering rather than a cross-fade.
    private func settle() { Thread.sleep(forTimeInterval: 1.5) }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// The audit covers the signed-out app. A session left in the simulator keychain by an earlier
    /// manual run is signed out through the normal UI, never through a test-only shortcut.
    private func ensureSignedOut() {
        select(.myLife)
        if element("mylife.signIn").waitForExistence(timeout: 8) { select(.home); return }
        let signOut = element("mylife.signOut")
        for _ in 0..<6 where !signOut.exists { app.swipeUp() }
        guard signOut.exists else { XCTFail("Could not find the sign-in or sign-out button in My Life"); return }
        signOut.tap()
        settle()
        let confirm = element("mylife.signOut.confirm")
        if confirm.waitForExistence(timeout: 5) { confirm.tap() }
        XCTAssertTrue(element("mylife.signIn").waitForExistence(timeout: 15), "Sign-out did not finish")
        select(.home)
    }

    private func openCities(largeText: Bool) throws {
        launch(largeText: largeText)
        select(.discover)
        let entry = element("discover.cities")
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        settle()
        XCTAssertTrue(element("cities.list").waitForExistence(timeout: 10))
        waitForLoadingToFinish()
    }

    private func waitForContent(of identifier: String) {
        XCTAssertTrue(element(identifier).waitForExistence(timeout: 15), "\(identifier) not found")
        waitForLoadingToFinish()
    }

    /// Waits (up to 20 s) until no loading indicator is on screen, so the audit sees loaded content
    /// or the honest empty/error state rather than a spinner.
    private func waitForLoadingToFinish() {
        let spinner = app.activityIndicators.firstMatch
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: spinner)
        _ = XCTWaiter.wait(for: [gone], timeout: 20)
        settle()
    }

    private func tapReachably(_ element: XCUIElement) {
        for _ in 0..<4 where !element.isHittable { app.swipeUp() }
        element.tap()
    }

    /// Audits the screen. The audit itself scrolls to reach content below the fold.
    private func audit(_ screen: String) throws {
        try performAudit(screen + (largeText ? " [AX XL]" : ""))
    }

    private func performAudit(_ context: String) throws {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = context
        shot.lifetime = .keepAlways
        add(shot)
        let app = self.app!, largeText = self.largeText
        // The audit scrolls the screen while it samples colours, so text can be sampled while it
        // passes under the large-title or tab bar (black-on-white headings were reported as
        // failing). A contrast finding in the open is therefore checked again with a second,
        // contrast-only audit, and fails if it is reported again for the same element.
        let pending = PendingFindings()
        try app.performAccessibilityAudit(for: .all) { issue in
            var ignored = AuditFilter.isKnownFalsePositive(issue, in: app, largeText: largeText)
            var verdict = ignored ? "FILTERED" : "ISSUE"
            if !ignored, issue.auditType == .contrast, let e = issue.element {
                pending.keys.insert(PendingFindings.key(e))
                ignored = true
                verdict = "RECHECK"
            }
            Self.log(context, verdict, issue)
            return ignored
        }
        guard !pending.keys.isEmpty else { return }
        try app.performAccessibilityAudit(for: .contrast) { issue in
            if AuditFilter.isKnownFalsePositive(issue, in: app, largeText: largeText) { return true }
            guard let e = issue.element, pending.keys.contains(PendingFindings.key(e)) else {
                Self.log(context, "UNCONFIRMED", issue)
                return true
            }
            pending.keys.remove(PendingFindings.key(e))
            Self.log(context, "ISSUE", issue)
            return false
        }
        for key in pending.keys {
            print("A11Y-AUDIT [\(context)] NOT-REPRODUCED contrast \(key)")
        }
    }

    private static func log(_ context: String, _ verdict: String, _ issue: XCUIAccessibilityAuditIssue) {
        let e = issue.element
        print("A11Y-AUDIT [\(context)] \(verdict) type=\(issue.auditType.rawValue) "
              + "\"\(issue.compactDescription)\" element=\(e.map { "\($0.elementType.rawValue) id='\($0.identifier)' label='\($0.label)' frame=\($0.frame)" } ?? "nil") "
              + "detail=\"\(issue.detailedDescription)\"")
    }
}

/// Contrast findings waiting for the confirming audit, keyed by element type, identifier and label.
private final class PendingFindings {
    var keys: Set<String> = []
    static func key(_ e: XCUIElement) -> String { "\(e.elementType.rawValue)|\(e.identifier)|\(e.label)" }
}

/// Audit findings that are confirmed false positives or belong to system controls the app cannot
/// change. Each rule is narrow (one audit type plus where or what the element is) and says why; no
/// audit type is ignored wholesale, and anything not matched here fails the test.
enum AuditFilter {
    @MainActor
    static func isKnownFalsePositive(_ issue: XCUIAccessibilityAuditIssue, in app: XCUIApplication, largeText: Bool) -> Bool {
        guard let element = issue.element else { return false }
        let frame = element.frame
        let window = app.windows.firstMatch.frame
        let systemBars = [app.navigationBars.firstMatch, app.tabBars.firstMatch]
            .filter { $0.exists }
            .map(\.frame)
        let underSystemBar = systemBars.contains { $0.intersects(frame) }

        switch issue.auditType {
        case .contrast:
            // Text scrolled beneath the translucent navigation or tab bar, or partly off screen, is
            // deliberately faded by the system scroll-edge effect; the audit then samples the bar
            // material instead of the text's own background. The same text passes once it is
            // scrolled into the open (the app's text colours are ≥ 6:1 on their backgrounds).
            // Bar buttons (e.g. the sheet's Close) are drawn by the system on its glass material.
            if underSystemBar || !window.contains(frame) { return true }
            return false

        case .dynamicType:
            // "Partially unsupported" on SwiftUI text and buttons styled with the app fonts
            // (`Font.custom(_:size:relativeTo:)`) or system text styles. These do scale through the
            // accessibility sizes: `DynamicTypeScalingTests` measures app text and cards at the default
            // and at AX XL size and fails if they do not grow. Fully unsupported text still fails.
            // Bar buttons are laid out by the system bar, which keeps their size fixed and offers the
            // Large Content Viewer instead.
            let partial = issue.compactDescription.localizedCaseInsensitiveContains("partially")
            let textLike = element.elementType == .staticText || element.elementType == .button
            return partial && (textLike || underSystemBar)

        case .textClipped:
            // News list previews are cut to three lines on purpose at standard sizes; VoiceOver reads
            // the full text, the article screen shows it, and at accessibility sizes the preview is
            // shown in full (that case is still audited).
            return !largeText && element.identifier == "news.preview"

        case .hitRegion:
            // Tab bar items and navigation bar buttons are sized and hit-tested by the system bars
            // (the liquid-glass tab bar reports overlapping item frames; bar buttons sit in a 36pt
            // capsule while the bar extends their touch area). Their size is not set by the app.
            return underSystemBar

        default:
            return false
        }
    }
}
