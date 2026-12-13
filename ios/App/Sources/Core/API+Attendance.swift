import Foundation

// MARK: Ways to attend: the member's private choice (owner-only; memory only on the device)

private struct EventChoiceBody: Encodable {
    let mode: String
    let revision: Int?
}

extension APIClient {
    /// GET /api/v1/me/event-options/:eventId → the member's choice, or nil.
    func eventChoice(eventId: String) async throws -> AttendChoice? {
        try await send(.get, "/api/v1/me/event-options/\(eventId)", as: AttendChoiceResponse.self).choice
    }

    /// PUT {mode, revision?}. `current` must be the choice the member saw: its revision guards against another
    /// device's change, which comes back as `.stale` with the server's copy (409 `stale`).
    func setEventChoice(eventId: String, mode: AttendMode, current: AttendChoice?) async throws -> ChoiceResult {
        let req = try makeRequest(.put, "/api/v1/me/event-options/\(eventId)",
                                  body: EventChoiceBody(mode: mode.rawValue, revision: current?.revision))
        return try await choiceRequest(req) { .saved($0) }
    }

    /// DELETE ?revision=N (when the member had a choice).
    func clearEventChoice(eventId: String, current: AttendChoice?) async throws -> ChoiceResult {
        let req = try makeRequest(.delete, "/api/v1/me/event-options/\(eventId)", query: ["revision": current.map { String($0.revision) }])
        return try await choiceRequest(req) { _ in .saved(nil) }
    }

    private func choiceRequest(_ req: URLRequest, ok: (AttendChoice?) -> ChoiceResult) async throws -> ChoiceResult {
        let (data, http) = try await rawData(req)
        captureSessionCookie(from: http)
        if http.statusCode == 409, let body = try? OPJSON.decoder().decode(AttendChoiceResponse.self, from: data), body.error == "stale" {
            return .stale(body.choice)
        }
        try Self.check(http, data)
        do { return ok(try OPJSON.decoder().decode(AttendChoiceResponse.self, from: data).choice) }
        catch { throw APIError.decoding(String(describing: error)) }
    }
}
