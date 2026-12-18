import XCTest

/// Shared launch, navigation and audit helpers for the accessibility UI tests (signed out and signed in).
///
/// Every `audit(_:)` runs `performAccessibilityAudit(for: .all)` twice: in light appearance and again in dark
/// appearance (`XCUIDevice.appearance`), so both colour schemes are checked against the same `AuditFilter`.
/// Navigation uses accessibility identifiers (or tab bar position, which does not depend on the language).
@MainActor
class AccessibilityAuditCase: XCTestCase {
    var app: XCUIApplication!
    var largeText = false

    override func setUp() async throws {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .light
    }

    override func tearDown() async throws {
        app?.terminate()
        app = nil
        XCUIDevice.shared.appearance = .light
    }

    /// Tab bar order (`AppTab.allCases`); position keeps the tests independent of the language. On iPhone
    /// the bar shows the first four tabs and More; Community and News are rows of the More list, in order.
    enum Tab: Int, CustomStringConvertible {
        case home, discover, inbox, myLife, community, news
        var description: String { ["Home", "Discover", "Inbox", "My Life", "Community", "News"][rawValue] }
        /// Row in the system More list when the tab does not fit the bar.
        var moreIndex: Int? { rawValue >= 4 ? rawValue - 4 : nil }
    }

    /// Launches the Debug app against the dev API. `signedOut` signs out a session left in the simulator
    /// keychain; the signed-in tests relaunch with it off to keep their account's session.
    /// `textSize` overrides the accessibility size used when `largeText` is on (default AX XL).
    func launch(largeText: Bool, signedOut: Bool = true, textSize: String? = nil, arguments: [String] = []) {
        self.largeText = largeText
        app = XCUIApplication()
        // Portuguese (the default language, and the longest strings) keeps runs comparable.
        app.launchArguments += ["-AppleLanguages", "(pt-PT)", "-AppleLocale", "pt_PT"]
        // Never production: the tests create and delete synthetic accounts.
        app.launchArguments += ["-OPEnvironment", "dev"]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", textSize ?? "UICTContentSizeCategoryAccessibilityXL"]
        }
        app.launchArguments += arguments
        app.launch()
        if signedOut { ensureSignedOut() }
    }

    func select(_ tab: Tab) {
        let buttons = app.tabBars.buttons
        guard let row = tab.moreIndex else {
            let button = buttons.element(boundBy: tab.rawValue)
            XCTAssertTrue(button.waitForExistence(timeout: 10), "Tab bar button \(tab) not found")
            button.tap()
            settle()
            return
        }
        // Overflow tab: open More (the last bar button), then its row.
        let more = buttons.element(boundBy: 4)
        XCTAssertTrue(more.waitForExistence(timeout: 10), "More tab not found")
        more.tap()
        settle()
        let cell = app.cells.element(boundBy: row)
        XCTAssertTrue(cell.waitForExistence(timeout: 10), "More row for \(tab) not found")
        cell.tap()
        settle()
    }

    /// Lets navigation transitions and scroll deceleration finish, so the contrast audit samples
    /// the final rendering rather than a cross-fade.
    func settle() { Thread.sleep(forTimeInterval: 1.5) }

    /// The simulator takes a few seconds to re-render every window after an appearance change.
    func settleAppearance() { Thread.sleep(forTimeInterval: 4) }

    func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// The signed-out audit covers the signed-out app. A session left in the simulator keychain by an earlier
    /// manual run is signed out through the normal UI, never through a test-only shortcut.
    func ensureSignedOut() {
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

    func waitForContent(of identifier: String) {
        XCTAssertTrue(element(identifier).waitForExistence(timeout: 15), "\(identifier) not found")
        waitForLoadingToFinish()
    }

    /// Waits (up to 20 s) until no loading indicator is on screen, so the audit sees loaded content
    /// or the honest empty/error state rather than a spinner.
    func waitForLoadingToFinish() {
        let spinner = app.activityIndicators.firstMatch
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: spinner)
        _ = XCTWaiter.wait(for: [gone], timeout: 20)
        settle()
    }

    /// Waits (up to 6 s) until two snapshots of the screen half a second apart have the same element frames and
    /// labels, i.e. no transition, animation or late content change is still running.
    func waitForStableLayout() {
        func signature() -> [String] {
            guard let root = try? app.snapshot() else { return [] }
            var out: [String] = []
            func walk(_ s: XCUIElementSnapshot) { out.append("\(s.elementType.rawValue)|\(s.label)|\(s.frame)"); s.children.forEach(walk) }
            walk(root)
            return out
        }
        var last = signature()
        for _ in 0..<12 {
            Thread.sleep(forTimeInterval: 0.5)
            let now = signature()
            if now == last { return }
            last = now
        }
        print("A11Y-AUDIT layout still changing after 6 s")
    }

    /// An extra audit for investigation only: every finding is logged as DIAG and never fails the test. Findings
    /// with no resolvable element get a screenshot taken at that moment and a dump of the accessibility tree.
    func diagnosticAudit(_ context: String, types: XCUIAccessibilityAuditType) throws {
        let app = self.app!
        var dumped = false
        try app.performAccessibilityAudit(for: types) { issue in
            Self.log(context, "DIAG", issue)
            if issue.element == nil, !dumped {
                dumped = true
                self.attachUnresolved(context, issue)
            }
            return true
        }
    }

    /// Screenshot (taken while the audit is running) plus the accessibility tree, for a finding without element.
    func attachUnresolved(_ context: String, _ issue: XCUIAccessibilityAuditIssue) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "\(context) unresolved: \(issue.compactDescription)"
        shot.lifetime = .keepAlways
        add(shot)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "\(context) tree at unresolved: \(issue.compactDescription)"
        tree.lifetime = .keepAlways
        add(tree)
        print("A11Y-AUDIT [\(context)] TREE at unresolved \(issue.compactDescription):\n\(app.debugDescription)")
    }

    func tapReachably(_ element: XCUIElement) {
        for _ in 0..<4 where !element.isHittable { app.swipeUp() }
        element.tap()
    }

    /// Audits the screen in light and then in dark appearance. The audit itself scrolls to reach content
    /// below the fold.
    func audit(_ screen: String) throws {
        let context = screen + (largeText ? " [AX XL]" : "")
        try performAudit(context)
        XCUIDevice.shared.appearance = .dark
        settleAppearance()
        defer { XCUIDevice.shared.appearance = .light; settleAppearance() }
        try performAudit(context + " [dark]")
    }

    /// Light VoiceOver reading-order check: the elements with these identifiers are exposed to
    /// accessibility in this order (the order of the accessibility tree, which VoiceOver follows), and
    /// the first one (the screen's heading) is not hidden behind a later one. Elements missing from the
    /// tree fail the check, so the identifiers must all be on screen.
    func assertReadingOrder(_ identifiers: [String], _ screen: String, file: StaticString = #filePath, line: UInt = #line) {
        // A depth-first walk of one snapshot of the tree (a query's results are not in tree order: text
        // fields came back before static texts).
        var seen: [String] = []
        func walk(_ s: XCUIElementSnapshot) {
            if identifiers.contains(s.identifier), !seen.contains(s.identifier) { seen.append(s.identifier) }
            s.children.forEach(walk)
        }
        if let root = try? app.snapshot() { walk(root) }
        XCTAssertEqual(seen, identifiers, "VoiceOver order on \(screen)", file: file, line: line)
        if let first = identifiers.first {
            let heading = element(first)
            XCTAssertTrue(heading.exists && !heading.label.isEmpty, "\(screen): heading \(first) has no label", file: file, line: line)
        }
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
        var attached = false
        var elementDetectionRecheck = false
        try app.performAccessibilityAudit(for: .all) { issue in
            var ignored = AuditFilter.isKnownFalsePositive(issue, in: app, largeText: largeText)
            var verdict = ignored ? "FILTERED" : "ISSUE"
            if !ignored, issue.element == nil, issue.auditType != .contrast, !attached {
                // No element to point at: keep what the screen showed and its tree at the moment of the finding.
                attached = true
                self.attachUnresolved(context, issue)
            }
            if !ignored, issue.auditType == .elementDetection, issue.element == nil {
                // "Potentially inaccessible text" with no element: seen when form text scrolls under the
                // translucent tab bar, where it is still drawn (blurred) but not exposed to accessibility
                // (Profile, dark, 2026-12-06: a placeholder visible through the bar). Confirmed with a second
                // element-detection audit below; it fails only if it is reported again.
                elementDetectionRecheck = true
                ignored = true
                verdict = "RECHECK"
            }
            if !ignored, issue.auditType == .contrast {
                if let e = issue.element { pending.keys.insert(PendingFindings.key(e)) } else { pending.unresolved = true }
                ignored = true
                verdict = "RECHECK"
            }
            Self.log(context, verdict, issue)
            return ignored
        }
        if elementDetectionRecheck {
            try app.performAccessibilityAudit(for: .elementDetection) { issue in
                if AuditFilter.isKnownFalsePositive(issue, in: app, largeText: largeText) { return true }
                Self.log(context, issue.element == nil ? "ISSUE (reported again)" : "ISSUE", issue)
                return false
            }
        }
        guard !pending.keys.isEmpty || pending.unresolved else { return }
        try app.performAccessibilityAudit(for: .contrast) { issue in
            if AuditFilter.isKnownFalsePositive(issue, in: app, largeText: largeText) { return true }
            if issue.element == nil, pending.unresolved {
                // Reported twice for a node XCUITest cannot resolve (the audit scrolled its cell away, so
                // there is no frame or label to check). Every text visible in the open (clear of the bars)
                // is measured instead; the finding fails unless all of them are at least 4.5:1.
                if pending.visibleTextsOK == nil { pending.visibleTextsOK = Self.visibleTextsMeetContrast(in: app, context) }
                let ok = pending.visibleTextsOK!
                Self.log(context, ok ? "UNRESOLVED (visible texts measured OK)" : "ISSUE", issue)
                return ok
            }
            guard let e = issue.element, pending.keys.contains(PendingFindings.key(e)) else {
                Self.log(context, "UNCONFIRMED", issue)
                return true
            }
            pending.keys.remove(PendingFindings.key(e))
            // Reported twice. Measure the element's own rendering: if its text and background colours are at
            // least 4.5:1 where it stands, the audit sampled it elsewhere during its scroll (e.g. under a bar).
            if e.elementType == .staticText, let ratio = Self.measuredContrast(of: e), ratio >= 4.5 {
                Self.log(context, String(format: "MEASURED-OK %.1f:1", ratio), issue)
                return true
            }
            Self.log(context, "ISSUE", issue)
            return false
        }
        for key in pending.keys {
            print("A11Y-AUDIT [\(context)] NOT-REPRODUCED contrast \(key)")
        }
    }

    /// Measures every static text on screen that is clear of the navigation, tool and tab bars (glass,
    /// whose background is whatever scrolls beneath it). Texts that cannot be measured are logged and skipped.
    static func visibleTextsMeetContrast(in app: XCUIApplication, _ context: String) -> Bool {
        let window = app.windows.firstMatch.frame
        let bars = (app.navigationBars.allElementsBoundByIndex + app.tabBars.allElementsBoundByIndex
                    + app.toolbars.allElementsBoundByIndex).map(\.frame).filter { $0.height < window.height / 2 }
        var ok = true
        for t in app.staticTexts.allElementsBoundByIndex {
            let f = t.frame
            guard !f.isEmpty, window.contains(f), !bars.contains(where: { $0.intersects(f) }) else { continue }
            guard let ratio = measuredContrast(of: t) else {
                print("A11Y-AUDIT [\(context)] UNMEASURED label='\(t.label)' frame=\(f)")
                continue
            }
            if ratio < 4.5 {
                print(String(format: "A11Y-AUDIT [%@] MEASURED-LOW %.1f:1 label='%@' frame=%@", context, ratio, t.label, "\(f)"))
                ok = false
            }
        }
        return ok
    }

    /// WCAG contrast between the two most common colours of the element's screenshot (background and text
    /// fill). Returns nil when the text colour cannot be told apart reliably (too few pixels).
    static func measuredContrast(of e: XCUIElement) -> Double? {
        guard e.exists, let cg = e.screenshot().image.cgImage else { return nil }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var counts: [UInt32: Int] = [:]
        for i in stride(from: 0, to: px.count, by: 4) {
            counts[UInt32(px[i]) << 16 | UInt32(px[i + 1]) << 8 | UInt32(px[i + 2]), default: 0] += 1
        }
        let top = counts.sorted { $0.value > $1.value }
        guard top.count >= 2, top[1].value >= 50 else { return nil }
        func luminance(_ c: UInt32) -> Double {
            func ch(_ v: UInt32) -> Double { let s = Double(v) / 255; return s <= 0.03928 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4) }
            return 0.2126 * ch(c >> 16 & 0xFF) + 0.7152 * ch(c >> 8 & 0xFF) + 0.0722 * ch(c & 0xFF)
        }
        let a = luminance(top[0].key), b = luminance(top[1].key)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    static func log(_ context: String, _ verdict: String, _ issue: XCUIAccessibilityAuditIssue) {
        let e = issue.element
        print("A11Y-AUDIT [\(context)] \(verdict) type=\(issue.auditType.rawValue) "
              + "\"\(issue.compactDescription)\" element=\(e.map { "\($0.elementType.rawValue) id='\($0.identifier)' label='\($0.label)' frame=\($0.frame)" } ?? "nil") "
              + "detail=\"\(issue.detailedDescription)\"" + (e == nil ? " issue=\(String(reflecting: issue))" : ""))
    }
}

/// Contrast findings waiting for the confirming audit, keyed by element type, identifier and label.
private final class PendingFindings {
    var keys: Set<String> = []
    /// A contrast finding whose element XCUITest could not resolve, waiting for the confirming audit.
    var unresolved = false
    var visibleTextsOK: Bool?
    static func key(_ e: XCUIElement) -> String { "\(e.elementType.rawValue)|\(e.identifier)|\(e.label)" }
}
