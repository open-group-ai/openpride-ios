import XCTest

/// Cold-launch time of the app (process start to first frame), averaged over the default 5 runs.
final class LaunchPerformanceTests: XCTestCase {
    @MainActor
    func testLaunchPerformance() throws {
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
