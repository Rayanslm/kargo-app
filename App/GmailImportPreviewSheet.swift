import SwiftUI

struct GmailImportPreviewSheet: View {
    @Environment(KargoStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let candidats: [GmailParcelDTO]
    let scannedCount: Int
    var onImported: ((Int) -> Void)? = nil

    @State private var selection: Set<String> = []
    @State private var enImport = false

    private var nouveaux: [GmailParcelDTO] {
        candidats.filter { !store.estDejaSuivi($0.tracking_number) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                KargoGlassBackground()

                if candidats.isEmpty {
                    ContentUnavailableView(
                        "Aucun colis détecté",
                        systemImage: "tray",
                        description: Text("\(scannedCount) e-mails analysés. Essaie une période plus longue ou vérifie que tes confirmations d'expédition sont bien dans Gmail.")
                    )
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(candidats.count) colis détecté(s)")
                                        .font(.headline)
                                    Text("\(scannedCount) e-mails analysés · \(nouveaux.count) nouveau(x)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if !nouveaux.isEmpty {
                                    Button(selection.count == nouveaux.count ? "Tout décocher" : "Tout cocher") {
                                        KargoHaptics.selection()
                                        if selection.count == nouveaux.count {
                                            selection.removeAll()
                                        } else {
                                            selection = Set(nouveaux.map(\.id))
                                        }
                                    }
                                    .font(.caption.weight(.semibold))
                                }
                            }
                            .padding(.horizontal, 4)

                            ForEach(candidats) { item in
                                let dejaSuivi = store.estDejaSuivi(item.tracking_number)
                                let coche = selection.contains(item.id)
                                Button {
                                    guard !dejaSuivi else { return }
                                    KargoHaptics.selection()
                                    if coche {
                                        selection.remove(item.id)
                                    } else {
                                        selection.insert(item.id)
                                    }
                                } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack(spacing: 12) {
                                            Image(systemName: dejaSuivi ? "checkmark.seal.fill" : (coche ? "checkmark.circle.fill" : "circle"))
                                                .font(.title3)
                                                .foregroundStyle(dejaSuivi ? KargoPalette.emeraude : (coche ? Color.accentColor : Color.secondary))

                                            VStack(alignment: .leading, spacing: 4) {
                                                HStack {
                                                    Text(item.merchant)
                                                        .font(.subheadline.weight(.semibold))
                                                        .foregroundStyle(.primary)
                                                    Text(item.carrier_name)
                                                        .font(.caption2.weight(.semibold))
                                                        .padding(.horizontal, 7)
                                                        .padding(.vertical, 2)
                                                        .background(Color.accentColor.opacity(0.14), in: .capsule)
                                                        .foregroundStyle(Color.accentColor)
                                                    Spacer()
                                                    if dejaSuivi {
                                                        Text("Déjà suivi")
                                                            .font(.caption2.weight(.medium))
                                                            .padding(.horizontal, 6)
                                                            .padding(.vertical, 2)
                                                            .background(Color.primary.opacity(0.08), in: .capsule)
                                                            .foregroundStyle(.secondary)
                                                    }
                                                }
                                                Text(item.title)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                                HStack {
                                                    Text(item.tracking_number)
                                                        .font(.caption2.monospaced())
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(1)
                                                    Spacer()
                                                    Text(TrackingClient.parseDate(item.email_date).formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.abbreviated)))
                                                        .font(.caption2)
                                                        .foregroundStyle(.tertiary)
                                                }
                                            }
                                        }

                                        if item.pickup_code != nil || item.pickup_location != nil || item.pickup_deadline != nil || item.driver_window != nil || item.driver_stops != nil || item.live_tracking_url != nil {
                                            HStack(spacing: 8) {
                                                if let pin = item.pickup_code, !pin.isEmpty {
                                                    Label("PIN \(pin)", systemImage: "lock.open.fill")
                                                        .font(.caption2.monospaced().weight(.semibold))
                                                        .foregroundStyle(Color.accentColor)
                                                        .padding(.horizontal, 7)
                                                        .padding(.vertical, 3)
                                                        .background(Color.accentColor.opacity(0.12), in: .capsule)
                                                }
                                                if let stops = item.driver_stops {
                                                    Label("\(stops) arrêt\(stops > 1 ? "s" : "")", systemImage: "box.truck.fill")
                                                        .font(.caption2.weight(.semibold))
                                                        .foregroundStyle(KargoPalette.emeraude)
                                                        .padding(.horizontal, 7)
                                                        .padding(.vertical, 3)
                                                        .background(KargoPalette.emeraude.opacity(0.14), in: .capsule)
                                                } else if let win = item.driver_window, !win.isEmpty {
                                                    Label(win, systemImage: "clock.fill")
                                                        .font(.caption2.weight(.semibold))
                                                        .foregroundStyle(KargoPalette.emeraude)
                                                } else if item.live_tracking_url != nil {
                                                    Label("Lien live", systemImage: "location.fill")
                                                        .font(.caption2.weight(.semibold))
                                                        .foregroundStyle(KargoPalette.emeraude)
                                                }
                                                if let dl = item.pickup_deadline, !dl.isEmpty {
                                                    Label(TrackingClient.parseDate(dl).formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.abbreviated)), systemImage: "calendar")
                                                        .font(.caption2.weight(.semibold))
                                                        .foregroundStyle(KargoPalette.ambre)
                                                }
                                                if let loc = item.pickup_location, !loc.isEmpty {
                                                    Label(loc, systemImage: item.pickup_lat != nil ? "mappin.circle.fill" : "mappin")
                                                        .font(.caption2)
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(1)
                                                }
                                            }
                                        }
                                    }
                                    .padding(14)
                                    .opacity(dejaSuivi ? 0.68 : 1)
                                    .kargoGlassCard(cornerRadius: KargoRayon.secondaire, interactive: !dejaSuivi)
                                }
                                .buttonStyle(.plain)
                                .disabled(dejaSuivi)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 12)
                    }
                }
            }
            .navigationTitle("Aperçu Gmail")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
                if !nouveaux.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            Task {
                                enImport = true
                                let choisis = nouveaux.filter { selection.contains($0.id) }
                                let n = await store.importerColisGmail(choisis)
                                enImport = false
                                onImported?(n)
                                dismiss()
                            }
                        } label: {
                            if enImport {
                                ProgressView()
                            } else {
                                Text("Importer (\(selection.count))")
                                    .fontWeight(.semibold)
                            }
                        }
                        .disabled(selection.isEmpty || enImport)
                    }
                }
            }
            // Par respect de la confidentialité, aucun colis n'est présélectionné par défaut.
        }
    }
}
