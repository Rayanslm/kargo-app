import SwiftUI
import UIKit

struct RacineView: View {
    @Environment(KargoStore.self) private var store
    @State private var onglet = 0
    @State private var captureFeuille: String?
    @State private var captureTransporteur = "auto"

    private func iconeBandeau(_ msg: String) -> (String, Color) {
        let low = msg.lowercased()
        if low.contains("impossible") || low.contains("injoignable") || low.contains("erreur") || low.contains("échou") || low.contains("invalide") || low.contains("déjà suivi") || low.contains("corrompue") {
            return ("exclamationmark.triangle.fill", KargoPalette.ambre)
        }
        if low.contains("copié") || low.contains("ajouté") || low.contains("actualisé") || low.contains("épinglé") || low.contains("enregistr") || low.contains("succès") || low.contains("synchronis") || low.contains("restauré") {
            return ("checkmark.circle.fill", KargoPalette.emeraude)
        }
        return ("info.circle.fill", Color.accentColor)
    }

    var body: some View {
        TabView(selection: $onglet) {
            Tab("Colis", systemImage: "shippingbox.fill", value: 0) {
                ColisListView()
            }
            Tab("Carte", systemImage: "map.fill", value: 1) {
                CarteColisView()
            }
            Tab("Archives", systemImage: "archivebox.fill", value: 2) {
                ArchivesView()
            }
            Tab("Réglages", systemImage: "gearshape.fill", value: 3) {
                ReglagesView()
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let bandeau = store.bandeau {
                let (icone, couleur) = iconeBandeau(bandeau)
                HStack(spacing: 8) {
                    Image(systemName: icone)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(couleur)
                    Text(bandeau)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .kargoGlassCapsule(interactive: true)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .onTapGesture {
                    withAnimation(.snappy(duration: 0.24)) {
                        store.bandeau = nil
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(bandeau)
                .accessibilityAddTraits(.isStaticText)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.28), value: store.bandeau)
        .onChange(of: store.bandeau) { _, msg in
            if let msg, !msg.isEmpty {
                UIAccessibility.post(notification: .announcement, argument: msg)
            }
        }
        .onChange(of: store.colisSelectionnePourDetail, initial: true) { _, newValue in
            if newValue != nil { onglet = 0 }
        }
        .sheet(isPresented: Binding(get: { captureFeuille != nil }, set: { if !$0 { captureFeuille = nil } })) {
            if captureFeuille == "transporteurs" {
                TransporteurPickerSheet(selection: $captureTransporteur)
            } else {
                AjouterColisView()
            }
        }
        .task { await appliquerOngletCapture() }
    }

    /// Uniquement pour les captures CI : --screenshot-tab accueil|carte|reglages|detail|archives|ajouter|transporteurs.
    /// Sans ce flag en ligne de commande, aucun effet pour les utilisateurs.
    private func appliquerOngletCapture() async {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--screenshot-tab"), i + 1 < args.count else { return }
        switch args[i + 1] {
        case "carte": onglet = 1
        case "reglages": onglet = 3
        case "archives": onglet = 2
        case "ajouter":
            onglet = 0
            try? await Task.sleep(for: .milliseconds(600))
            captureFeuille = "ajouter"
        case "vide-retour":
            // État vide après aller-retour sur la feuille d'ajout : le « + » doit rester visible.
            onglet = 0
            try? await Task.sleep(for: .milliseconds(800))
            captureFeuille = "ajouter"
            try? await Task.sleep(for: .milliseconds(2500))
            captureFeuille = nil
        case "transporteurs":
            onglet = 0
            try? await Task.sleep(for: .milliseconds(600))
            captureFeuille = "transporteurs"
        case "detail":
            onglet = 0
            try? await Task.sleep(for: .milliseconds(800))
            if let premier = store.colisActifs.first(where: { $0.alerteBlocage?.motif == .douane })
                ?? store.colisActifs.first(where: { $0.alerteBlocage != nil })
                ?? store.colisActifs.first
                ?? store.colis.first {
                store.colisSelectionnePourDetail = premier.id
                try? await Task.sleep(for: .seconds(6))
                if store.detailVisibleId != premier.id {
                    store.colisSelectionnePourDetail = nil
                    store.colisSelectionnePourDetail = premier.id
                }
            }
        case "detail-stagnation":
            onglet = 0
            try? await Task.sleep(for: .milliseconds(800))
            if let cible = store.colisActifs.first(where: { $0.alerteBlocage?.motif == .sansMouvement })
                ?? store.colisActifs.first
                ?? store.colis.first {
                store.colisSelectionnePourDetail = cible.id
                try? await Task.sleep(for: .seconds(6))
                if store.detailVisibleId != cible.id {
                    store.colisSelectionnePourDetail = nil
                    store.colisSelectionnePourDetail = cible.id
                }
            }
        default: onglet = 0
        }
    }
}
