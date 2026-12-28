import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private let statusLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        statusLabel.text = "Importation dans Kargo…"
        statusLabel.textAlignment = .center
        statusLabel.font = .preferredFont(forTextStyle: .headline)
        statusLabel.numberOfLines = 0
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            statusLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        extraireEtOuvrir()
    }

    private func extraireEtOuvrir() {
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? [])
            .flatMap { $0.attachments ?? [] }
        guard let provider = providers.first(where: {
            $0.hasItemConformingToTypeIdentifier(UTType.url.identifier)
                || $0.hasItemConformingToTypeIdentifier(UTType.plainText.identifier)
        }) else {
            terminer(avec: "Aucun lien ou texte à importer.")
            return
        }

        let type = provider.hasItemConformingToTypeIdentifier(UTType.url.identifier)
            ? UTType.url.identifier
            : UTType.plainText.identifier
        provider.loadItem(forTypeIdentifier: type, options: nil) { [weak self] item, error in
            let raw: String?
            if let url = item as? URL { raw = url.absoluteString }
            else if let value = item as? String { raw = value }
            else if let data = item as? Data { raw = String(data: data, encoding: .utf8) }
            else { raw = nil }
            DispatchQueue.main.async {
                guard let self else { return }
                guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    self.terminer(avec: error?.localizedDescription ?? "Aucun contenu exploitable.")
                    return
                }
                let defaults = UserDefaults(suiteName: Self.appGroup())
                defaults?.set(raw, forKey: "kargo_share_import_pending")
                guard let url = URL(string: "kargo://import-shared") else {
                    self.terminer(avec: "Impossible d’ouvrir Kargo.")
                    return
                }
                self.extensionContext?.open(url) { opened in
                    if opened {
                        self.extensionContext?.completeRequest(returningItems: nil)
                    } else {
                        self.terminer(avec: "Ouvre Kargo pour terminer l’import.")
                    }
                }
            }
        }
    }

    /// SideStore ajoute le suffixe d'équipe au bundle et à l'App Group lors de la re-signature.
    private static func appGroup() -> String {
        let base = "group.com.rayanslm.kargo"
        var bid = Bundle.main.bundleIdentifier ?? ""
        bid = bid.replacingOccurrences(of: ".share", with: "")
        let prefixe = "com.rayanslm.kargo."
        if bid.hasPrefix(prefixe) {
            let renomme = "\(base).\(bid.dropFirst(prefixe.count))"
            if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: renomme) != nil {
                return renomme
            }
        }
        return base
    }

    private func terminer(avec message: String) {
        statusLabel.text = message
        let close = UIButton(type: .system)
        close.setTitle("Terminé", for: .normal)
        close.addAction(UIAction { [weak self] _ in
            self?.extensionContext?.completeRequest(returningItems: nil)
        }, for: .touchUpInside)
        close.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(close)
        NSLayoutConstraint.activate([
            close.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            close.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 20)
        ])
    }
}
