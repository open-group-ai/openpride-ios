import Foundation

/// What the Share Extension sends and understands. Compiled into both the app (so it is unit tested)
/// and the extension, which has no access to the app's API client, design system or strings.
enum ShareCapture {
    /// First public `https` link in the shared values (a URL, or text that contains one).
    static func link(from values: [String?]) -> String? {
        guard let candidate = candidate(from: values), LinkPolicy.captureRefusal(candidate) == nil else { return nil }
        return candidate
    }

    /// The extension needs the candidate only to display a precise local refusal.
    static func candidate(from values: [String?]) -> String? {
        for v in values {
            guard let v, let r = v.range(of: #"https://[^\s<>"']+"#, options: [.regularExpression, .caseInsensitive]) else { continue }
            var s = String(v[r])
            while let last = s.last, ").,;!?".contains(last) { s.removeLast() }
            if s.count > 8 && s.count <= 2048 { return s }
        }
        return nil
    }

    /// `POST /api/v1/me/inbox` as the signed-in member, with the same cookie, Origin and CSRF headers as the app.
    static func createRequest(link: String, environment: AppEnvironment, credentials: SessionCredentials) -> URLRequest? {
        inboxRequest(kind: "link", value: link, environment: environment, credentials: credentials)
    }

    static func inboxRequest(kind: String, value: String, environment: AppEnvironment, credentials: SessionCredentials) -> URLRequest? {
        guard let cookie = credentials.cookieValue, !cookie.isEmpty, !value.isEmpty else { return nil }
        if kind == "link" && LinkPolicy.captureRefusal(value) != nil { return nil }
        let photo = kind == "poster"
        var fields = ["value": value, "idempotencyKey": UUID().uuidString]
        if photo { fields["mime"] = "image/jpeg" } else { fields["kind"] = kind }
        guard let body = try? JSONSerialization.data(withJSONObject: fields) else { return nil }
        let path = photo ? "api/v1/me/inbox/poster" : "api/v1/me/inbox"
        var req = URLRequest(url: environment.baseURL.appendingPathComponent(path))
        req.httpMethod = "POST"
        req.httpBody = body
        req.httpShouldHandleCookies = false
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("\(credentials.cookieName)=\(cookie)", forHTTPHeaderField: "Cookie")
        req.setValue(environment.origin, forHTTPHeaderField: "Origin")
        if let csrf = credentials.csrf { req.setValue(csrf, forHTTPHeaderField: "X-CSRF-Token") }
        return req
    }

    struct Saved: Equatable, Sendable {
        /// `matched`, `draft` or `manual`.
        let state: String
        let title: String?
        let host: String
        /// ISO start of the verified event, or the draft's wall-clock start.
        let startsAt: String?
        /// IANA zone of the event (times are shown in it, like the app does).
        var timezone: String? = nil
        /// The same link was already saved; this is that capture.
        let resumed: Bool
    }

    enum Outcome: Equatable, Sendable {
        case saved(Saved)
        case signInNeeded
        case failed(code: String?)
    }

    static func outcome(status: Int, data: Data) -> Outcome {
        if status == 401 { return .signInNeeded }
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return .failed(code: nil) }
        if (200..<300).contains(status), let id = obj["id"] as? String, UUID(uuidString: id) != nil {
            return .saved(Saved(state: "inbox", title: nil, host: "", startsAt: nil, resumed: false))
        }
        guard (200..<300).contains(status), let c = obj["capture"] as? [String: Any], let state = c["state"] as? String else {
            let code = obj["error"] as? String
            // No session, or a CSRF token from an older session: opening the app refreshes both.
            return ["auth_required", "csrf"].contains(code ?? "") ? .signInNeeded : .failed(code: code)
        }
        let event = c["event"] as? [String: Any]
        let draft = c["draft"] as? [String: Any]
        let title = (event?["title"] as? String) ?? (draft?["title"] as? String)
        let starts = (event?["starts_at"] as? String) ?? (draft?["starts_at"] as? String)
        let tz = (event?["timezone"] as? String) ?? (draft?["timezone"] as? String)
        return .saved(Saved(state: state, title: title?.isEmpty == false ? title : nil, host: c["host"] as? String ?? "",
                            startsAt: starts, timezone: tz, resumed: obj["resumed"] as? Bool ?? false))
    }
}
