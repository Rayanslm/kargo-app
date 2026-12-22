import SwiftUI

struct GmailImportPreviewSheet: View {
    @Environment(KargoStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let candidats: [GmailParcelDTO]
    let scannedCount: Int
    var onImported: ((Int) -> Void)?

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
                        systemImage: "envelope.open",
                        description: Text("\(scannedCount) e-mails analysés sur les 45 derniers jours.")
                    )
                } else {
                    ScrollView {
                        VStack(spacing: 12) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(candidats.count) colis repéré(s)")
                                        .font(.headline)
                                    Text("\(scannedCount) e-mails analysés · \(nouveaux.count) nouveau(x)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if !nouveaux.isEmpty {
                                    Button(selection.count == nouveaux.count ? "Tout décocher" : "Tout cocher") {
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
                                let estCoche = selection.contains(item.id)
                                Button {
                                    guard !dejaSuivi else { return }
                                    if estCoche {
                                        selection.remove(item.id)
                                    } else {
                                        selection.insert(item.id)
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: dejaSuivi ? "checkmark.circle.fill" : (estCoche ? "checkmark.circle.fill" : "circle"))
                                            .font(.title3)
                                            .foregroundStyle(dejaSuivi ? AnyShapeStyle(.secondary) : (estCoche ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.tertiary)))

                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 6) {
                                                Text(item.merchant)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                Text(item.carrier_name)
                                                    .font(.caption2.weight(.semibold))
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 2)
                                                    .background(Color.accentColor.opacity(0.14), in: .capsule)
                                                    .foregroundStyle(Color.accentColor)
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
                                                Text(TrackingClient.parseDate(item.email_date).formatted(.dateTime.day().month(.abbreviated)))
                                                    .font(.caption2)
                                                    .foregroundStyle(.tertiary)
                                            }
                                        }
                                    }
                                    .padding(14)
                                    .opacity(dejaSuivi ? 0.6 : 1)
                                    .kargoGlassCard(cornerRadius: 20, interactive: !dejaSuivi)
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
            .onAppear {
                selection = Set(nouveaux.map(\.id))
            }
        }
    }
}
