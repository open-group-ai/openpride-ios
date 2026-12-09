import XCTest

/// "Ways to attend" on a hybrid dev event (`porto-hybrid-qaa252a0`: in person + online), opened by
/// `-OPInitialLink`, at the default text size and at the largest accessibility size (AX XXXL).
///
/// Unlike `AccessibilityAuditTests`, the audit here uses a strict filter: it ignores only findings on elements
/// drawn by the system bars (navigation bar, tab bar), which the app does not lay out. Every other finding,
/// including ones without an element, fails the test. Contrast findings are confirmed by measuring the element in
/// the open (the audit samples text while scrolling it beneath the translucent bars); they fail below 4.5:1.
///
/// Screenshots are attached to the result bundle and, with `TEST_RUNNER_OP_SHOT_DIR=<dir>`, written there as PNGs.
/// The signed-in test creates one synthetic account (`@test.openpride.run`) over the dev register endpoint with a
/// runtime-generated password (never logged), signs in through the app's own sign-in screen and audits the
/// private choice list. The account is left on dev for the operator's synthetic-data cleanup.
@MainActor
final class AttendOptionsUITests: AccessibilityAuditCase {
    private let eventLink = "openpride://events/porto-hybrid-qaa252a0"
    private static let xxxl = "UICTContentSizeCategoryAccessibilityXXXL"

    func testWaysToAttendDefault() throws { try runSignedOut(textSize: nil) }
    func testWaysToAttendAccessibilityXXXL() throws { try runSignedOut(textSize: Self.xxxl) }

    func testPrivateChoiceSignedIn() throws {
        let account = try SyntheticDevAccount.register()
        print("A11Y-AUDIT synthetic account (left for dev cleanup): \(account.email)")
        launch(largeText: false)
        signIn(account)
        for size in [nil, Self.xxxl] {
            app.terminate()
            launch(largeText: size != nil, signedOut: false, textSize: size, arguments: ["-OPInitialLink", eventLink])
            let tag = size == nil ? "default" : "axxxl"
            let picker = try openWaysToAttend(scrollTo: "event.attend.picker")
            XCTAssertTrue(picker.exists, "Signed in, the private choice list is not shown")
            let inPerson = element("event.attend.choose.in_person"), online = element("event.attend.choose.online")
            for row in [inPerson, online] {
                XCTAssertTrue(row.exists, "choice row missing")
                XCTAssertFalse(row.label.isEmpty, "choice row \(row.identifier) has no label")
            }
            try strictAudit("Ways to attend, choice [\(tag)]")
            choose(inPerson, other: online)
            choose(online, other: inPerson)
            shot("ways-to-attend-choice-\(tag)", focus: picker)
            let clear = element("event.attend.clear")
            reveal(clear)
            XCTAssertTrue(clear.isHittable, "Clear choice button not reachable")
            clear.tap()
            let cleared = expectation(for: NSPredicate(format: "isSelected == false"), evaluatedWith: online)
            XCTAssertEqual(XCTWaiter.wait(for: [cleared], timeout: 15), .completed, "Clearing the choice left a row selected")
            XCTAssertFalse(inPerson.isSelected, "Clearing the choice left in person selected")
        }
    }

    // MARK: Flows

    private func runSignedOut(textSize: String?) throws {
        launch(largeText: textSize != nil, textSize: textSize, arguments: ["-OPInitialLink", eventLink])
        // `ensureSignedOut` visits My Life and Home; open the event again.
        app.terminate()
        launch(largeText: textSize != nil, signedOut: false, textSize: textSize, arguments: ["-OPInitialLink", eventLink])
        let tag = textSize == nil ? "default" : "axxxl"
        let section = try openWaysToAttend(scrollTo: "event.attend")

        for mode in ["in_person", "online"] {
            let row = element("event.attend.option.\(mode)")
            XCTAssertTrue(row.exists, "\(mode) option row missing")
            let texts = row.staticTexts.allElementsBoundByIndex.map(\.label)
            print("A11Y-AUDIT [\(tag)] \(mode) texts=\(texts) buttons=\(row.buttons.allElementsBoundByIndex.map(\.label))")
            // A text label for the mode, not only its icon: the row starts with a non-empty static text.
            let modeLabel = row.staticTexts.firstMatch
            XCTAssertTrue(modeLabel.exists && !modeLabel.label.isEmpty, "\(mode) row has no text label")
            // Logged only: XCUITest lists SwiftUI children that VoiceOver skips (hidden icons, the parts of
            // combined rows), so this tree cannot tell whether a decorative icon is a VoiceOver stop.
            print("A11Y-AUDIT [\(tag)] \(mode) images in XCUITest tree=\(row.images.allElementsBoundByIndex.map(\.label))")
            // Registration and price ("Inscrição … · Gratuito …") are one readable text.
            let facts = row.staticTexts.allElementsBoundByIndex.first { $0.label.contains("·") }
            XCTAssertNotNil(facts, "\(mode) row has no registration/price text exposed to VoiceOver")
            if let facts { XCTAssertTrue(facts.isHittable, "\(mode) facts text is not reachable") }
            for b in row.buttons.allElementsBoundByIndex {
                XCTAssertFalse(b.label.isEmpty, "\(mode) row has an unlabelled button \(b.identifier)")
            }
        }
        XCTAssertTrue(element("event.attend.hostPage.online").exists, "online host page link missing")
        XCTAssertFalse(app.buttons["event.attend.choose.in_person"].exists, "signed out, the choice list must not show")
        try strictAudit("Ways to attend [\(tag)]")
        shot("ways-to-attend-\(tag)", focus: section)
        let online = element("event.attend.option.online")
        if !online.isHittable || online.frame.maxY > app.windows.firstMatch.frame.maxY - 90 {
            shot("ways-to-attend-\(tag)-2", focus: online)
        }
    }

    // MARK: Helpers

    /// Waits for the event detail, then scrolls until `identifier` (inside Ways to attend) is on screen.
    private func openWaysToAttend(scrollTo identifier: String) throws -> XCUIElement {
        let scroll = app.scrollViews["event.detail"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 30), "event detail did not open")
        waitForLoadingToFinish()
        let title = element("event.attend").staticTexts.firstMatch
        let target = element(identifier)
        for _ in 0..<30 where !(target.exists && target.isHittable && title.exists) { scroll.swipeUp(velocity: .slow) }
        XCTAssertTrue(target.exists, "\(identifier) not found")
        bringToTop(title, in: scroll)
        waitForStableLayout()
        return target
    }

    /// Scrolls the event detail (either way) until `element` is on screen clear of the bars.
    private func reveal(_ element: XCUIElement) {
        let window = app.windows.firstMatch.frame
        for _ in 0..<8 where !(element.exists && element.isHittable && element.frame.minY > 120 && element.frame.maxY < window.maxY - 100) {
            if element.exists && element.frame.minY <= 120 { app.swipeDown(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
        }
    }

    private func choose(_ row: XCUIElement, other: XCUIElement) {
        reveal(row)
        row.tap()
        let selected = expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: row)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 15), .completed, "\(row.identifier) did not gain the selected trait")
        XCTAssertFalse(other.isSelected, "\(other.identifier) kept the selected trait")
        settle()
    }

    private func signIn(_ account: SyntheticDevAccount) {
        select(.myLife)
        let open = element("mylife.signIn")
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        settle()
        let email = element("auth.email")
        XCTAssertTrue(email.waitForExistence(timeout: 10))
        email.tap()
        email.typeText(account.email)
        let password = element("auth.password")
        password.tap()
        password.typeText(account.password)
        let submit = element("auth.submit")
        if app.keyboards.count > 0 { app.toolbars.buttons.firstMatch.exists ? app.toolbars.buttons.firstMatch.tap() : element("auth.title").tap() }
        tapReachably(submit)
        let closed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: submit)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 30), .completed, "Sign-in did not finish")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for alert in [app.alerts.firstMatch, springboard.alerts.firstMatch] where alert.waitForExistence(timeout: 2) {
            alert.buttons.element(boundBy: alert.buttons.count > 1 ? 1 : 0).tap()
        }
        settle()
    }

    /// `performAccessibilityAudit(for: .all)` on the current screen. Only findings on elements that belong to the
    /// system navigation bar or tab bar are ignored (logged as SYSTEM-UI); everything else fails.
    private func strictAudit(_ context: String) throws {
        let app = self.app!
        let bars = [app.navigationBars.firstMatch, app.tabBars.firstMatch].filter(\.exists)
        let barIDs = Set(bars.flatMap { bar in bar.descendants(matching: .any).allElementsBoundByIndex.map { "\($0.elementType.rawValue)|\($0.identifier)|\($0.label)" } })
        func isSystem(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
            guard let e = issue.element else { return false }
            return bars.contains { $0.frame == e.frame } || barIDs.contains("\(e.elementType.rawValue)|\(e.identifier)|\(e.label)")
        }
        var contrast: [XCUIElement] = []
        var unresolvedContrast = false
        try app.performAccessibilityAudit(for: .all) { issue in
            if isSystem(issue) { Self.log(context, "SYSTEM-UI", issue); return true }
            if issue.auditType == .contrast {
                // Confirmed below by measuring the element where it stands in the open (see confirmContrast).
                if let e = issue.element { contrast.append(e) } else { unresolvedContrast = true }
                Self.log(context, "RECHECK", issue)
                return true
            }
            Self.log(context, "ISSUE", issue)
            if issue.element == nil { self.attachUnresolved(context, issue) }
            return false
        }
        if unresolvedContrast {
            try app.performAccessibilityAudit(for: .contrast) { issue in
                if isSystem(issue) { return true }
                if let e = issue.element { contrast.append(e); Self.log(context, "RECHECK (2nd audit)", issue); return true }
                let ok = Self.visibleTextsMeetContrast(in: app, context)
                Self.log(context, ok ? "UNRESOLVED (visible texts measured OK)" : "ISSUE", issue)
                return ok
            }
        }
        confirmContrast(contrast, context)
    }

    /// The contrast audit scrolls the screen while it samples, so text is often sampled while it passes beneath the
    /// translucent navigation or tab bar (system material). Each reported element is scrolled into the open, clear
    /// of both bars, and its own rendering is measured; it fails below 4.5:1 or when it cannot be measured.
    private func confirmContrast(_ elements: [XCUIElement], _ context: String) {
        var seen = Set<String>()
        let scroll = app.scrollViews["event.detail"]
        for e in elements {
            let key = "\(e.elementType.rawValue)|\(e.identifier)|\(e.label)"
            guard seen.insert(key).inserted else { continue }
            guard e.exists else { XCTFail("[\(context)] contrast: '\(e.label)' no longer exists to measure"); continue }
            if scroll.exists {
                let window = app.windows.firstMatch.frame
                for _ in 0..<12 where e.frame.minY < 140 { scroll.swipeDown(velocity: .slow) }
                for _ in 0..<12 where e.frame.maxY > window.maxY - 120 { scroll.swipeUp(velocity: .slow) }
                bringToTop(e, in: scroll)
                Thread.sleep(forTimeInterval: 1)
            }
            let ratio = Self.measuredContrast(of: e)
            print(String(format: "A11Y-AUDIT [%@] CONTRAST-MEASURED %@ label='%@' frame=%@", context,
                         ratio.map { String(format: "%.1f:1", $0) } ?? "unmeasurable", e.label, "\(e.frame)"))
            if let ratio, ratio >= 4.5 { continue }
            XCTFail("[\(context)] contrast below 4.5:1 (or unmeasurable) for '\(e.label)'")
        }
    }

    private func bringToTop(_ element: XCUIElement, in scroll: XCUIElement) {
        for _ in 0..<4 {
            let y = element.frame.minY
            let target: CGFloat = 130
            guard y > target + 20 else { return }
            let window = app.windows.firstMatch.frame
            let startY = min(window.maxY - 140, y)
            let origin = scroll.coordinate(withNormalizedOffset: .zero)
            origin.withOffset(CGVector(dx: window.midX, dy: startY))
                .press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: window.midX, dy: max(target, startY - (y - target)))),
                       withVelocity: 300, thenHoldForDuration: 0.3)
        }
    }

    private func shot(_ name: String, focus: XCUIElement) {
        let scroll = app.scrollViews["event.detail"]
        if scroll.exists {
            // The audit and the contrast check leave the list scrolled elsewhere: come back above `focus` first.
            for _ in 0..<20 where !focus.exists || focus.frame.minY < 120 { scroll.swipeDown(velocity: .slow) }
            bringToTop(focus, in: scroll)
        }
        Thread.sleep(forTimeInterval: 1)
        let s = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: s); a.name = name; a.lifetime = .keepAlways; add(a)
        if let dir = ProcessInfo.processInfo.environment["OP_SHOT_DIR"], !dir.isEmpty {
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }
}

/// A fresh account on the dev API (`POST /api/v1/auth/signup`), made from the test process. The address uses the
/// `test.openpride.run` domain and the password is random per run; neither is reused and the password is never logged.
struct SyntheticDevAccount {
    let email: String
    let password: String

    static func register() throws -> SyntheticDevAccount {
        let letters = Array("abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        var rng = SystemRandomNumberGenerator()
        let tag = String((0..<6).map { _ in letters.randomElement(using: &rng)! }).lowercased()
        let account = SyntheticDevAccount(
            email: "qa-ios-attend-\(Int(Date().timeIntervalSince1970))-\(tag)@test.openpride.run",
            password: String((0..<24).map { _ in letters.randomElement(using: &rng)! }) + "-Qa9!")
        var req = URLRequest(url: URL(string: "https://dev.openpride.run/api/v1/auth/signup")!)
        precondition(req.url?.host == "dev.openpride.run", "synthetic accounts are made on dev only")
        req.httpMethod = "POST"
        req.setValue("https://dev.openpride.run", forHTTPHeaderField: "Origin")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "email": account.email, "password": account.password,
            "displayName": "QA iOS attend (synthetic, delete me)", "acceptTerms": true])
        final class Box: @unchecked Sendable { var status = 0; var text = "" }
        let box = Box(), done = DispatchSemaphore(value: 0)
        URLSession(configuration: .ephemeral).dataTask(with: req) { data, response, _ in
            box.status = (response as? HTTPURLResponse)?.statusCode ?? 0
            box.text = String(decoding: (data ?? Data()).prefix(300), as: UTF8.self)
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 45)
        guard box.status == 200 else { throw XCTSkip("dev sign-up returned \(box.status): \(box.text)") }
        return account
    }
}
