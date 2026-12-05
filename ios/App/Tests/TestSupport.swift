import Foundation
import XCTest
@testable import OpenPride

/// Intercepts every request of a session configured with it. Handlers are keyed by path.
final class MockURLProtocol: URLProtocol {
    struct Stub { var status: Int; var headers: [String: String] = [:]; var body: Data }
    nonisolated(unsafe) static var stubs: [String: Stub] = [:]
    nonisolated(unsafe) static var requests: [URLRequest] = []
    static let lock = NSLock()

    static func reset() { lock.lock(); stubs = [:]; requests = []; lock.unlock() }
    static func stub(_ path: String, status: Int = 200, headers: [String: String] = [:], json: String) {
        lock.lock(); stubs[path] = Stub(status: status, headers: headers, body: Data(json.utf8)); lock.unlock()
    }
    static func recorded() -> [URLRequest] { lock.lock(); defer { lock.unlock() }; return requests }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock()
        Self.requests.append(request)
        let stub = Self.stubs[request.url?.path ?? ""] ?? Stub(status: 404, body: Data("{\"error\":\"not_found\"}".utf8))
        Self.lock.unlock()
        var headers = stub.headers
        headers["Content-Type"] = "application/json"
        let resp = HTTPURLResponse(url: request.url!, statusCode: stub.status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}

    static func configuration() -> URLSessionConfiguration {
        let c = APIClient.ephemeralConfiguration()
        c.protocolClasses = [MockURLProtocol.self]
        return c
    }
}

func fixture(_ name: String) throws -> Data {
    let bundle = Bundle(for: MockURLProtocol.self)
    let url = try XCTUnwrap(bundle.url(forResource: name, withExtension: "json"), "missing fixture \(name).json")
    return try Data(contentsOf: url)
}
