import Foundation
import Observation

/// State and server calls for "Save an event from a link". Holds private member data only for the
/// lifetime of the screen (sign-out clears the navigation stack that owns it).
@MainActor @Observable
final class CaptureModel {
    var input: String
    private(set) var check: CaptureCheck?
    private(set) var capture: Capture?
    private(set) var recent: [Capture] = []
    private(set) var plans: LoadState<[Plan]> = .idle
    private(set) var busy = false
    var error: APIError?
    /// Shown after a revision conflict refreshed the capture.
    var notice: String?
    /// One key per confirm attempt: created on the first tap, reused on every retry of that attempt,
    /// cleared once the server answered with a receipt or a new revision.
    private(set) var confirmKey: String?
    /// The resume reference failed (`expired` or not valid for this account).
    private(set) var resumeError: APIError?

    let surface = "ios"
    private let makeKey: () -> String

    init(input: String = "", makeKey: @escaping () -> String = APIClient.newIdempotencyKey) {
        self.input = input
        self.makeKey = makeKey
    }

    func nextAction(signedIn: Bool) -> CaptureNextAction {
        CaptureFlow.nextAction(check: check, capture: capture, signedIn: signedIn)
    }

    /// Guest-safe preview of the typed or shared link. Never saves anything.
    func runCheck(_ api: APIClient) async {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        busy = true; error = nil; notice = nil; check = nil
        defer { busy = false }
        do { check = try await api.checkCapture(url: raw) }
        catch is CancellationError {}
        catch { self.error = error.asAPIError }
    }

    /// Member: create the private capture for the previewed (cleaned) link.
    func createCapture(_ api: APIClient) async {
        guard let url = check?.url else { return }
        busy = true; error = nil; notice = nil
        defer { busy = false }
        do {
            let r = try await api.createCapture(url: url, surface: surface)
            setCapture(r.capture)
        }
        catch is CancellationError {}
        catch { self.error = error.asAPIError }
    }

    func open(id: String, _ api: APIClient) async {
        busy = true; error = nil
        defer { busy = false }
        do { setCapture(try await api.capture(id)) }
        catch is CancellationError {}
        catch { self.error = error.asAPIError }
    }

    func resume(token: String, _ api: APIClient) async {
        busy = true; error = nil; resumeError = nil
        defer { busy = false }
        do { setCapture(try await api.resumeCapture(token: token)) }
        catch is CancellationError {}
        catch { resumeError = error.asAPIError }
    }

    func loadRecent(_ api: APIClient) async {
        recent = (try? await api.captures()) ?? []
    }

    func loadPlans(_ api: APIClient) async {
        if plans.value == nil { plans = .loading }
        do { plans = .loaded(try await api.plans()) }
        catch is CancellationError {}
        catch { plans = .failed(error.asAPIError) }
    }

    /// Saves member edits. Returns true when the server accepted them.
    @discardableResult
    func save(_ patch: CapturePatch, _ api: APIClient) async -> Bool {
        guard let c = capture else { return false }
        busy = true; error = nil; notice = nil
        defer { busy = false }
        do {
            setCapture(try await api.updateCapture(id: c.id, patch))
            return true
        } catch CaptureConflict.stale(let fresh) {
            refreshAfterConflict(fresh)
        } catch is CancellationError {
        } catch { self.error = error.asAPIError }
        return false
    }

    /// Adds the reviewed revision to a plan. Network failures keep the key so a retry cannot save twice.
    func confirm(target: CapturePlanTarget, newPlanTitle: String, defaultTitle: String, _ api: APIClient) async {
        guard let c = capture, c.state != .confirmed else { return }
        let key = confirmKey ?? makeKey()
        confirmKey = key
        let body: CaptureConfirmBody
        switch target {
        case .existing(let id): body = CaptureConfirmBody(revision: c.revision, idempotencyKey: key, planId: id, newPlanTitle: nil)
        case .new:
            let title = newPlanTitle.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
                ?? CaptureFlow.value(of: "title", in: c.fields) ?? c.event?.title ?? defaultTitle
            body = CaptureConfirmBody(revision: c.revision, idempotencyKey: key, planId: nil, newPlanTitle: String(title.prefix(120)))
        }
        busy = true; error = nil; notice = nil
        defer { busy = false }
        do {
            let r = try await api.confirmCapture(id: c.id, body)
            capture = c.confirmed(r.receipt)
            confirmKey = nil
        } catch CaptureConflict.alreadyConfirmed(let receipt) {
            capture = c.confirmed(receipt)
            confirmKey = nil
        } catch CaptureConflict.stale(let fresh) {
            refreshAfterConflict(fresh)
        } catch is CancellationError {
        } catch { self.error = error.asAPIError }
    }

    /// The plan choice changed: that is a new confirm attempt with its own key.
    func targetChanged() { confirmKey = nil }

    func discard(_ api: APIClient) async -> Bool {
        guard let c = capture else { return false }
        busy = true; error = nil
        defer { busy = false }
        do {
            try await api.discardCapture(id: c.id)
            reset()
            return true
        } catch is CancellationError {
        } catch { self.error = error.asAPIError }
        return false
    }

    func reset() {
        capture = nil; check = nil; input = ""; error = nil; notice = nil; confirmKey = nil; resumeError = nil
    }

    private func setCapture(_ c: Capture) {
        var c = c
        // PATCH and conflict responses omit the event facts; keep the ones already shown.
        if c.event == nil, let prev = capture, prev.id == c.id { c.event = prev.event }
        if capture?.revision != c.revision || capture?.id != c.id { confirmKey = nil }
        capture = c
    }

    private func refreshAfterConflict(_ fresh: Capture) {
        setCapture(fresh)
        confirmKey = nil
        notice = L("capture.staleReloaded")
    }
}
