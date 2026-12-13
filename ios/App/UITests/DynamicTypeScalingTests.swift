import XCTest

/// Evidence behind the `.dynamicType` rule in `AuditFilter`: the app's text (custom fonts with
/// `relativeTo:`, in plain text and inside cards) really grows at an accessibility text size. Measures the same elements at the default size and at AX XL.
@MainActor
final class DynamicTypeScalingTests: XCTestCase {
    private struct Probe { let tab: Int; let identifier: String }

    /// Home and My Life body text, Discover's Cities card and, when the API returns events, the
    /// first event card. Buttons and list rows are not probed: their 44pt minimum height hides
    /// the growth of a one-line label.
    private let probes = [
        Probe(tab: 0, identifier: "home.join.message"),
        Probe(tab: 1, identifier: "discover.cities"),
        Probe(tab: 1, identifier: "event.card"),
        Probe(tab: 4, identifier: "mylife.signedOut.message"),
    ]

    func testTextGrowsAtAccessibilitySizes() throws {
        let normal = try heights(largeText: false)
        let large = try heights(largeText: true)
        var compared = 0
        for (id, base) in normal {
            guard let big = large[id] else { continue }
            compared += 1
            XCTAssertGreaterThan(big, base * 1.4, "\(id) did not scale with Dynamic Type (\(base) → \(big))")
        }
        XCTAssertGreaterThanOrEqual(compared, 3, "Too few elements found to compare")
    }

    private func heights(largeText: Bool) throws -> [String: CGFloat] {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(pt-PT)", "-AppleLocale", "pt_PT"]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        }
        app.launch()
        defer { app.terminate() }
        var result: [String: CGFloat] = [:]
        for probe in probes {
            app.tabBars.buttons.element(boundBy: probe.tab).tap()
            let element = app.descendants(matching: .any).matching(identifier: probe.identifier).firstMatch
            for _ in 0..<5 where element.waitForExistence(timeout: 6) == false || !element.isHittable { app.swipeUp() }
            if element.exists { result[probe.identifier] = element.frame.height }
        }
        return result
    }
}
