import SwiftUI

struct TransporteurPickerRow: View {
    @Binding var selection: String
    var autoriserAuto: Bool = true
    var detecteAuto: Transporteur? = nil

    @State private var afficherSheet = false

    private var libelleSelection: String {
        if selection == "auto" {
            if let det = detecteAuto, det.id != "other" {
                return "Auto (\(det.nom))"
            }
            return "Détection automatique"
        }
        let tr = Transporteur.trouver(selection)
        return "\(tr.nom) (\(tr.pays))"
    }

    private var symboleSelection: String {
        if selection == "auto" {
            return detecteAuto?.id != "other" ? (detecteAuto?.symbole ?? "sparkles") : "sparkles"
        }
        return Transporteur.trouver(selection).symbole
    }

    private var couleurSelection: Color {
        if selection == "auto" {
            return detecteAuto?.id != "other" ? (detecteAuto?.couleur ?? .accentColor) : .accentColor
        }
        return Transporteur.trouver(selection).couleur
    }

    var body: some View {
        Button {
            afficherSheet = true
        } label: {
            HStack(spacing: 10) {
                Text("Transporteur")
                    .foregroundStyle(.primary)
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: symboleSelection)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(couleurSelection)
                    Text(libelleSelection)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $afficherSheet) {
            TransporteurPickerSheet(
                selection: $selection,
                autoriserAuto: autoriserAuto,
                detecteAuto: detecteAuto
            )
        }
    }
}

struct TransporteurPickerSheet: View {
    @Binding var selection: String
    var autoriserAuto: Bool = true
    var detecteAuto: Transporteur? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var recherche = ""

    private var groupes: [GroupeTransporteurs] {
        Transporteur.groupes(filtre: recherche)
    }

    var body: some View {
        NavigationStack {
            List {
                if autoriserAuto && recherche.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Section {
                        Button {
                            selection = "auto"
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(KargoPalette.accent.opacity(0.14))
                                        .frame(width: 32, height: 32)
                                    Image(systemName: "sparkles")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(KargoPalette.accent)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Détection automatique")
                                        .foregroundStyle(.primary)
                                        .fontWeight(.medium)
                                    if let det = detecteAuto, det.id != "other" {
                                        Text("Détecté : \(det.nom) (\(det.pays))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text("Reconnaissance parmi \(Transporteur.tous.count) transporteurs")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if selection == "auto" {
                                    Image(systemName: "checkmark")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(KargoPalette.accent)
                                }
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }

                ForEach(groupes) { groupe in
                    Section(groupe.categorie.rawValue) {
                        ForEach(groupe.items) { tr in
                            Button {
                                selection = tr.id
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(tr.couleur.opacity(0.14))
                                            .frame(width: 32, height: 32)
                                        Image(systemName: tr.symbole)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(tr.couleur)
                                    }
                                    Text(tr.nom)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    let mode = DirectTrackingEngine.modeSuiviLocal(pour: tr.id)
                                    let modeLabel = mode == .directPublic ? "Direct" : (mode == .apiOfficielleOuDirect ? "Direct + LP" : "17TRACK")
                                    Text(modeLabel)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(mode == .directPublic ? KargoPalette.emeraude : .secondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background((mode == .directPublic ? KargoPalette.emeraude : Color.secondary).opacity(0.12), in: .capsule)
                                    Text(tr.pays)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.secondary.opacity(0.14), in: .capsule)
                                    if selection == tr.id {
                                        Image(systemName: "checkmark")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(KargoPalette.accent)
                                    }
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if !autoriserAuto {
                    Section {
                        Button {
                            selection = "other"
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.secondary.opacity(0.14))
                                        .frame(width: 32, height: 32)
                                    Image(systemName: "shippingbox")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                                Text("Autre transporteur")
                                    .foregroundStyle(.primary)
                                Spacer()
                                if selection == "other" {
                                    Image(systemName: "checkmark")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(KargoPalette.accent)
                                }
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Transporteur (\(Transporteur.tous.count))")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $recherche, placement: .navigationBarDrawer(displayMode: .always), prompt: "Rechercher un transporteur…")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }
}
