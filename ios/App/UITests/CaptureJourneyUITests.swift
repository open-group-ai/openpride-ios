import XCTest
import UIKit

/// OP-EVO-2026-12-07-01 end to end on the dev API: save an event from a link, as a member.
///
/// One synthetic account ("(QA synthetic)", `@openpride.invalid`) is created through the app's own
/// Create account screen and deleted at the end through Privacy → Delete account (`POST /me/delete`).
/// Journey: Safari → Share → OpenPride (extension saves the link) → app: paste link → check → save →
/// matched event → continue on another device → stop sharing → new plan → confirm → receipt; then a page
/// draft → edit → save → existing plan → confirm → receipt; then the revoked resume link shows a clear
/// error; after deletion the extension asks to open OpenPride to sign in.
///
/// Screenshots are attached to the result and, when `OP_SHOT_DIR` is set for the runner
/// (`TEST_RUNNER_OP_SHOT_DIR=…`), also written there as PNGs.
@MainActor
final class CaptureJourneyUITests: AccessibilityAuditCase {
    /// Public verified dev event: matched canonically.
    private let matchedLink = "https://dev.openpride.run/events/demo-community-picnic"
    /// Public page that is not an OpenPride event: a draft from what the page declares.
    private let draftLink = "https://www.agendalx.pt/"
    private static let displayName = "Capture QA (QA synthetic)"
    private let planTitle = "QA capture plan"

    private var email: String?
    private var password: String?
    private var accountDeleted = false

    func testCaptureJourney() throws {
        let stamp = Int(Date().timeIntervalSince1970)
        let letters = Array("abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let pw = String((0..<20).map { _ in letters.randomElement()! }) + "-Qa9!"
        let mail = "qa-capture-\(stamp)@openpride.invalid"
        launch(largeText: false)
        print("CAPTURE-UI synthetic account: \(mail)")
        addTeardownBlock { [weak self] in MainActor.assumeIsolated { self?.deleteLeftoverAccount() } }

        guard signUp(email: mail, password: pw) else { return }
        email = mail; password = pw
        skipWelcome()

        // 1. Share extension from Safari, signed in.
        shareFromSafari(matchedLink, expect: "share.state.matched", shot: "01-share-extension-matched")
        app.activate()

        // 2. Matched link: paste → check → save → handoff → stop → new plan → receipt.
        openCapture()
        paste(matchedLink)
        shot("02-link-entered")
        tapReachably(element("capture.check"))
        XCTAssertTrue(reveal("capture.create"), "Preview did not offer to save")
        shot("03-preview-matched")
        tapReachably(element("capture.create"))
        XCTAssertTrue(reveal("capture.handoff.start"), "Capture was not created (no next actions)")
        XCTAssertTrue(revealAbove("capture.event.title"), "Matched capture shows the verified event")
        shot("04-matched-capture")

        let token = handoffAndStop()

        let newTitle = element("capture.newPlanTitle")
        tapReachably(newTitle)
        newTitle.typeText(planTitle)
        dismissKeyboard()
        confirmAndExpectReceipt(shot: "07-matched-receipt")

        // 3. Draft from a page: check → save → edit title → save draft → existing plan → receipt.
        tapReachably(element("capture.startNew"))
        let url = element("capture.url")
        XCTAssertTrue(url.waitForExistence(timeout: 10))
        tapReachably(url)
        url.typeText(draftLink)
        dismissKeyboard()
        tapReachably(element("capture.check"))
        XCTAssertTrue(reveal("capture.create"), "Draft preview did not offer to save")
        tapReachably(element("capture.create"))
        XCTAssertTrue(revealAbove("capture.field.title"), "Draft capture was not created")
        waitForLoadingToFinish()
        shot("08-draft-review")
        let title = element("capture.field.title")
        tapReachably(title)
        clearText(title)
        title.typeText("QA capture draft event\n")
        dismissKeyboard()
        tapReachably(element("capture.saveDraft"))
        settle()
        waitForLoadingToFinish()
        pickPlan(planTitle)
        shot("09-draft-saved-existing-plan")
        confirmAndExpectReceipt(shot: "10-draft-receipt")

        // 4. The revoked resume link from step 2 shows a clear error.
        if let token { openRevokedResumeLink(token) }

        // 5. Delete the account, then the extension asks to sign in.
        try deleteAccountThroughUI()
        shareFromSafari(matchedLink, expect: "share.signIn", shot: "13-share-extension-signed-out")
    }

    // MARK: Steps

    private func openCapture() {
        select(.myLife)
        popToRoot()
        let row = element("mylife.capture")
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp() }
        row.tap()
        XCTAssertTrue(element("capture.url").waitForExistence(timeout: 15), "Capture screen did not open")
        settle()
    }

    /// The runner puts the link on the pasteboard; the app reads it only on the Paste tap (iOS may ask).
    private func paste(_ link: String) {
        UIPasteboard.general.string = link
        Thread.sleep(forTimeInterval: 1)
        print("CAPTURE-UI runner pasteboard has link: \(UIPasteboard.general.hasStrings)")
        tapReachably(element("capture.paste"))
        allowPasteIfAsked()
        let field = element("capture.url")
        let filled = expectation(for: NSPredicate(format: "value == %@", link), evaluatedWith: field)
        if XCTWaiter.wait(for: [filled], timeout: 5) != .completed {
            print("CAPTURE-UI paste did not fill the field (value=\(String(describing: field.value))); typing instead")
            tapReachably(field)
            field.typeText(link)
            dismissKeyboard()
        }
    }

    /// Continue on another device: link + expiry, then Stop sharing. Returns the (now revoked) token.
    private func handoffAndStop() -> String? {
        let start = element("capture.handoff.start")
        tapReachably(start)
        let link = element("capture.handoff.link")
        XCTAssertTrue(link.waitForExistence(timeout: 20), "Handoff link not shown")
        XCTAssertTrue(element("capture.handoff.expires").exists, "Handoff expiry not shown")
        XCTAssertTrue(element("capture.handoff.share").exists, "Share link not offered")
        tapReachably(element("capture.handoff.copy"))
        settle()
        shot("05-handoff-link")
        let text = link.label
        let token = text.components(separatedBy: "/capture/r/").last.flatMap { $0.isEmpty ? nil : $0 }
        XCTAssertTrue(text.hasPrefix("https://dev.openpride.run/capture/r/"), "Unexpected handoff link \(text)")
        tapReachably(element("capture.handoff.stop"))
        XCTAssertTrue(start.waitForExistence(timeout: 20), "Stop sharing did not revoke the link")
        settle()
        shot("06-handoff-stopped")
        return token
    }

    /// Lists load lazily: scrolls until the element is in the tree (it may be below the fold).
    private func reveal(_ id: String) -> Bool {
        let e = element(id)
        if e.waitForExistence(timeout: 15) { return true }
        for _ in 0..<6 {
            app.swipeUp()
            if e.waitForExistence(timeout: 2) { return true }
        }
        return false
    }

    /// Scrolls back up until the element is in the tree (the list keeps its scroll position).
    private func revealAbove(_ id: String) -> Bool {
        let e = element(id)
        if e.waitForExistence(timeout: 15) { return true }
        for _ in 0..<6 {
            app.swipeDown()
            if e.waitForExistence(timeout: 2) { return true }
        }
        return false
    }

    private func confirmAndExpectReceipt(shot name: String) {
        let confirm = element("capture.confirm")
        tapReachably(confirm)
        XCTAssertTrue(element("capture.done").waitForExistence(timeout: 30), "No receipt after confirming")
        settle()
        shot(name)
    }

    private func pickPlan(_ title: String) {
        let picker = element("capture.plan")
        for _ in 0..<6 where !(picker.exists && picker.isHittable) { app.swipeUp() }
        picker.tap()
        settle()
        let option = app.buttons[title].firstMatch.exists ? app.buttons[title].firstMatch : app.staticTexts[title].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 10), "Plan \(title) not offered")
        option.tap()
        settle()
    }

    /// Opens `openpride://capture/r/<token>` like a link from elsewhere (system prompt included).
    private func openRevokedResumeLink(_ token: String) {
        XCUIDevice.shared.system.open(URL(string: "openpride://capture/r/\(token)")!)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let openButton = springboard.buttons.matching(NSPredicate(format: "label == 'Abrir' OR label == 'Open'")).firstMatch
        if openButton.waitForExistence(timeout: 8) { openButton.tap() }
        let error = element("capture.resume.error")
        if !error.waitForExistence(timeout: 20) {
            // Fallback: the same deep link through the QA launch argument.
            app.terminate()
            app.launchArguments += ["-OPInitialLink", "openpride://capture/r/\(token)"]
            app.launch()
        }
        XCTAssertTrue(error.waitForExistence(timeout: 20), "Revoked resume link did not show an error")
        settle()
        shot("11-revoked-resume-link")
    }

    // MARK: Share Extension (Safari)

    private func shareFromSafari(_ link: String, expect identifier: String, shot name: String) {
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        safari.open(URL(string: link)!)
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 20), "Safari did not open")
        dismissSafariFirstRun(safari)
        Thread.sleep(forTimeInterval: 4)
        guard openShareSheet(safari) else {
            attachTree(safari, "Safari (no share button)")
            XCTFail("Safari share button not found"); return
        }
        let target = shareSheetItem("OpenPride", in: safari)
        guard let target else {
            attachTree(safari, "Share sheet (no OpenPride)")
            XCTFail("OpenPride is not in the share sheet"); return
        }
        target.tap()
        let result = safari.descendants(matching: .any)[identifier].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 30), "Share extension did not show \(identifier)")
        Thread.sleep(forTimeInterval: 1)
        shot(name)
        let done = safari.buttons["share.done"].firstMatch
        if done.exists { done.tap() }
        settle()
    }

    private func dismissSafariFirstRun(_ safari: XCUIApplication) {
        for label in ["Continuar", "Continue", "Agora não", "Not Now", "Fechar", "Close"] {
            let b = safari.buttons[label].firstMatch
            if b.waitForExistence(timeout: 1) { b.tap(); Thread.sleep(forTimeInterval: 1) }
        }
    }

    /// Safari's own controls (not the page's "Share" button): Share directly, or Page menu → Share.
    private func openShareSheet(_ safari: XCUIApplication) -> Bool {
        let direct = safari.buttons["ShareButton"].firstMatch
        if direct.waitForExistence(timeout: 3), direct.isHittable { direct.tap(); return true }
        let more = safari.buttons["MoreMenuButton"].firstMatch
        guard more.waitForExistence(timeout: 5) else { return false }
        more.tap()
        Thread.sleep(forTimeInterval: 1.5)
        let candidates = safari.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'ShareButton' OR label == 'Partilhar' OR label == 'Share'"))
            .allElementsBoundByIndex
            .filter { $0.isHittable && $0.elementType != .link && $0.frame.minY > 0 }
        guard let share = candidates.last else { attachTree(safari, "Safari page menu"); return false }
        share.tap()
        return true
    }

    /// The OpenPride cell in the share sheet's app row (not text on the web page behind it).
    private func shareSheetItem(_ label: String, in safari: XCUIApplication) -> XCUIElement? {
        Thread.sleep(forTimeInterval: 2.5)
        func find() -> XCUIElement? {
            for q in [safari.cells, safari.buttons, safari.collectionViews.descendants(matching: .any)] {
                let hits = q.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex.filter { $0.isHittable }
                if let h = hits.first { return h }
            }
            return nil
        }
        if let e = find() { return e }
        let row = safari.collectionViews.firstMatch
        for _ in 0..<3 where row.exists {
            row.swipeLeft()
            if let e = find() { return e }
        }
        attachTree(safari, "Share sheet")
        return nil
    }

    // MARK: Account

    private func signUp(email: String, password: String) -> Bool {
        select(.myLife)
        let signIn = element("mylife.signIn")
        XCTAssertTrue(signIn.waitForExistence(timeout: 10))
        signIn.tap()
        settle()
        let createMode = element("auth.mode").buttons.element(boundBy: 1)
        XCTAssertTrue(createMode.waitForExistence(timeout: 10), "Create account option not found")
        createMode.tap()
        type(Self.displayName, into: "auth.displayName")
        type(email, into: "auth.email")
        typePassword(password)
        dismissKeyboard()
        let terms = app.switches["auth.acceptTerms"].firstMatch
        tapReachably(terms)
        if terms.value as? String != "1" { terms.switches.firstMatch.tap() }
        let submit = element("auth.submit")
        tapReachably(submit)
        let closed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: submit)
        guard XCTWaiter.wait(for: [closed], timeout: 30) == .completed else {
            shot("00-sign-up-failed")
            XCTFail("Sign-up did not complete (dev rate limit or API error)")
            return false
        }
        dismissSystemAlert()
        return true
    }

    private func skipWelcome() {
        let skip = element("welcome.skip.toolbar")
        if skip.waitForExistence(timeout: 20) { skip.tap(); settle() }
    }

    private func deleteAccountThroughUI() throws {
        select(.myLife)
        popToRoot()
        let row = element("mylife.privacyScreen")
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp() }
        row.tap()
        XCTAssertTrue(element("privacy.blocks").waitForExistence(timeout: 15))
        waitForLoadingToFinish()
        let field = element("privacy.delete.field")
        for _ in 0..<8 where !(field.exists && field.isHittable) { app.swipeUp() }
        field.tap()
        field.typeText("DELETE")
        dismissKeyboard()
        let action = element("privacy.delete.action")
        for _ in 0..<4 where !(action.exists && action.isHittable) { app.swipeUp() }
        action.tap()
        select(.myLife)
        popToRoot()
        let signedOut = element("mylife.signIn").waitForExistence(timeout: 20)
        XCTAssertTrue(signedOut, "The app was not signed out after deleting the account")
        if signedOut { accountDeleted = true; shot("12-account-deleted") }
    }

    private func deleteLeftoverAccount() {
        guard email != nil, !accountDeleted, let app else { return }
        print("CAPTURE-UI deleting leftover synthetic account through the UI")
        if app.state != .runningForeground { app.activate() }
        try? deleteAccountThroughUI()
        if !accountDeleted { print("CAPTURE-UI WARNING: synthetic account \(email ?? "") was NOT deleted") }
    }

    // MARK: Helpers

    private func shot(_ name: String) {
        let s = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: s); a.name = name; a.lifetime = .keepAlways; add(a)
        if let dir = ProcessInfo.processInfo.environment["OP_SHOT_DIR"], !dir.isEmpty {
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    private func attachTree(_ target: XCUIApplication, _ name: String) {
        let a = XCTAttachment(string: target.debugDescription); a.name = name; a.lifetime = .keepAlways; add(a)
        print("CAPTURE-UI tree \(name):\n\(target.debugDescription.prefix(6000))")
        shot("debug-\(name.replacingOccurrences(of: " ", with: "-"))")
    }

    private func allowPasteIfAsked() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for alert in [app.alerts.firstMatch, springboard.alerts.firstMatch] where alert.waitForExistence(timeout: 3) {
            let allow = alert.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Permitir' OR label BEGINSWITH 'Allow'")).firstMatch
            (allow.exists ? allow : alert.buttons.element(boundBy: max(0, alert.buttons.count - 1))).tap()
            return
        }
    }

    private func dismissSystemAlert() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for alert in [app.alerts.firstMatch, springboard.alerts.firstMatch] where alert.waitForExistence(timeout: 2) {
            let notNow = alert.buttons.element(boundBy: alert.buttons.count > 1 ? 1 : 0)
            if notNow.exists { notNow.tap() }
        }
        settle()
    }

    private func popToRoot() {
        for _ in 0..<5 {
            let back = app.navigationBars.buttons.element(boundBy: 0)
            guard app.navigationBars.count > 0, back.exists,
                  back.identifier != "concierge.toolbar", back.frame.minX < 100 else { return }
            back.tap()
            settle()
        }
    }

    private func type(_ text: String, into identifier: String) {
        let field = element(identifier)
        XCTAssertTrue(field.waitForExistence(timeout: 5), "\(identifier) not found")
        tapReachably(field)
        field.typeText(text)
    }

    private func typePassword(_ password: String) {
        let field = element("auth.password")
        XCTAssertTrue(field.waitForExistence(timeout: 5), "auth.password not found")
        for _ in 0..<3 {
            tapReachably(field)
            let offer = app.buttons["GenerateStrongPasswordButton"]
            guard offer.waitForExistence(timeout: 3) else { break }
            let close = app.buttons["xmark"].firstMatch
            if close.exists { close.tap() } else { app.swipeDown() }
            settle()
        }
        field.typeText(password + "\n")
    }

    private func clearText(_ field: XCUIElement) {
        guard let value = field.value as? String, !value.isEmpty, value != field.placeholderValue else { return }
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: value.count + 2))
    }

    private func dismissKeyboard() {
        guard app.keyboards.count > 0 else { return }
        let done = app.toolbars.buttons.firstMatch
        if done.exists && done.isHittable { done.tap() } else { app.navigationBars.firstMatch.tap() }
        settle()
    }
}
