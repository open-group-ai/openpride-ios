#if DEBUG && targetEnvironment(simulator)
import SwiftUI

/// Answers every API call from a folder of sample files, so the screens can be drawn in the simulator without an
/// account or a network. The folder belongs to the UI tests (`OP_SAMPLES`); nothing of it ships in the app.
final class SampleAPI: URLProtocol {
    static let folder = ProcessInfo.processInfo.environment["OP_SAMPLES"].map { URL(fileURLWithPath: $0) }

    /// `-OPScheme dark` draws the app dark whatever the simulator is set to.
    static var scheme: ColorScheme? {
        switch UserDefaults.standard.string(forKey: "OPScheme") { case "dark": .dark; case "light": .light; default: nil }
    }

    @MainActor static func appModel() -> AppModel {
        guard folder != nil else { return AppModel() }
        let configuration = APIClient.ephemeralConfiguration()
        configuration.protocolClasses = [SampleAPI.self]
        return AppModel(environment: .dev, store: MemorySecretStore(), configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let folder = Self.folder else { return }
        let path = url.path.replacingOccurrences(of: "/api/v1/", with: "").replacingOccurrences(of: "/", with: "_")
        let name = "\((request.httpMethod ?? "GET").lowercased())_\(path).json"
        let text = try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
        let body = text.map(Self.dated) ?? #"{"error":"not_found"}"#
        let response = HTTPURLResponse(url: url, statusCode: text == nil ? 404 : 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])
        if let response { client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed) }
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    /// Sample files write dates relative to today: "@+2d19h@" is in two days at 19:00, "@-3h@" three hours ago.
    static func dated(_ text: String) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Lisbon") ?? .gmt
        return text.replacing(#/@([+-][0-9]+)d([0-9]+)h@/#) { m in
            let day = calendar.date(byAdding: .day, value: Int(m.1) ?? 0, to: calendar.startOfDay(for: Date())) ?? Date()
            return day.addingTimeInterval((Double(m.2) ?? 0) * 3600).ISO8601Format()
        }
        .replacing(#/@-([0-9]+)h@/#) { m in Date(timeIntervalSinceNow: -(Double(m.1) ?? 0) * 3600).ISO8601Format() }
    }
}
#endif
