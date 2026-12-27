import SwiftUI
import MapKit

struct TourneeRelaisView: View {
    @Environment(KargoStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private var groupes: [(id: String, colis: [Colis])] {
        let retraits = store.colisActifs.filter(\.estDisponibleRetrait)
        let grouped = Dictionary(grouping: retraits) { colis -> String in
            let adresse = colis.noteRelais?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !adresse.isEmpty { return adresse.lowercased() }
            if let coord = colis.coordonneePointRelais ?? colis.coordonneeActuelle {
                return String(format: "%.4f,%.4f", coord.latitude, coord.longitude)
            }
            return "sans-adresse"
        }
        return grouped.map { key, values in
            (id: key, colis: values.sorted {
                ($0.dateLimiteRetrait ?? .distantFuture) < ($1.dateLimiteRetrait ?? .distantFuture)
            })
        }.sorted { $0.id < $1.id }
    }

    var body: some View {
        NavigationStack {
            List {
                if groupes.isEmpty {
                    ContentUnavailableView(
                        "Aucun retrait à effectuer",
                        systemImage: "shippingbox",
                        description: Text("Les colis disponibles en point relais apparaîtront ici, regroupés par adresse.")
                    )
                } else {
                    Section {
                        Text("\(groupes.count) point(s) relais · \(groupes.reduce(0) { $0 + $1.colis.count }) colis à récupérer")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(groupes.enumerated()), id: \.element.id) { index, groupe in
                        Section {
                            ForEach(groupe.colis) { colis in
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        Text(colis.nom).font(.subheadline.weight(.semibold))
                                        Spacer()
                                        Text(colis.transporteur.nom)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    HStack(spacing: 12) {
                                        if let pin = colis.codeRetrait, !pin.isEmpty {
                                            Label(pin, systemImage: "number")
                                                .font(.caption.monospaced().weight(.semibold))
                                                .textSelection(.enabled)
                                        }
                                        if let deadline = colis.dateLimiteRetrait {
                                            Label("Avant le \(deadline.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.abbreviated)))", systemImage: "calendar")
                                                .font(.caption)
                                                .foregroundStyle(deadline < Date() ? KargoPalette.carmin : .secondary)
                                        }
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                            if let premier = groupe.colis.first,
                               let coord = premier.coordonneePointRelais ?? premier.coordonneeActuelle {
                                Button {
                                    KargoLocationManager.ouvrirDansPlans(coord: coord, nom: premier.noteRelais ?? premier.lieuExactAffiche, mode: .voiture)
                                } label: {
                                    Label("Itinéraire vers ce relais", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                                        .font(.subheadline.weight(.semibold))
                                }
                            } else {
                                Label("Adresse ou position du relais manquante", systemImage: "mappin.slash")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } header: {
                            Text("Étape \(index + 1) · \(groupe.colis.first?.noteRelais ?? "Point relais")")
                        }
                    }
                }
            }
            .navigationTitle("Mode Tournée")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Terminé") { dismiss() }
                }
            }
        }
    }
}
