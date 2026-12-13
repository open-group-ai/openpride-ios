import SwiftUI
import UIKit

/// Share sheet entry ("OpenPride"): accepts one web URL or text containing an https link and saves it
/// as a private capture with `surface: "ios"`, using the session the app shares through the Keychain.
/// Without a shared session it asks the member to open OpenPride and sign in; it never asks for a password.
final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        let root = ShareView(model: model) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        }
        let host = UIHostingController(rootView: root)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)

        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        Task { await model.run(items: items) }
    }
}
