import Foundation

/// A second synthetic account, driven from the test process over the dev API (not through the app), that owns a
/// labelled organisation and invites the app's synthetic account to its team. It exists so the Team invitations
/// UI is audited with real data; `cleanUp()` revokes the invitation and deletes the account.
///
/// Dev only: the base URL is fixed to the dev API, and the password is generated at runtime and never stored.
/// The API offers no organisation delete route (organize.ts has none), so teardown cannot remove the organisation:
/// deleting the account only detaches it (`created_by` is cleared). The labelled organisations
/// ("QA iOS UI org (delete me)", slug `qa-ios-ui-org-delete-me-*`) are removed server-side by an operator.
final class DevTeamInviter {
    static let base = URL(string: "https://dev.openpride.run")!
    static let displayName = "QA iOS UI inviter (synthetic, delete me)"
    static let orgName = "QA iOS UI org (delete me)"

    let email: String
    private let password: String
    private let session: URLSession
    private var csrf = ""
    private(set) var signedUp = false
    private(set) var deleted = false
    private(set) var orgId: String?

    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    init(stamp: Int) {
        email = "qa-ios-ui-inviter-\(stamp)@openpride.invalid"
        let letters = Array("abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        var rng = SystemRandomNumberGenerator()
        password = String((0..<24).map { _ in letters.randomElement(using: &rng)! }) + "-Qa9!"
        // Ephemeral: the session cookie lives in this object's own in-memory cookie store only.
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .always
        config.timeoutIntervalForRequest = 30
        session = URLSession(configuration: config)
    }

    /// Signs up, creates the labelled organisation and invites `inviteeEmail` as an editor.
    func signUpAndInvite(_ inviteeEmail: String) throws {
        let signup = try call("POST", "/api/v1/auth/signup",
                              ["email": email, "password": password, "displayName": Self.displayName, "acceptTerms": true])
        guard signup.status == 200 else { throw Failure(description: "inviter sign-up returned \(signup.status) \(signup.text)") }
        signedUp = true
        let org = try call("POST", "/api/v1/orgs", ["name": Self.orgName, "kind": "community",
                                                     "description": "Synthetic organisation for the iOS accessibility UI test. Delete me."])
        guard org.status == 200, let id = org.json?["id"] as? String else { throw Failure(description: "org create returned \(org.status) \(org.text)") }
        orgId = id
        let invite = try call("POST", "/api/v1/orgs/\(id)/members", ["email": inviteeEmail, "role": "editor"])
        guard invite.status == 200 else { throw Failure(description: "invite returned \(invite.status) \(invite.text)") }
    }

    /// Revokes any invitation still open, then deletes the inviter account. Safe to call more than once.
    func cleanUp() -> [String] {
        var problems: [String] = []
        guard signedUp, !deleted else { return problems }
        if let orgId, let open = try? call("GET", "/api/v1/orgs/\(orgId)/invites", nil),
           let invites = open.json?["invites"] as? [[String: Any]] {
            for case let id as String in invites.map({ $0["id"] }) {
                if let r = try? call("DELETE", "/api/v1/orgs/\(orgId)/invites/\(id)", nil), r.status != 200 {
                    problems.append("revoking invite \(id) returned \(r.status)")
                }
            }
        }
        do {
            let r = try call("POST", "/api/v1/me/delete", ["confirm": "DELETE"])
            if r.status == 200 { deleted = true } else { problems.append("deleting \(email) returned \(r.status) \(r.text)") }
        } catch {
            problems.append("deleting \(email) failed: \(error)")
        }
        return problems
    }

    // MARK: HTTP

    /// Written once by the URLSession callback before the semaphore is signalled, read after the wait.
    private final class ResultBox: @unchecked Sendable {
        var result: Result<Response, Error> = .failure(Failure(description: "no response"))
    }

    private struct Response {
        let status: Int
        let text: String
        var json: [String: Any]? { (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] }
    }

    /// One synchronous request (the UI test runs on the main thread; URLSession calls back on its own queue).
    /// Mutations carry the dev Origin and the CSRF token from the last response that returned one.
    private func call(_ method: String, _ path: String, _ body: [String: Any]?) throws -> Response {
        var req = URLRequest(url: Self.base.appendingPathComponent(path))
        precondition(req.url?.host == "dev.openpride.run", "DevTeamInviter must only talk to the dev API")
        req.httpMethod = method
        req.setValue("https://dev.openpride.run", forHTTPHeaderField: "Origin")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if method != "GET" { req.setValue(csrf, forHTTPHeaderField: "x-csrf-token") }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let done = DispatchSemaphore(value: 0)
        let box = ResultBox()
        session.dataTask(with: req) { data, response, error in
            if let error { box.result = .failure(error) } else {
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                box.result = .success(Response(status: status, text: String(decoding: data ?? Data(), as: UTF8.self)))
            }
            done.signal()
        }.resume()
        guard done.wait(timeout: .now() + 45) == .success else { throw Failure(description: "\(method) \(path) timed out") }
        let r = try box.result.get()
        if let token = r.json?["csrf"] as? String, !token.isEmpty { csrf = token }
        return r
    }
}
