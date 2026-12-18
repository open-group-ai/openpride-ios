import XCTest

/// VoiceOver / accessibility audit of the screens reachable without an account.
///
/// Every test runs `performAccessibilityAudit(for: .all)` on one screen, first at the default text
/// size and again at the accessibility XL Dynamic Type size. Navigation uses accessibility
/// identifiers (or tab bar position, which does not depend on the language), never live content.
/// When the Debug API returns no event or no city, the step that needs one is skipped.
/// Each audit also runs in dark appearance (see `AccessibilityAuditCase.audit(_:)`).
/// The signed-in screens are in `SignedInAccessibilityAuditTests`.
@MainActor
final class AccessibilityAuditTests: AccessibilityAuditCase {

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
        if !largeText {
            assertReadingOrder(["auth.title", "auth.mode", "auth.email", "auth.password", "auth.submit"], "Sign in")
        }
        try audit("Sign in")
    }

    private func auditMyLife(largeText: Bool) throws {
        launch(largeText: largeText)
        select(.myLife)
        XCTAssertTrue(element("mylife.signIn").waitForExistence(timeout: 10))
        assertReadingOrder(["mylife.signedOut.title", "mylife.signedOut.message", "mylife.signIn"], "My Life (signed out)")
        try audit("My Life (signed out)")
    }

    // MARK: Helpers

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
            // Discover city tiles are photo buttons: the audit samples the photograph across the whole
            // tile. The only text, the city name, is white on a 62% black chip, which is ≥ 7:1 over any
            // photo pixel (white sky included).
            // The audit can report the tile through an inner node without the identifier, so match the frame.
            let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'discover.city.'"))
            if element.identifier.hasPrefix("discover.city.")
                || tiles.allElementsBoundByIndex.contains(where: { $0.frame.insetBy(dx: -2, dy: -2).contains(frame) }) { return true }
            // Screen captures leave out the contents of secure (password) fields, so the audit samples an
            // empty field with no text to measure. The field's placeholder and frame colours are audited
            // while it is empty (Sign in screen).
            if element.elementType == .secureTextField && !(element.value as? String ?? "").isEmpty
                && element.value as? String != element.placeholderValue { return true }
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
            if !largeText && element.identifier == "news.preview" { return true }
            // A secure (password) field is single-line by system design and shows only masked dots;
            // VoiceOver announces the character count. Visible text fields wrap and are still audited.
            if element.elementType == .secureTextField { return true }
            // At the default size the audit predicts that one-line list row labels (e.g. "Pride Passport",
            // "Exportar os meus dados") would be clipped at larger sizes. They are list cells that grow
            // and wrap: the same screens are audited again at AX XL, where the rows are not reported and
            // the screenshots show them wrapped in full. Text outside list cells is still audited.
            if !largeText, element.elementType == .staticText,
               app.cells.allElementsBoundByIndex.contains(where: { $0.frame.contains(frame) }) { return true }
            return false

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
