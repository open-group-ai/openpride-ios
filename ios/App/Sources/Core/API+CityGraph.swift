import Foundation

// City Graph, Pride Passport, shared plans and Concierge workflows (OP-EVO-2026-12-05-01).
// Paths mirror `apps/api/src/routes/{cities,passport,plans,workflows}.ts`.

extension APIClient {
    // MARK: Cities & places (public)
    func cityHubs() async throws -> [CityHubSummary] { try await send(.get, "/api/v1/cities", as: CitiesResponse.self).hubs ?? [] }
    func cityHub(_ slug: String, accessible: Bool = false) async throws -> CityHubResponse {
        try await send(.get, "/api/v1/cities/\(slug)", query: ["accessible": accessible ? "true" : nil])
    }
    func cityMap(_ slug: String) async throws -> [MapPoint] { try await send(.get, "/api/v1/cities/\(slug)/map", as: CityMapResponse.self).points }
    func place(_ slug: String) async throws -> PlaceDetailResponse { try await send(.get, "/api/v1/places/\(slug)") }
    func fileCorrection(entityKind: String, entityId: String, kind: String, body: String) async throws -> CorrectionResponse {
        try await send(.post, "/api/v1/corrections", body: CorrectionBody(entityKind: entityKind, entityId: entityId, kind: kind, body: body))
    }

    // MARK: Pride Passport (private)
    func passport() async throws -> PassportResponse { try await send(.get, "/api/v1/me/passport") }
    func addPassportEntry(_ b: PassportEntryBody) async throws -> PassportEntry {
        try await send(.post, "/api/v1/me/passport", body: b, as: PassportEntryResponse.self).entry
    }
    func deletePassportEntry(_ id: String) async throws { try await sendIgnoringBody(.delete, "/api/v1/me/passport/\(id)") }
    func updatePassportSettings(_ b: PassportSettingsBody) async throws -> PassportSettings {
        try await send(.put, "/api/v1/me/passport/settings", body: b, as: PassportSettingsResponse.self).settings
    }
    func exportPassport() async throws -> Data {
        let req = try makeRequest(.get, "/api/v1/me/passport/export")
        let (data, http) = try await rawData(req)
        try Self.check(http, data)
        return data
    }
    func deleteAllPassport() async throws -> Int {
        try await send(.post, "/api/v1/me/passport/delete-all", body: DeleteBody(confirm: "DELETE"), as: DeleteAllResponse.self).deleted ?? 0
    }
    func sharePassportEntry(_ id: String) async throws -> ShareLinkResponse { try await send(.post, "/api/v1/me/passport/\(id)/share") }
    /// Public view of one shared entry (no member identity). 404 when revoked, expired or disabled.
    func sharedPassportEntry(token: String) async throws -> SharedPassportEntry {
        try await send(.get, "/api/v1/passport/shared/\(token)", as: SharedPassportResponse.self).entry
    }
    func revokePassportShare(_ id: String) async throws { try await sendIgnoringBody(.delete, "/api/v1/me/passport/\(id)/share") }

    // MARK: Shared plans (members only)
    func planDetail(_ id: String) async throws -> PlanDetailResponse { try await send(.get, "/api/v1/plans/\(id)") }
    func planChanges(_ id: String) async throws -> [PlanSourceChange] { try await send(.get, "/api/v1/plans/\(id)/changes", as: PlanChangesResponse.self).changes }
    func planRecoveryReceipts(_ id: String) async throws -> [PlanRecoveryReceipt] { try await send(.get, "/api/v1/plans/\(id)/recovery", as: PlanRecoveryReceiptsResponse.self).receipts }
    func markPlanChangesSeen(_ id: String, itemIds: [String]) async throws {
        _ = try await send(.post, "/api/v1/plans/\(id)/changes/seen", body: PlanChangesSeenBody(itemIds: itemIds), as: PlanChangesSeenResponse.self)
    }
    func addPlanNote(planId: String, note: String) async throws {
        _ = try await send(.post, "/api/v1/plans/\(planId)/items", body: PlanItemBody(kind: "note", refId: nil, note: note), as: CreatedResponse.self)
    }
    /// Adds an event or place to a plan. Returns the new item id from the 201 response.
    @discardableResult
    func addPlanItem(planId: String, kind: String, refId: String) async throws -> String? {
        try await send(.post, "/api/v1/plans/\(planId)/items", body: PlanItemBody(kind: kind, refId: refId, note: ""), as: CreatedResponse.self).id
    }
    func deletePlanItem(planId: String, itemId: String) async throws { try await sendIgnoringBody(.delete, "/api/v1/plans/\(planId)/items/\(itemId)") }
    func votePlanItem(planId: String, itemId: String, value: Int) async throws -> PlanVoteResponse {
        try await send(.put, "/api/v1/plans/\(planId)/items/\(itemId)/vote", body: PlanVoteBody(value: value))
    }
    func createPlanInvite(planId: String, expiresInHours: Int = 72, maxUses: Int = 10) async throws -> InviteCreated {
        try await send(.post, "/api/v1/plans/\(planId)/invites", body: PlanInviteBody(expiresInHours: expiresInHours, maxUses: maxUses))
    }
    func revokePlanInvite(planId: String, inviteId: String) async throws { try await sendIgnoringBody(.delete, "/api/v1/plans/\(planId)/invites/\(inviteId)") }
    func planInvitePreview(_ token: String) async throws -> InvitePreview { try await send(.get, "/api/v1/plan-invites/\(token)") }
    func joinPlan(token: String) async throws -> PlanJoinResponse { try await send(.post, "/api/v1/plan-invites/\(token)/join") }
    func updatePlanPrefs(planId: String, showProfile: Bool?, showAttendance: Bool?) async throws -> PlanMemberPrefs? {
        try await send(.patch, "/api/v1/plans/\(planId)/me", body: PlanPrefsBody(showProfile: showProfile, showAttendance: showAttendance), as: PlanMeResponse.self).me
    }
    func leavePlan(_ id: String) async throws { try await sendIgnoringBody(.post, "/api/v1/plans/\(id)/leave") }
    func planCalendar(_ id: String) async throws -> Data {
        let req = try makeRequest(.get, "/api/v1/plans/\(id)/calendar.ics")
        let (data, http) = try await rawData(req)
        try Self.check(http, data)
        return data
    }

    // MARK: Concierge workflows
    func conciergeTools() async throws -> [ToolInfo] { try await send(.get, "/api/v1/concierge/tools", as: ToolsResponse.self).tools }
    func startWorkflow(_ name: WorkflowName, input: [String: JSONValue], idempotencyKey: String) async throws -> WorkflowRunResponse {
        try await send(.post, "/api/v1/concierge/workflows/\(name.rawValue)",
                       body: WorkflowStartBody(input: input, locale: preferredLocale(), idempotencyKey: idempotencyKey))
    }
    func workflowRuns() async throws -> [WorkflowRun] { try await send(.get, "/api/v1/concierge/runs", as: WorkflowRunsResponse.self).runs }
    func workflowRun(_ id: String) async throws -> WorkflowRun { try await send(.get, "/api/v1/concierge/runs/\(id)", as: WorkflowRunResponse.self).run }
    func confirmWorkflow(_ id: String, steps: [Int]?, digest: String?) async throws -> WorkflowRunResponse {
        try await send(.post, "/api/v1/concierge/runs/\(id)/confirm", body: WorkflowConfirmBody(steps: steps, digest: digest))
    }
    func resumeWorkflow(_ id: String) async throws -> WorkflowRunResponse { try await send(.post, "/api/v1/concierge/runs/\(id)/resume") }
    func cancelWorkflow(_ id: String) async throws -> WorkflowCancelResponse { try await send(.post, "/api/v1/concierge/runs/\(id)/cancel") }
}

extension APIClient {
    func planAlerts(_ id: String, enabled: Bool) async throws {
        try await sendIgnoringBody(.put, "/api/v1/plans/\(id)/alerts", body: ["enabled": enabled])
    }

    func alternatives(_ plan: String, item: String) async throws -> [PlanAlternative] {
        struct Response: Decodable { let alternatives: [PlanAlternative] }
        return try await send(.get, "/api/v1/plans/\(plan)/items/\(item)/alternatives", as: Response.self).alternatives
    }

    func previewSwap(_ plan: String, item: String, event: String) async throws -> SwapPreview {
        try await send(.post, "/api/v1/plans/\(plan)/recovery",
                       body: PlanSwap(replacements: [.init(itemId: item, eventId: event)]))
    }

    func confirmSwap(_ preview: SwapPreview) async throws {
        try await sendIgnoringBody(.post, "/api/v1/plans/\(preview.proposal.planId)/recovery/\(preview.id)/confirm",
                                   body: preview.confirmation)
    }

    func quietPreferences() async throws -> QuietPreferences {
        struct Account: Decodable {
            struct Member: Decodable { let notificationPrefs: QuietPreferences }
            let user: Member
        }
        return try await send(.get, "/api/v1/me", as: Account.self).user.notificationPrefs
    }
}
