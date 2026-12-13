import XCTest
import UIKit

/// Signed out, no account: the Capture screen's Paste control fills the link field from the clipboard.
@MainActor
final class PasteUITests: AccessibilityAuditCase {
    func testPasteFillsLinkField() throws {
        let link = "https://dev.openpride.run/events/demo-community-picnic"
        // Fresh simulator: signed out already. `-OPInitialLink` opens Capture without the system URL prompt.
        launch(largeText: false, signedOut: false, arguments: ["-OPInitialLink", "openpride://capture"])
        let field = element("capture.url")
        XCTAssertTrue(field.waitForExistence(timeout: 20), "Capture screen did not open")
        settle()
        UIPasteboard.general.string = link
        XCTAssertTrue(UIPasteboard.general.hasStrings, "Runner could not set the clipboard")
        let paste = element("capture.paste")
        XCTAssertTrue(paste.waitForExistence(timeout: 5), "Paste control missing")
        paste.tap()
        let filled = expectation(for: NSPredicate(format: "value == %@", link), evaluatedWith: field)
        let result = XCTWaiter.wait(for: [filled], timeout: 10)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "paste-filled-link-field"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertEqual(result, .completed, "Paste did not fill the field (value=\(String(describing: field.value)))")
    }
}
