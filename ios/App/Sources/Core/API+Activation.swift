import Foundation

// Member activation routes (`apps/api/src/routes/activation.ts`) and poster/PDF intake (`organize.ts`).
extension APIClient {
    func follows() async throws -> FollowsResponse { try await send(.get, "/api/v1/me/follows") }
    /// PUT/DELETE /api/v1/me/follows/{city|category}/{key}. Unknown cities or categories answer `not_found`.
    func setTopicFollow(_ kind: TopicKind, key: String, following: Bool) async throws -> Bool {
        try await send(following ? .put : .delete, "/api/v1/me/follows/\(kind.rawValue)/\(key)", as: FollowFlag.self).following
    }
    /// Saves (or skips) the optional onboarding and returns the refreshed member.
    func saveOnboarding(_ body: OnboardingBody) async throws -> User? {
        try await send(.put, "/api/v1/me/onboarding", body: body, as: UserResponse.self).user
    }
    /// Reads a poster image or PDF into an event draft. Nothing is created or published. Errors carry `rate_limited`,
    /// `ai_unavailable`, `file_too_large`, `image_too_large`, `unsupported_type`, `type_mismatch`, `empty_file`,
    /// `corrupt_pdf` or `pdf_no_text`.
    func extractEvent(_ file: ExtractBody.File) async throws -> ExtractResponse {
        var req = try makeRequest(.post, "/api/v1/organize/extract", body: ExtractBody(file: file))
        req.timeoutInterval = 90 // the model reads the whole poster
        let (data, http) = try await rawData(req)
        captureSessionCookie(from: http)
        try Self.check(http, data)
        do { return try OPJSON.decoder().decode(ExtractResponse.self, from: data) }
        catch { throw APIError.decoding(String(describing: error)) }
    }
}
