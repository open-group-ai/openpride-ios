import Foundation

/// A 409 from a capture write that the screen resolves instead of showing as an error.
enum CaptureConflict: Error, Equatable {
    /// The capture changed elsewhere; this is its current version (refresh and tell the member).
    case stale(Capture)
    /// Already saved (possibly by an earlier attempt whose response was lost); this is the stored receipt.
    case alreadyConfirmed(CaptureReceipt)
}

// Capture contract v1 routes (`apps/api/src/routes/captures.ts`).
extension APIClient {
    /// Guest-safe preview: cleaned link, host, removed tracking parameters and a canonical event match.
    func checkCapture(url: String) async throws -> CaptureCheck {
        try await send(.post, "/api/v1/captures/check", body: CaptureCheckBody(url: url))
    }
    /// Member only. Returns the existing capture when the same link was saved within its lifetime.
    func createCapture(url: String, surface: String = "ios") async throws -> CaptureCreateResponse {
        try await send(.post, "/api/v1/captures", body: CaptureCreateBody(url: url, surface: surface))
    }
    func captures() async throws -> [Capture] { try await send(.get, "/api/v1/captures", as: CapturesResponse.self).captures }
    func capture(_ id: String) async throws -> Capture { try await send(.get, "/api/v1/captures/\(id)", as: CaptureResponse.self).capture }
    func resumeCapture(token: String) async throws -> Capture {
        try await send(.get, "/api/v1/captures/resume/\(token)", as: CaptureResponse.self).capture
    }
    func updateCapture(id: String, _ patch: CapturePatch) async throws -> Capture {
        try await captureWrite(.patch, "/api/v1/captures/\(id)", body: patch, as: CaptureResponse.self).capture
    }
    func confirmCapture(id: String, _ body: CaptureConfirmBody) async throws -> CaptureConfirmResponse {
        try await captureWrite(.post, "/api/v1/captures/\(id)/confirm", body: body, as: CaptureConfirmResponse.self)
    }
    /// Discard deletes the capture, its draft and any resume reference immediately.
    func discardCapture(id: String) async throws { try await sendIgnoringBody(.delete, "/api/v1/captures/\(id)") }

    /// Short-lived (30 min), account-bound resume reference for continuing on another device.
    /// Issuing a new one revokes the previous one; confirming or discarding also revokes it.
    func createCaptureHandoff(id: String) async throws -> CaptureHandoff {
        try await send(.post, "/api/v1/captures/\(id)/handoff")
    }
    /// Revokes the resume reference now (204). The link then stops resolving.
    func revokeCaptureHandoff(id: String) async throws { _ = try await sendIgnoringBody(.delete, "/api/v1/captures/\(id)/handoff") }

    /// Like `send`, but a 409 carrying the current capture or the stored receipt becomes a `CaptureConflict`.
    private func captureWrite<T: Decodable>(_ method: HTTPMethod, _ path: String, body: Encodable, as type: T.Type) async throws -> T {
        let req = try makeRequest(method, path, body: body)
        let (data, http) = try await rawData(req)
        captureSessionCookie(from: http)
        if http.statusCode == 409, let b = try? OPJSON.decoder().decode(CaptureConflictBody.self, from: data) {
            if b.error == "stale", let c = b.capture { throw CaptureConflict.stale(c) }
            if b.error == "already_confirmed", let r = b.receipt { throw CaptureConflict.alreadyConfirmed(r) }
        }
        try Self.check(http, data)
        do { return try OPJSON.decoder().decode(T.self, from: data) }
        catch { throw APIError.decoding(String(describing: error)) }
    }
}
