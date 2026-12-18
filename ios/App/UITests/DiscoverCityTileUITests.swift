import XCTest

/// The Lisboa / Porto photo tiles filter Discover in one tap and clear on a second tap.
final class DiscoverCityTileUITests: AccessibilityAuditCase {
    func testCityTileTogglesFilter() throws {
        launch(largeText: false)
        select(.discover)
        let lisboa = element("discover.city.lisboa")
        XCTAssertTrue(lisboa.waitForExistence(timeout: 10))
        XCTAssertFalse(lisboa.isSelected)
        lisboa.tap()
        settle()
        XCTAssertTrue(lisboa.isSelected, "Tapping the Lisboa tile selects it")
        XCTAssertFalse(element("discover.city.porto").isSelected)
        lisboa.tap()
        settle()
        XCTAssertFalse(lisboa.isSelected, "Tapping again clears the city filter")
    }
}
