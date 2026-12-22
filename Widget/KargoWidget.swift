import WidgetKit
import SwiftUI

struct KargoTimelineEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct KargoTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> KargoTimelineEntry {
        KargoTimelineEntry(
            date: Date(),
            snapshot: WidgetSnapshot(
                misAJour: Date(),
                nbActifs: 2,
                nbEnLivraison: 1,
                nbLivres: 4,
                items: [
                    WidgetColisItem(
                        id: "preview-1",
                        nom: "Coque MagSafe",
                        transporteur: "Chronopost",
                        symbole: "bolt.fill",
                        statutRaw: StatutColis.outForDelivery.rawValue,
                        statutLibelle: "En livraison",
                        progression: 0.88,
                        lieu: "42 rue de Rennes, Paris",
                        eta: "Avant 18h",
                        codeRetrait: "482910"
                    ),
                    WidgetColisItem(
                        id: "preview-2",
                        nom: "Clavier mécanique",
                        transporteur: "Cainiao",
                        symbole: "globe.asia.australia.fill",
                        statutRaw: StatutColis.inTransit.rawValue,
                        statutLibelle: "En transit",
                        progression: 0.65,
                        lieu: "Roissy CDG",
                        eta: "Demain"
                    ),
                ]
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (KargoTimelineEntry) -> Void) {
        let snap = context.isPreview ? placeholder(in: context).snapshot : WidgetSnapshot.charger()
        completion(KargoTimelineEntry(date: Date(), snapshot: snap))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<KargoTimelineEntry>) -> Void) {
        let entry = KargoTimelineEntry(date: Date(), snapshot: WidgetSnapshot.charger())
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date().addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct KargoWidget: Widget {
    let kind: String = "KargoWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: KargoTimelineProvider()) { entry in
            KargoWidgetView(entry: entry)
        }
        .configurationDisplayName("Suivi Kargo")
        .description("Tes prochains colis, progression et codes de retrait en un coup d'œil.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

struct KargoWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: KargoTimelineEntry

    private var estPleineCouleur: Bool {
        renderingMode == .fullColor
    }

    private func deepLink(pour id: String?) -> URL {
        if let id, UUID(uuidString: id) != nil, let url = URL(string: "kargo://colis/\(id)") {
            return url
        }
        return URL(string: "kargo://colis")!
    }

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallView
            case .systemMedium:
                mediumView
            case .accessoryRectangular:
                rectAccessoryView
            case .accessoryCircular:
                circAccessoryView
            default:
                smallView
            }
        }
        .containerBackground(for: .widget) {
            if family == .systemSmall || family == .systemMedium {
                if estPleineCouleur {
                    LinearGradient(
                        colors: [
                            Color(red: 0.06, green: 0.14, blue: 0.34),
                            Color(red: 0.11, green: 0.25, blue: 0.62),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                } else {
                    Color.clear
                }
            }
        }
    }

    private var smallView: some View {
        let first = entry.snapshot.items.first
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Kargo", systemImage: "shippingbox.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(estPleineCouleur ? .white.opacity(0.88) : .primary)
                    .widgetAccentable()
                Spacer()
                if entry.snapshot.nbActifs > 0 {
                    Text("\(entry.snapshot.nbActifs)")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(estPleineCouleur ? AnyShapeStyle(.white.opacity(0.18)) : AnyShapeStyle(.quaternary), in: .capsule)
                        .foregroundStyle(estPleineCouleur ? .white : .primary)
                }
            }

            if let first {
                Spacer(minLength: 0)
                HStack(spacing: 5) {
                    Image(systemName: first.statut.symbole)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(estPleineCouleur ? first.statut.couleur : .primary)
                        .widgetAccentable()
                    Text(first.statutLibelle)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(estPleineCouleur ? .white.opacity(0.9) : .secondary)
                        .lineLimit(1)
                }
                Text(first.nom)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(estPleineCouleur ? .white : .primary)
                    .lineLimit(2)
                if let pin = first.codeRetrait, !pin.isEmpty {
                    Label(pin, systemImage: "lock.open.fill")
                        .font(.caption2.monospaced().weight(.bold))
                        .foregroundStyle(estPleineCouleur ? .white : .primary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(estPleineCouleur ? AnyShapeStyle(.white.opacity(0.18)) : AnyShapeStyle(.quaternary), in: .capsule)
                        .widgetAccentable()
                }
                ProgressView(value: min(max(first.progression, 0.05), 1.0))
                    .tint(estPleineCouleur ? first.statut.couleur : .primary)
                    .background(estPleineCouleur ? AnyShapeStyle(.white.opacity(0.22)) : AnyShapeStyle(.quaternary), in: .capsule)
                    .widgetAccentable()
                HStack(spacing: 3) {
                    if first.etaIA != nil {
                        Image(systemName: "sparkles").font(.system(size: 8, weight: .semibold))
                    }
                    Text(first.etaAffichee.isEmpty ? first.lieu : first.etaAffichee)
                }
                    .font(.caption2)
                    .foregroundStyle(estPleineCouleur ? .white.opacity(0.75) : .secondary)
                    .lineLimit(1)
            } else {
                Spacer()
                Text("Aucun colis en cours")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(estPleineCouleur ? .white.opacity(0.85) : .primary)
                Text("Ouvre Kargo pour synchroniser Gmail")
                    .font(.caption2)
                    .foregroundStyle(estPleineCouleur ? .white.opacity(0.65) : .secondary)
                Spacer()
            }
        }
        .widgetURL(deepLink(pour: first?.id))
    }

    private var mediumView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Kargo · Colis actifs", systemImage: "shippingbox.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(estPleineCouleur ? .white.opacity(0.9) : .primary)
                    .widgetAccentable()
                Spacer()
                Text("\(entry.snapshot.nbActifs) en cours")
                    .font(.caption2.weight(.medium).monospacedDigit())
                    .foregroundStyle(estPleineCouleur ? .white.opacity(0.75) : .secondary)
            }

            if entry.snapshot.items.isEmpty {
                Spacer()
                HStack {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(estPleineCouleur ? .white.opacity(0.7) : .secondary)
                        .widgetAccentable()
                    Text("Tous tes colis sont livrés ou aucun suivi actif.")
                        .font(.subheadline)
                        .foregroundStyle(estPleineCouleur ? .white.opacity(0.82) : .secondary)
                }
                Spacer()
            } else {
                ForEach(entry.snapshot.items.prefix(3)) { item in
                    Link(destination: deepLink(pour: item.id)) {
                        HStack(spacing: 10) {
                            Image(systemName: item.symbole)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(estPleineCouleur ? .white : .primary)
                                .frame(width: 28, height: 28)
                                .background(
                                    estPleineCouleur ? AnyShapeStyle(item.statut.couleur.opacity(0.35)) : AnyShapeStyle(.quaternary),
                                    in: .rect(cornerRadius: 8, style: .continuous)
                                )
                                .widgetAccentable()
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(item.nom)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(estPleineCouleur ? .white : .primary)
                                        .lineLimit(1)
                                    if let pin = item.codeRetrait, !pin.isEmpty {
                                        Text("PIN \(pin)")
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .foregroundStyle(estPleineCouleur ? .white : .primary)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(estPleineCouleur ? AnyShapeStyle(.white.opacity(0.2)) : AnyShapeStyle(.quaternary), in: .capsule)
                                            .widgetAccentable()
                                    }
                                    Spacer(minLength: 2)
                                    HStack(spacing: 2) {
                                        if item.etaIA != nil {
                                            Image(systemName: "sparkles").font(.system(size: 8, weight: .semibold))
                                        }
                                        Text(item.etaAffichee.isEmpty ? item.statutLibelle : item.etaAffichee)
                                    }
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(estPleineCouleur ? .white.opacity(0.8) : .secondary)
                                        .lineLimit(1)
                                }
                                ProgressView(value: min(max(item.progression, 0.05), 1.0))
                                    .tint(estPleineCouleur ? item.statut.couleur : .primary)
                                    .widgetAccentable()
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .widgetURL(URL(string: "kargo://colis"))
    }

    private var rectAccessoryView: some View {
        let first = entry.snapshot.items.first
        return VStack(alignment: .leading, spacing: 2) {
            if let first {
                HStack(spacing: 4) {
                    Image(systemName: first.statut.symbole)
                        .widgetAccentable()
                    Text(first.nom).font(.headline).lineLimit(1)
                }
                ProgressView(value: min(max(first.progression, 0.05), 1.0))
                    .widgetAccentable()
                if let lim = entry.snapshot.retractationLimite, lim > Date(), lim.timeIntervalSinceNow < 3 * 86_400 {
                    Label("Retour avant le \(lim.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.abbreviated)))", systemImage: "arrow.uturn.backward")
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .widgetAccentable()
                } else if let pin = first.codeRetrait, !pin.isEmpty {
                    Text("PIN \(pin) · \(first.statutLibelle)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text("\(first.etaIA != nil ? "✦ " : "")\(first.statutLibelle) · \(first.etaAffichee.isEmpty ? first.lieu : first.etaAffichee)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "shippingbox.fill")
                        .widgetAccentable()
                    Text("Kargo").font(.headline)
                }
                Text("Aucun colis en cours").font(.caption)
            }
        }
        .widgetURL(deepLink(pour: first?.id))
    }

    private var circAccessoryView: some View {
        let first = entry.snapshot.items.first
        return ZStack {
            if let first {
                Gauge(value: min(max(first.progression, 0.05), 1.0)) {
                    Image(systemName: "shippingbox.fill")
                        .widgetAccentable()
                }
                .gaugeStyle(.accessoryCircular)
            } else {
                Image(systemName: "shippingbox")
                    .font(.title3)
                    .widgetAccentable()
            }
        }
        .widgetURL(deepLink(pour: first?.id))
    }
}
