import Foundation
import Observation
import UIKit
import ImageIO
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
        let kind: String
        let value: String
        if let link = ShareCapture.candidate(from: values) {
            if let code = LinkPolicy.captureRefusal(link) { phase = .failed(code: code); return }
            self.link = link
            kind = "link"
            value = link
        } else if let provider = items.flatMap({ $0.attachments ?? [] }).first(where: {
            $0.hasItemConformingToTypeIdentifier(UTType.image.identifier)
        }) {
            let bytes: Data? = await withCheckedContinuation { continuation in
                _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    continuation.resume(returning: data)
                }
            }
            guard let data = bytes,
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 1500
                  ] as CFDictionary),
                  let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.72)
            else { phase = .failed(code: nil); return }
            kind = "poster"
            value = jpeg.base64EncodedString()
        } else if let text = values.compactMap({ $0 }).first(where: { !$0.isEmpty }) {
            kind = text.hasPrefix("BEGIN:VCALENDAR") ? "ics" : "invite"
            value = text
        } else { phase = .noLink; return }
        guard let group = SharedSession.accessGroup() else { phase = .signIn; return }
        let credentials = SessionCredentials(store: KeychainStore(service: SharedSession.service, accessGroup: group))
        guard let req = ShareCapture.inboxRequest(kind: kind, value: value, environment: .current(), credentials: credentials) else {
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
