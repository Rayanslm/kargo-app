import SwiftUI
import UIKit

struct RacineView: View {
    @Environment(KargoStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage(KargoAccent.key) private var accentRaw = KargoAccent.monochrome.rawValue
    @AppStorage(KargoApparence.key) private var apparenceRaw = KargoApparence.systeme.rawValue
    @State private var onglet = 0
    @State private var captureFeuille: String?
    @State private var captureTransporteur = "auto"

    /// Une seule teinte adaptative pour les commandes, les marqueurs et les accents de contenu.
    private var teinteContenu: Color { KargoPalette.accent }

    private func iconeBandeau(_ msg: String) -> (String, Color) {
        let low = msg.lowercased()
        if low.contains("impossible") || low.contains("injoignable") || low.contains("erreur") || low.contains("échou") || low.contains("invalide") || low.contains("déjà suivi") || low.contains("corrompue") || low.contains("indisponible") {
            return ("exclamationmark.triangle.fill", KargoPalette.carmin)
        }
        if low.contains("copié") || low.contains("ajouté") || low.contains("actualisé") || low.contains("épinglé") || low.contains("enregistr") || low.contains("succès") || low.contains("synchronis") || low.contains("restauré") || low.contains("connecté") || low.contains("importé") || low.contains("livré") {
            return ("checkmark.circle.fill", KargoPalette.accent)
        }
        return ("info.circle.fill", KargoPalette.accent)
    }

    var body: some View {
        TabView(selection: $onglet) {
            Tab("Colis", systemImage: "shippingbox.fill", value: 0) {
                ColisListView()
                    .tint(teinteContenu)
            }
            Tab("Carte", systemImage: "map.fill", value: 1) {
                CarteColisView()
                    .tint(teinteContenu)
            }
            Tab("Archives", systemImage: "archivebox.fill", value: 2) {
                ArchivesView()
                    .tint(teinteContenu)
            }
            Tab("Réglages", systemImage: "gearshape.fill", value: 3) {
                ReglagesView()
                    .tint(teinteContenu)
            }
        }
        .tint(KargoPalette.accent)
        .toolbarBackground(Color(uiColor: .systemBackground), for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .preferredColorScheme(KargoApparence(rawValue: apparenceRaw)?.colorScheme)
        .tabBarMinimizeBehavior(.onScrollDown)
        .overlay(alignment: .top) {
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
                .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
                .padding(.horizontal, 16)
                // Ancré sous la zone sûre supérieure : aucun chevauchement avec la Tab Bar flottante Liquid Glass ni le clavier, quelle que soit la taille d'écran.
                // Sous l'en-tête de l'accueil, sans le recouvrir ni décaler le contenu.
                .padding(.top, 64)
                .onTapGesture {
                    withAnimation(.snappy(duration: 0.24)) {
                        store.effacerBandeau()
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("kargo-status-banner")
                .accessibilityLabel(bandeau)
                .accessibilityAddTraits(.isStaticText)
                .transition(.move(edge: .top).combined(with: .opacity))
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
        .sheet(item: Binding<Colis?>(
            get: {
                guard let id = store.colisSelectionnePourGuichet else { return nil }
                return store.colis.first(where: { $0.id == id })
            },
            set: { newVal in
                if newVal == nil { store.colisSelectionnePourGuichet = nil }
            }
        )) { colis in
            GuichetPassView(colis: colis)
        }
        .sheet(isPresented: Binding(get: { captureFeuille != nil }, set: { if !$0 { captureFeuille = nil } })) {
            if captureFeuille == "transporteurs" {
                TransporteurPickerSheet(selection: $captureTransporteur)
            } else {
                AjouterColisView()
            }
        }
        .sheet(isPresented: Binding(
            get: { store.afficherApercuImportEmail },
            set: { store.afficherApercuImportEmail = $0 }
        )) {
            GmailImportPreviewSheet(
                candidats: store.emailImportCandidats,
                scannedCount: store.emailImportScannedCount
            ) { importedCount in
                if importedCount > 0 {
                    store.afficherBandeau("\(importedCount) colis importé(s) depuis l'e-mail.")
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .kargoOpenMap)) { note in
            guard let id = note.object as? UUID else { onglet = 1; return }
            UserDefaults.standard.set(id.uuidString, forKey: "kargo_map_selected_parcel_id")
            withAnimation(.snappy(duration: 0.28)) { onglet = 1 }
        }
        .onReceive(NotificationCenter.default.publisher(for: .kargoReturnHome)) { _ in
            withAnimation(.snappy(duration: 0.28)) { onglet = 0 }
        }
        .task {
            await appliquerOngletCapture()
            await preparerLiveActivityCapture()
        }
    }

    /// Crée une vraie Live Activity uniquement pour la capture CI de la Dynamic Island.
    /// Ce chemin est inaccessible en usage normal et n'active jamais l'auto-épinglage.
    @MainActor
    private func preparerLiveActivityCapture() async {
        guard ProcessInfo.processInfo.arguments.contains("--screenshot-live-activity") else { return }
        try? await Task.sleep(for: .milliseconds(900))
        guard let colis = store.colisActifs.first else {
            store.afficherBandeau("Capture Dynamic Island impossible : aucun colis actif.")
            return
        }
        let resultat = await LiveActivityManager.shared.epingler(colis, automatique: false, preparerCarte: false)
        store.afficherBandeau(resultat)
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
            // État vide après l'aller-retour sur la feuille d'ajout.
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
            if let prioritaire = store.colisActifs.first(where: { $0.photoTransporteur?.aContenu == true || $0.aUnCodeRetrait })
                ?? store.colisActifs.first
                ?? store.colis.first {
                store.colisSelectionnePourDetail = prioritaire.id
            }
        default: onglet = 0
        }
    }
}
