import Foundation

// Public-link policy v2 (OP-EVO-2026-12-09-03 §2.1): Swift port of `packages/shared/src/linkPolicy.ts` in the
// OpenPride web repo. Same rules, same class/reason strings, same vectors (`Tests/Fixtures/linkPolicy.vectors.json`,
// a verbatim copy). Compiled into the app and the Share Extension; Foundation only.
//
// OpenPride links to the public page about an event. It never accepts, fetches, stores or shares the link that opens
// a private room (a Meet/Zoom/Teams join link, an invitation, a passcode). Classification is purely lexical: no
// request is ever made, and ambiguous conference URLs are refused rather than guessed.
//
// Porting notes (to keep the result identical to the JS reference):
// - `LinkPolicyURL` reproduces the parts of WHATWG `new URL()` the policy reads (scheme, userinfo, hostname, port,
//   pathname with dot segments resolved, search, hash, searchParams). Foundation's `URL` parses differently.
// - JS `\w`, `\d`, `\b`, `\s` and `$` are spelled out for ICU (`NSRegularExpression`), whose versions are Unicode-aware
//   or also match before a final newline. Known remaining gaps: non-ASCII hosts are NFKC-mapped and lowercased
//   rather than punycoded (suffix matching is unaffected), and ICU case-insensitive matching of literal words can
//   also fold U+017F/U+212A, which JS does not.

enum LinkClass: String, Equatable, Sendable {
    /// An ordinary public page (organizer site, listing, ticketing page).
    case publicListing = "public_listing"
    /// A conference provider's public registration page (e.g. a Zoom webinar registration form).
    case publicRegistration = "public_registration"
    /// Opens a private room or carries a credential: refused everywhere.
    case privateAccess = "private_access"
    /// A conference or shortener URL we cannot prove is public: refused with a local correction.
    case ambiguous = "ambiguous"
    case invalid = "invalid"
}

enum LinkReason: String, Equatable, Sendable {
    case meetingLink = "meeting_link"
    case meetingPasscode = "meeting_passcode"
    case credential = "credential"
    case userinfo = "userinfo"
    case alternatePort = "alternate_port"
    case shortener = "shortener"
    case conferenceHost = "conference_host"
    case nestedMeetingLink = "nested_meeting_link"
    case notHttps = "not_https"
    case invalidURL = "invalid_url"
    case nonPublicHost = "non_public_host"
}

struct LinkVerdict: Equatable, Sendable {
    let linkClass: LinkClass
    let reason: LinkReason?

    init(_ linkClass: LinkClass, _ reason: LinkReason?) {
        self.linkClass = linkClass
        self.reason = reason
    }
}

enum LinkPolicy {
    static let version = 2
    /// Stable user-facing hint returned with every refusal (the API sends the same text).
    static let meetingLinkHint = "Use the public event page"

    // MARK: Public API

    /// Classify one URL string. Lexical only: nothing is fetched.
    static func classifyLink(_ input: String?, depth: Int = 0) -> LinkVerdict {
        guard let input = input else { return LinkVerdict(.invalid, .invalidURL) }
        let raw = lpTrim(input)
        if raw.isEmpty || raw.utf16.count > 2048 || raw.unicodeScalars.contains(where: lpIsJSSpace) {
            return LinkVerdict(.invalid, .invalidURL)
        }
        guard let u = LinkPolicyURL.parse(raw) else { return LinkVerdict(.invalid, .invalidURL) }
        // App schemes that open a room directly (zoommtg:, msteams:, …) are private access links.
        if appSchemes.contains(u.scheme) { return LinkVerdict(.privateAccess, .meetingLink) }
        if u.scheme != "https" && u.scheme != "http" { return LinkVerdict(.invalid, .invalidURL) }
        if !u.username.isEmpty || !u.password.isEmpty { return LinkVerdict(.privateAccess, .userinfo) }
        var host = u.hostname
        if host.hasSuffix(".") { host.removeLast() }
        host = host.lowercased()
        let reserved = ["localhost", "localdomain", "local", "internal", "intranet", "lan",
                        "home", "corp", "test", "invalid", "example", "onion", "arpa",
                        "dev.openpride.run", "staging.openpride.run", "qa.openpride.run"]
        let labels = host.components(separatedBy: ".")
        let last = labels.last ?? ""
        if labels.count < 2 || host.contains(":") || host.hasPrefix("localhost.") ||
            labels.contains(where: { $0.isEmpty || $0.count > 63 }) ||
            last.allSatisfy({ $0.isNumber }) || (last.hasPrefix("0x") && last.dropFirst(2).allSatisfy({ $0.isHexDigit })) ||
            reserved.contains(where: { onHost(host, $0) }) {
            return LinkVerdict(.invalid, .nonPublicHost)
        }
        let path = lpDecodeDeep(u.pathname)
        let hashBody = lpString(u.hash.unicodeScalars.dropFirst())
        let provider = providerFor(host)
        if let p = provider, p.register?.lpTest(path) != true {
            if p.join.lpTest(path) || p.join.lpTest(lpDecodeDeep(u.pathname + hashBody)) {
                return LinkVerdict(.privateAccess, .meetingLink)
            }
        }
        if hasSecret(u) { return LinkVerdict(.privateAccess, .credential) }
        let onConferenceHost = provider != nil || conferenceRoots.contains(where: { onHost(host, $0) })
        if !u.port.isEmpty {
            return LinkVerdict(.privateAccess, .alternatePort)
        }
        // Nested links (redirect wrappers such as ?url= / ?q= / ?u=, encoded paths): classify what they point to.
        if depth < 2 {
            var candidates: [String] = u.searchParams.map { $0.value }
            if !u.hash.isEmpty { candidates.append(hashBody) }
            let decodedPath = lpDecodeDeep(u.pathname + u.search + u.hash)
            candidates.append(contentsOf: Rx.nestedURL.lpGroup1(decodedPath))
            for c in candidates {
                let d = lpDecodeDeep(c)
                if Rx.nestedScheme.lpTest(d) {
                    let v = classifyLink(d, depth: depth + 1)
                    if v.linkClass == .invalid { return v }
                    if v.linkClass == .privateAccess || v.linkClass == .ambiguous { return LinkVerdict(v.linkClass, .nestedMeetingLink) }
                }
                if Rx.passcodeText.lpTest(d) && Rx.meetingWord.lpTest(d) { return LinkVerdict(.privateAccess, .meetingPasscode) }
            }
        }
        if u.scheme == "https", provider?.register?.lpTest(path) == true { return LinkVerdict(.publicRegistration, nil) }
        if shorteners.contains(where: { onHost(host, $0) }) { return LinkVerdict(.ambiguous, .shortener) }
        if onConferenceHost {
            // A provider's marketing root is harmless but never an event page; anything else on a conference host is unproven.
            return LinkVerdict(.ambiguous, .conferenceHost)
        }
        if u.scheme != "https" { return LinkVerdict(.invalid, .notHttps) }
        return LinkVerdict(.publicListing, nil)
    }

    /// True when a URL may be used as a public listing or public registration action.
    static func isPublicLink(_ url: String?) -> Bool {
        let c = classifyLink(url).linkClass
        return c == .publicListing || c == .publicRegistration
    }

    /// Scan free text (a pasted invitation, a title, a location) for private-access material.
    /// Returns the reason, never the offending value, so callers can hold the record without echoing it.
    static func findPrivateAccess(_ text: String?) -> LinkReason? {
        guard let text = text, !text.isEmpty else { return nil }
        let ns = text as NSString
        let s = ns.length > 20_000 ? ns.substring(to: 20_000) : text
        for m in Rx.textURL.lpGroup1(s) {
            let v = classifyLink(lpTrimPunct(m))
            if v.linkClass == .privateAccess || v.linkClass == .ambiguous { return v.reason ?? .meetingLink }
        }
        // Bare provider room paths without a scheme ("meet.google.com/abc-defg-hij", "zoom.us/j/123").
        for m in Rx.bareRoom.lpGroup1(s) {
            let v = classifyLink("https://" + lpTrimPunct(m))
            if v.linkClass == .privateAccess || v.linkClass == .ambiguous { return .meetingLink }
        }
        if Rx.passcodeText.lpTest(s) { return .meetingPasscode }
        if Rx.meetingIdText.lpTest(s) { return .meetingPasscode }
        return nil
    }

    /// Local refusal for a link about to be captured (app and Share Extension), as an API-style error code, or nil
    /// when it may be sent. Mirrors the web capture page: room links, passcodes and unprovable conference or shortener
    /// links are `meeting_link`; credentials or userinfo in the URL are `private_url`. A refused link is never sent.
    static func captureRefusal(_ input: String) -> String? {
        let v = lpTrim(input)
        guard !v.isEmpty else { return nil }
        if v.unicodeScalars.contains(where: lpIsJSSpace) {
            guard let reason = findPrivateAccess(v) else { return "invalid_url" }
            return reason == .credential || reason == .userinfo ? "private_url" : "meeting_link"
        }
        let c = classifyLink(v)
        switch c.linkClass {
        case .ambiguous: return "meeting_link"
        case .privateAccess: return c.reason == .credential || c.reason == .userinfo ? "private_url" : "meeting_link"
        case .publicListing, .publicRegistration: return nil
        case .invalid: return c.reason == .nonPublicHost ? "private_url" : "invalid_url"
        }
    }

    // MARK: Rules

    private static let appSchemes: Set<String> = ["zoommtg", "zoomus", "msteams", "webex", "ciscowebex", "facetime", "skype", "discord", "bjn"]

    /// Host suffixes (matched on label boundaries) and the paths that open a room or a public registration form.
    private struct Provider: @unchecked Sendable {
        let hosts: [String]
        let join: NSRegularExpression
        let register: NSRegularExpression?
        init(_ hosts: [String], join: NSRegularExpression, register: NSRegularExpression? = nil) {
            self.hosts = hosts
            self.join = join
            self.register = register
        }
    }

    private static let providers: [Provider] = {
        let wd = Rx.wd
        return [
            Provider(["meet.google.com"], join: Rx.make(#"^/(?!\z)"#, ci: false)),
            Provider(["zoom.us", "zoom.com", "zoomgov.com", "zoom.com.cn"],
                     join: Rx.make(#"^/(j|w|s|wc|my|join|launch|meeting/(?!register)|webinar/(?!register))"#),
                     register: Rx.make(#"^/(meeting|webinar)/register/\#(wd)+/?\z"#)),
            Provider(["teams.microsoft.com", "teams.live.com", "teams.microsoft.us", "gov.teams.microsoft.us"],
                     join: Rx.make(#"^/(l/meetup-join|meet|_#?/l/meetup-join|v2/\?meetingjoin|dl/launcher)"#)),
            Provider(["webex.com", "webex.com.cn"],
                     join: Rx.make(#"^/(meet|join|wbxmjs|webappng/sites/[^/]+/meeting|[^/]+/j\.php|[^/]+/k2/j\.php)"#),
                     register: Rx.make(#"^/[^/]+/(onstage/)?g\.php\z|^/weblink/register/"#)),
            Provider(["meet.jit.si", "8x8.vc"], join: Rx.make(#"^/(?!\z)"#, ci: false)),
            Provider(["whereby.com"], join: Rx.make(#"^/(?!\z|information|pricing|blog|user|login)\#(wd)+"#)),
            Provider(["gotomeeting.com", "gotomeet.me", "goto.com", "gotowebinar.com"],
                     join: Rx.make(#"^/(join|meet|\#(wd)+\z)"#),
                     register: Rx.make(#"^/register/[0-9]+"#)),
            Provider(["bluejeans.com"], join: Rx.make(#"^/(?!\z)[0-9]|^/(m|s)/"#)),
            Provider(["chime.aws"], join: Rx.make(#"^/[0-9]"#, ci: false)),
            Provider(["join.skype.com"], join: Rx.make(#"^/(?!\z)"#, ci: false)),
            Provider(["discord.gg"], join: Rx.make(#"^/(?!\z)"#, ci: false)),
            Provider(["discord.com", "discordapp.com"], join: Rx.make(#"^/invite/"#)),
            Provider(["meet.lync.com"], join: Rx.make(#"^/(?!\z)"#, ci: false)),
            Provider(["facetime.apple.com"], join: Rx.make(#"^/join"#)),
            Provider(["signal.group"], join: Rx.make(#"^/(?!\z)"#, ci: false)),
            Provider(["chat.whatsapp.com", "call.whatsapp.com"], join: Rx.make(#"^/(?!\z)"#, ci: false)),
            Provider(["t.me", "telegram.me"], join: Rx.make(#"^/(\+|joinchat)"#)),
            Provider(["livestorm.co"], join: Rx.make(#"^/p/[^/]+/live"#), register: Rx.make(#"^/p/[^/]+/?(form)?\z"#)),
            Provider(["hopin.com", "app.hopin.com"], join: Rx.make(#"^/events/[^/]+/(reception|stage|sessions|expo)"#)),
            Provider(["meeting.zoho.com", "meeting.zoho.eu", "meeting.zoho.in"], join: Rx.make(#"^/(?!\z)"#, ci: false)),
        ]
    }()

    /// URL shorteners hide the destination; we never resolve them, so they are refused.
    private static let shorteners = ["bit.ly", "bitly.com", "tinyurl.com", "t.co", "goo.gl", "ow.ly", "buff.ly", "rebrand.ly", "is.gd", "v.gd",
                                     "cutt.ly", "shorturl.at", "tiny.cc", "lnkd.in", "aka.ms", "s.id", "rb.gy", "bl.ink", "short.io", "shorte.st",
                                     "trib.al", "dlvr.it", "fb.me", "g.co", "zoom.link", "msteams.link"]
    /// Hosts whose paths are all ambiguous conference surfaces unless listed above as register/join.
    private static let conferenceRoots = ["zoom.us", "zoom.com", "zoomgov.com", "teams.microsoft.com", "teams.live.com", "webex.com",
                                          "gotomeeting.com", "goto.com", "bluejeans.com", "whereby.com", "chime.aws"]

    private static func onHost(_ host: String, _ suffix: String) -> Bool { host == suffix || host.hasSuffix("." + suffix) }
    private static func providerFor(_ host: String) -> Provider? {
        providers.first(where: { p in p.hosts.contains(where: { onHost(host, $0) }) })
    }

    private static func hasSecret(_ u: LinkPolicyURL) -> Bool {
        for p in u.searchParams where Rx.secretParam.lpTest(p.name) { return true }
        if !u.hash.isEmpty {
            let frag = lpString(u.hash.unicodeScalars.dropFirst())
            for part in lpSplit(frag, { $0 == "&" || $0 == ";" || $0 == "?" || $0 == "#" }) {
                let key = lpSplit(part, { $0 == "=" })[0]
                if part.unicodeScalars.contains("=") && Rx.secretParam.lpTest(key) { return true }
            }
        }
        return false
    }
}

// MARK: - Regular expressions (JS semantics spelled out for ICU)

private enum Rx {
    /// JS `\w` inside `[...]`-free positions: ASCII only and never case-folded.
    static let w = "(?-i:[A-Za-z0-9_])"
    /// JS `[\w-]`.
    static let wd = "(?-i:[A-Za-z0-9_-])"
    /// JS `\b` (ASCII word boundary).
    static let b = "(?:(?<=\(w))(?!\(w))|(?<!\(w))(?=\(w)))"
    /// JS `\s` members, for use inside a character class.
    static let s = #"\t\n\u000B\f\r    -     　﻿"#

    static func make(_ pattern: String, ci: Bool = true) -> NSRegularExpression {
        // Static patterns: a failure here is a programming error caught by LinkPolicyTests.
        try! NSRegularExpression(pattern: pattern, options: ci ? [.caseInsensitive] : [])
    }

    static let secretParam = make(#"^(token|access_token|id_token|refresh_token|auth|authorization|key|api_key|apikey|password|passwd|pwd|pass|passcode|secret|client_secret|sig|signature|x-amz-signature|x-amz-credential|x-goog-signature|session|sessionid|session_id|sid|jwt|code|otp|magic|invite|invite_token|invitecode|login_token|reset_token|tk|uname)\z"#)

    /// Markers of a pasted invitation or an embedded passcode in free text (titles, descriptions, locations).
    static let passcodeText = make(#"\#(b)(pass ?code|passwor[dt]|pwd|meeting ?id|webinar ?id|access ?code|join ?code|dial[- ]?in|PIN|c[oó]digo de (acesso|acceso|reuni[aã]o|reuni[oó]n)|senha|contrase[ñn]a|id d[ae] reuni[aãoó]n?|kenncode|kennwort|mot de passe|code secret)([\#(s)]*[:#=][\#(s)]*\#(wd){3,}|[\#(s)]+[0-9]{4,})"#)
    static let meetingIdText = make(#"\#(b)(zoom|meet|teams|webex)\#(b)[^.\n]{0,40}\#(b)[0-9]{3}[ -]?[0-9]{3,4}[ -]?[0-9]{3,5}\#(b)"#)
    static let meetingWord = make(#"\#(b)(zoom|meet|teams|webex|reuni|meeting)"#)

    static let nestedScheme = make(#"^(https?|zoommtg|msteams):"#)
    static let nestedURL = make(#"(https?://[^\#(s)"'<>]+|(?:zoommtg|msteams):[^\#(s)"'<>]+)"#)
    static let textURL = make(#"((?:https?|zoommtg|zoomus|msteams|webex|facetime|discord)://?[^\#(s)"'<>)\]]+)"#)
    static let bareRoom = make(#"(?:^|[\#(s)(<"'])((?:(?-i:[a-zA-Z0-9-])+\.)*(?:meet\.google\.com|zoom\.us|zoom\.com|teams\.microsoft\.com|teams\.live\.com|webex\.com|meet\.jit\.si|whereby\.com|discord\.gg)/[^\#(s)"'<>)\]]+)"#)
}

private extension NSRegularExpression {
    func lpTest(_ s: String) -> Bool {
        firstMatch(in: s, options: [], range: NSRange(location: 0, length: s.utf16.count)) != nil
    }

    /// Capture group 1 of every match (JS `matchAll(...)` → `m[1]`).
    func lpGroup1(_ s: String) -> [String] {
        let ns = s as NSString
        return matches(in: s, options: [], range: NSRange(location: 0, length: ns.length)).compactMap { m in
            let r = m.range(at: 1)
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
    }
}

// MARK: - String helpers (JS semantics)

/// JS `\s` / `String.prototype.trim` whitespace.
private func lpIsJSSpace(_ u: Unicode.Scalar) -> Bool {
    switch u.value {
    case 0x09...0x0D, 0x20, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF: return true
    default: return false
    }
}

private func lpString<S: Sequence>(_ scalars: S) -> String where S.Element == Unicode.Scalar {
    var v = String.UnicodeScalarView()
    v.append(contentsOf: scalars)
    return String(v)
}

private func lpTrim(_ s: String) -> String {
    let c = Array(s.unicodeScalars)
    var a = 0, z = c.count
    while a < z && lpIsJSSpace(c[a]) { a += 1 }
    while z > a && lpIsJSSpace(c[z - 1]) { z -= 1 }
    return lpString(c[a..<z])
}

/// Split on every separator scalar, keeping empty parts (JS `split`).
private func lpSplit(_ s: String, _ isSeparator: (Unicode.Scalar) -> Bool) -> [String] {
    var out: [String] = []
    var cur = String.UnicodeScalarView()
    for u in s.unicodeScalars {
        if isSeparator(u) {
            out.append(String(cur))
            cur = String.UnicodeScalarView()
        } else {
            cur.append(u)
        }
    }
    out.append(String(cur))
    return out
}

/// Drop trailing sentence punctuation.
private func lpTrimPunct(_ s: String) -> String {
    var c = Array(s.unicodeScalars)
    while let last = c.last, ".,;:!?".unicodeScalars.contains(last) { c.removeLast() }
    return lpString(c)
}

/// Up to three rounds of strict `decodeURIComponent`, stopping at the first failure or fixed point.
private func lpDecodeDeep(_ s: String) -> String {
    var cur = s
    for _ in 0..<3 {
        guard let next = cur.removingPercentEncoding else { break }
        if next.unicodeScalars.elementsEqual(cur.unicodeScalars) { break }
        cur = next
    }
    return cur
}

private func lpHex(_ b: UInt8) -> UInt8? {
    switch b {
    case 0x30...0x39: return b - 0x30
    case 0x41...0x46: return b - 0x41 + 10
    case 0x61...0x66: return b - 0x61 + 10
    default: return nil
    }
}

/// WHATWG percent-decode (lenient: invalid sequences stay as they are), then UTF-8 decode with replacement.
private func lpPercentDecode(_ s: String, plusAsSpace: Bool = false) -> String {
    let bytes = Array(s.utf8)
    var out: [UInt8] = []
    out.reserveCapacity(bytes.count)
    var i = 0
    while i < bytes.count {
        let b = bytes[i]
        if b == 0x25, i + 2 < bytes.count, let hi = lpHex(bytes[i + 1]), let lo = lpHex(bytes[i + 2]) {
            out.append((hi << 4) | lo)
            i += 3
        } else {
            out.append(plusAsSpace && b == 0x2B ? 0x20 : b)
            i += 1
        }
    }
    return String(decoding: out, as: UTF8.self)
}

// MARK: - WHATWG URL subset

/// The parts of a WHATWG `URL` that the link policy reads. Only `http`/`https` are parsed in full; other schemes
/// are validated loosely and expose their scheme only (the policy decides on the scheme alone for them).
struct LinkPolicyURL {
    /// Lowercased, without the trailing `:`.
    var scheme = ""
    var username = ""
    var password = ""
    var hostname = ""
    /// Empty when absent or the scheme's default port.
    var port = ""
    var pathname = ""
    /// `""` or `?query`.
    var search = ""
    /// `""` or `#fragment`.
    var hash = ""

    /// `application/x-www-form-urlencoded` pairs of `search`, in order.
    var searchParams: [(name: String, value: String)] {
        let query = lpString(search.unicodeScalars.dropFirst())
        var out: [(name: String, value: String)] = []
        for pair in lpSplit(query, { $0 == "&" }) where !pair.isEmpty {
            let scalars = Array(pair.unicodeScalars)
            if let eq = scalars.firstIndex(of: "=") {
                out.append((name: lpPercentDecode(lpString(scalars[..<eq]), plusAsSpace: true),
                            value: lpPercentDecode(lpString(scalars[(eq + 1)...]), plusAsSpace: true)))
            } else {
                out.append((name: lpPercentDecode(pair, plusAsSpace: true), value: ""))
            }
        }
        return out
    }

    private static let slash: Unicode.Scalar = "/"
    private static let backslash: Unicode.Scalar = "\\"
    private static let specialDelimiters: Set<Unicode.Scalar> = ["/", "\\", "?", "#"]
    private static let opaqueDelimiters: Set<Unicode.Scalar> = ["/", "?", "#"]
    /// WHATWG forbidden host code points (opaque hosts).
    private static let forbiddenHost: Set<Unicode.Scalar> = ["\u{0}", "\t", "\n", "\r", " ", "#", "/", ":", "<", ">", "?", "@", "[", "\\", "]", "^", "|"]

    private static func isForbiddenDomain(_ u: Unicode.Scalar) -> Bool {
        u.value <= 0x1F || u.value == 0x7F || u == "%" || forbiddenHost.contains(u)
    }

    private static func isASCIIAlpha(_ u: Unicode.Scalar) -> Bool {
        (u.value >= 0x41 && u.value <= 0x5A) || (u.value >= 0x61 && u.value <= 0x7A)
    }

    private static func isASCIIDigit(_ u: Unicode.Scalar) -> Bool { u.value >= 0x30 && u.value <= 0x39 }

    /// nil when the URL would make `new URL()` throw.
    static func parse(_ input: String) -> LinkPolicyURL? {
        let c = Array(input.unicodeScalars)
        guard let first = c.first, isASCIIAlpha(first) else { return nil }
        var i = 1
        while i < c.count && c[i] != ":" {
            let u = c[i]
            guard isASCIIAlpha(u) || isASCIIDigit(u) || u == "+" || u == "-" || u == "." else { return nil }
            i += 1
        }
        guard i < c.count else { return nil }
        var url = LinkPolicyURL()
        url.scheme = lpString(c[0..<i]).lowercased()
        let rest = Array(c[(i + 1)...])
        if url.scheme == "http" || url.scheme == "https" {
            return parseSpecial(rest, into: url)
        }
        return validateOpaque(rest) ? url : nil
    }

    private static func parseSpecial(_ rest: [Unicode.Scalar], into start: LinkPolicyURL) -> LinkPolicyURL? {
        var url = start
        // Special schemes ignore any number of slashes (or backslashes) before the authority.
        var j = 0
        while j < rest.count && (rest[j] == slash || rest[j] == backslash) { j += 1 }
        var k = j
        while k < rest.count && !specialDelimiters.contains(rest[k]) { k += 1 }
        var authority = Array(rest[j..<k])
        let tail = Array(rest[k...])

        if let at = authority.lastIndex(of: "@") {
            let info = Array(authority[..<at])
            if let colon = info.firstIndex(of: ":") {
                url.username = lpString(info[..<colon])
                url.password = lpString(info[(colon + 1)...])
            } else {
                url.username = lpString(info)
            }
            authority = Array(authority[(at + 1)...])
        }

        guard let hostPort = splitHostPort(authority) else { return nil }
        let hostScalars = hostPort.0, portScalars = hostPort.1
        guard !hostScalars.isEmpty else { return nil }
        let hostRaw = lpString(hostScalars)
        if hostRaw.hasPrefix("[") {
            url.hostname = hostRaw.lowercased()
        } else {
            // Percent-decode, then an approximation of UTS #46 mapping (NFKC, lowercase, ideographic dots).
            var domain = lpPercentDecode(hostRaw).precomposedStringWithCompatibilityMapping.lowercased()
            domain = lpString(domain.unicodeScalars.map { u -> Unicode.Scalar in
                (u.value == 0x3002 || u.value == 0xFF0E || u.value == 0xFF61) ? "." : u
            })
            guard !domain.isEmpty, !domain.unicodeScalars.contains(where: isForbiddenDomain) else { return nil }
            url.hostname = domain
        }
        if let p = portScalars, !p.isEmpty {
            guard let n = parsePort(p) else { return nil }
            let isDefault = (url.scheme == "https" && n == 443) || (url.scheme == "http" && n == 80)
            url.port = isDefault ? "" : String(n)
        }

        var pathEnd = 0
        while pathEnd < tail.count && tail[pathEnd] != "?" && tail[pathEnd] != "#" { pathEnd += 1 }
        let pathScalars = tail[..<pathEnd].map { $0 == backslash ? slash : $0 }
        url.pathname = normalizePath(lpString(pathScalars))

        var query = Array(tail[pathEnd...])
        var fragment: [Unicode.Scalar] = []
        if let h = query.firstIndex(of: "#") {
            fragment = Array(query[(h + 1)...])
            query = Array(query[..<h])
        }
        if query.first == "?" && query.count > 1 { url.search = "?" + lpString(query.dropFirst()) }
        if !fragment.isEmpty { url.hash = "#" + lpString(fragment) }
        return url
    }

    /// Non-special schemes (`zoommtg://…`, `msteams:/…`): only the checks that make `new URL()` throw.
    private static func validateOpaque(_ rest: [Unicode.Scalar]) -> Bool {
        guard rest.count >= 2 && rest[0] == slash && rest[1] == slash else { return true }
        var k = 2
        while k < rest.count && !opaqueDelimiters.contains(rest[k]) { k += 1 }
        var authority = Array(rest[2..<k])
        var hadUserinfo = false
        if let at = authority.lastIndex(of: "@") {
            hadUserinfo = true
            authority = Array(authority[(at + 1)...])
        }
        guard let hostPort = splitHostPort(authority) else { return false }
        let host = hostPort.0, port = hostPort.1
        if let p = port, !p.isEmpty, parsePort(p) == nil { return false }
        if host.isEmpty { return !hadUserinfo && port == nil }
        if host.first == "[" { return true }
        return !host.contains(where: { forbiddenHost.contains($0) })
    }

    /// `host[:port]`, with an IPv6 literal in brackets. nil when malformed.
    private static func splitHostPort(_ a: [Unicode.Scalar]) -> ([Unicode.Scalar], [Unicode.Scalar]?)? {
        if a.first == "[" {
            guard let close = a.firstIndex(of: "]") else { return nil }
            let host = Array(a[...close])
            let after = Array(a[(close + 1)...])
            if after.isEmpty { return (host, nil) }
            guard after[0] == ":" else { return nil }
            return (host, Array(after.dropFirst()))
        }
        if let colon = a.firstIndex(of: ":") {
            return (Array(a[..<colon]), Array(a[(colon + 1)...]))
        }
        return (a, nil)
    }

    /// Digits only, at most 65535.
    private static func parsePort(_ p: [Unicode.Scalar]) -> Int? {
        guard p.allSatisfy(isASCIIDigit) else { return nil }
        var n = 0
        for u in p {
            n = n * 10 + Int(u.value - 0x30)
            if n > 65535 { return nil }
        }
        return n
    }

    /// Resolve `.` and `..` segments (including `%2e` spellings) like the WHATWG path state.
    private static func normalizePath(_ p: String) -> String {
        let segments = Array(lpSplit(p, { $0 == "/" }).dropFirst())
        var out: [String] = []
        for (idx, seg) in segments.enumerated() {
            let isLast = idx == segments.count - 1
            let l = seg.lowercased()
            if l == ".." || l == ".%2e" || l == "%2e." || l == "%2e%2e" {
                if !out.isEmpty { out.removeLast() }
                if isLast { out.append("") }
            } else if l == "." || l == "%2e" {
                if isLast { out.append("") }
            } else {
                out.append(seg)
            }
        }
        return "/" + out.joined(separator: "/")
    }
}
