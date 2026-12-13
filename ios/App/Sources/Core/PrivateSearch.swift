import Foundation

struct PrivateSearch: Decodable, Identifiable {
    let id: String
    let scope: WatchScope
    let status: String
    let expiresAt: String
    let revision: Int
}

struct WatchScope: Decodable, Equatable {
    var city: String?
    var windowDays = 30
    var category: String?
    var attend: String?
    var free = false
    var maxCost: Double?

    // Do not forward the prompt, selected date or personal needs to a saved search.
    var fields: [String: JSONValue] {
        ["city": attend == "online" ? .null : city.map(JSONValue.string) ?? .null,
         "windowDays": .number(Double(windowDays)), "category": category.map(JSONValue.string) ?? .null,
         "attend": attend.map(JSONValue.string) ?? .null, "free": .bool(free),
         "maxCost": free ? .null : maxCost.map(JSONValue.number) ?? .null]
    }

    static func suggested(intent: JSONValue?, resolved: JSONValue?) -> WatchScope? {
        let city = intent?["city"]?.stringValue
        let mode = resolved?["attend"]?.stringValue
        guard mode == "online" ? city == nil : city?.isEmpty == false else { return nil }
        var category: String?
        if case .array(let list) = intent?["categories"] {
            guard list.count <= 1 else { return nil }
            category = list.first?.stringValue
        }
        let free = intent?["freeOnly"] == .bool(true) || intent?["free_only"] == .bool(true)
        let maximum = (intent?["budgetMax"] ?? intent?["budget_max"])?.stringValue.flatMap(Double.init)
        return WatchScope(city: city, category: category, attend: mode, free: free, maxCost: free ? nil : maximum)
    }
}

struct WatchAttempt {
    private var previous: [String: JSONValue]?
    private var key = UUID().uuidString

    mutating func identifier(for body: [String: JSONValue]) -> String {
        if body != previous { previous = body; key = UUID().uuidString }
        return key
    }
}

struct SeriesUpdate: Decodable, Identifiable {
    let id: String
    let title: String
    let slug: String
    let startsAt: String
    let timezone: String?
    let allDay: Bool?
    let status: String

    static func reference(_ payload: JSONValue?) -> String? {
        guard let id = payload?["seriesId"]?.stringValue, id.utf8.count == 21,
              id.range(of: "^s[0-9a-f]{20}$", options: .regularExpression) != nil else { return nil }
        return id
    }
}

struct WatchPage: Decodable { let events: [Event]; let nextOffset: Int? }

extension APIClient {
    func seriesUpdates(_ payload: JSONValue?) async throws -> [SeriesUpdate] {
        guard let id = SeriesUpdate.reference(payload) else { throw APIError.notFound }
        struct Response: Decodable { let dates: [SeriesUpdate] }
        return try await send(.get, "/api/v1/me/series-follows/\(id)/updates", as: Response.self).dates
    }


    func privateSearches() async throws -> [PrivateSearch] {
        struct Response: Decodable { let searches: [PrivateSearch] }
        return try await send(.get, "/api/v1/me/saved-searches", as: Response.self).searches
    }
    func saveSearch(_ fields: [String: JSONValue], id: String?, key: String?) async throws -> PrivateSearch {
        struct Response: Decodable { let search: PrivateSearch }
        return try await send(id == nil ? .post : .patch, "/api/v1/me/saved-searches" + (id.map { "/" + $0 } ?? ""),
                              body: fields, idempotencyKey: key, as: Response.self).search
    }
    func deleteSearch(id: String) async throws {
        try await sendIgnoringBody(.delete, "/api/v1/me/saved-searches/\(id)")
    }
    func matches(_ search: PrivateSearch, offset: Int) async throws -> WatchPage {
        try await send(.get, "/api/v1/me/saved-searches/\(search.id)/matches",
                       query: ["offset": String(offset), "revision": String(search.revision)])
    }
}
