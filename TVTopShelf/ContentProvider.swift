import Foundation
import TVServices

final class ContentProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent() async -> (any TVTopShelfContent)? {
        let snapshot = TVTopShelfSnapshot.load()
        let items: [TVTopShelfSectionedItem]

        if let snapshot, !snapshot.items.isEmpty {
            items = snapshot.items.prefix(4).map { parcel in
                let item = TVTopShelfSectionedItem(identifier: parcel.numeroSuivi)
                let etaPart = parcel.etaTexte.map { " · \($0)" } ?? ""
                item.title = "\(parcel.nom) — \(parcel.statutLibelle)\(etaPart)"
                item.imageShape = .hdtv
                if let encoded = parcel.numeroSuivi.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                   let url = URL(string: "kargotv://parcel/\(encoded)") {
                    item.displayAction = TVTopShelfAction(url: url)
                    item.playAction = TVTopShelfAction(url: url)
                }
                return item
            }
        } else {
            let placeholder = TVTopShelfSectionedItem(identifier: "kargo-open")
            placeholder.title = "Ouvrir Kargo — Suivi de colis"
            placeholder.imageShape = .hdtv
            if let url = URL(string: "kargotv://home") {
                placeholder.displayAction = TVTopShelfAction(url: url)
                placeholder.playAction = TVTopShelfAction(url: url)
            }
            items = [placeholder]
        }

        let section = TVTopShelfItemCollection(items: items)
        section.title = "Prochaines livraisons"
        return TVTopShelfSectionedContent(sections: [section])
    }
}
