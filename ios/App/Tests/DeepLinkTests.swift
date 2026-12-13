import XCTest
@testable import OpenPride

final class DeepLinkTests: XCTestCase {
    private func r(_ s: String) -> DeepLink? { DeepLinks.resolve(URL(string: s)!) }

    func testUniversalLinks() {
        XCTAssertEqual(r("https://openpride.run/events/lisbon-pride-march-2027"), .route(.event("lisbon-pride-march-2027")))
        XCTAssertEqual(r("https://dev.openpride.run/groups/queer-runners"), .route(.group("queer-runners")))
        XCTAssertEqual(r("https://openpride.run/news/0b6e3f9a-2c1d-4e5f-8a7b-9c0d1e2f3a4b"), .route(.news("0b6e3f9a-2c1d-4e5f-8a7b-9c0d1e2f3a4b")))
        XCTAssertEqual(r("https://openpride.run/organizations/ilga-portugal"), .route(.organization("ilga-portugal")))
        XCTAssertEqual(r("https://openpride.run/concierge"), .concierge)
        XCTAssertEqual(r("https://openpride.run/en/events/abc?utm=x"), .route(.event("abc")), "locale prefix and query are ignored")
    }

    func testCustomScheme() {
        XCTAssertEqual(r("openpride://events/abc"), .route(.event("abc")))
        XCTAssertEqual(r("openpride:///groups/g-1"), .route(.group("g-1")))
        XCTAssertEqual(r("openpride://concierge"), .concierge)
        XCTAssertEqual(r("openpride://organizations/x"), .route(.organization("x")))
        XCTAssertEqual(r("openpride://news/n1"), .route(.news("n1")))
        XCTAssertEqual(r("openpride://news"), .tab(.news))
        XCTAssertEqual(r("openpride://me"), .tab(.myLife))
        XCTAssertEqual(r("https://openpride.run/pt/events"), .tab(.discover))
        XCTAssertEqual(r("openpride://community"), .tab(.community))
    }

    func testRejectsForeignHostsAndUnsafeSegments() {
        XCTAssertNil(r("https://evil.example/events/abc"))
        XCTAssertEqual(r("https://openpride.run/events/"), .tab(.discover), "trailing slash without a slug opens the tab")
        XCTAssertNil(r("https://openpride.run/events/..%2F..%2Fadmin"))
        XCTAssertNil(r("https://openpride.run/admin"))
        XCTAssertNil(r("mailto:hi@openpride.run"))
    }

    func testTabsForRoutes() {
        XCTAssertEqual(DeepLink.route(.event("a")).tab, .discover)
        XCTAssertEqual(DeepLink.route(.organization("a")).tab, .discover)
        XCTAssertEqual(DeepLink.route(.group("a")).tab, .community)
        XCTAssertEqual(DeepLink.route(.news("a")).tab, .news)
        XCTAssertNil(DeepLink.concierge.tab)
    }

    @MainActor
    func testAppModelNavigatesDeepLink() {
        let app = AppModel(environment: .dev, store: MemorySecretStore(), configuration: MockURLProtocol.configuration())
        XCTAssertTrue(app.open(URL(string: "https://openpride.run/groups/queer-runners")!))
        XCTAssertEqual(app.selectedTab, .community)
        XCTAssertEqual(app.communityPath.count, 1)
        XCTAssertTrue(app.open(URL(string: "openpride://concierge")!))
        XCTAssertTrue(app.showConcierge)
        XCTAssertFalse(app.open(URL(string: "https://example.com/events/x")!))
    }
}
