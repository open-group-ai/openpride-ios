import Foundation
import Observation
import UniformTypeIdentifiers

@MainActor @Observable
final class ShareModel {
    enum Phase: Equatable {
        case working
        case noLink
        case signIn
        case saved(ShareCapture.Saved)
        case failed(code: String?)
    }

    private(set) var phase: Phase = .working
    private(set) var link: String?

    func run(items: [NSExtensionItem]) async {
        let values = await Self.sharedValues(items)
        guard let link = ShareCapture.candidate(from: values) else { phase = .noLink; return }
        // Link policy: a room link or a link with credentials is refused here and never sent.
        if let code = LinkPolicy.captureRefusal(link) { phase = .failed(code: code); return }
        self.link = link
        // The session is only readable when the app shares it (Debug/simulator builds today).
        guard let group = SharedSession.accessGroup() else { phase = .signIn; return }
        let credentials = SessionCredentials(store: KeychainStore(service: SharedSession.service, accessGroup: group))
        guard let req = ShareCapture.createRequest(link: link, environment: .current(), credentials: credentials) else {
            phase = .signIn; return
        }
        do {
            let session = URLSession(configuration: .ephemeral)
            defer { session.finishTasksAndInvalidate() }
            let (data, resp) = try await session.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            switch ShareCapture.outcome(status: status, data: data) {
            case .saved(let s): phase = .saved(s)
            case .signInNeeded: phase = .signIn
            case .failed(let code): phase = .failed(code: code)
            }
        } catch {
            phase = .failed(code: (error as? URLError)?.code == .notConnectedToInternet ? "offline" : nil)
        }
    }

    /// URL attachments first, then plain text, then the item's own text (what Safari and most apps share).
    private static func sharedValues(_ items: [NSExtensionItem]) async -> [String?] {
        var urls: [String?] = [], texts: [String?] = []
        for item in items {
            for p in item.attachments ?? [] {
                if p.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                   let v = try? await p.loadItem(forTypeIdentifier: UTType.url.identifier) {
                    urls.append((v as? URL)?.absoluteString ?? (v as? String))
                } else if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                          let v = try? await p.loadItem(forTypeIdentifier: UTType.plainText.identifier) {
                    texts.append(v as? String)
                }
            }
            texts.append(item.attributedContentText?.string)
        }
        return urls + texts
    }
}
