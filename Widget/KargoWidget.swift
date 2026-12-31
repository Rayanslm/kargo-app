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
                nbActifs: 4,
                nbEnLivraison: 1,
                nbLivres: 6,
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
                    WidgetColisItem(
                        id: "preview-3",
                        nom: "Veste technique",
                        transporteur: "Mondial Relay",
                        symbole: "shippingbox.fill",
                        statutRaw: StatutColis.inTransit.rawValue,
                        statutLibelle: "En transit",
                        progression: 0.48,
                        lieu: "Hub Lyon Sud",
                        eta: "Dans 2 jours"
                    ),
                    WidgetColisItem(
                        id: "preview-4",
                        nom: "SSD NVMe 2 To",
                        transporteur: "Colissimo",
                        symbole: "box.truck.fill",
                        statutRaw: StatutColis.shipped.rawValue,
                        statutLibelle: "Expédié",
                        progression: 0.28,
                        lieu: "Plateforme Orly",
                        eta: "Dans 4 jours"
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
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct KargoWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: KargoTimelineEntry

    private var estPleineCouleur: Bool {
        renderingMode == .fullColor
    }

    private var masquerPin: Bool {
        // Le réglage partagé est la source de vérité dès que l'App Group est disponible.
        // Le snapshot ne sert de repli que si l'extension ne peut pas ouvrir le groupe.
        if WidgetSnapshot.appGroupActif() != nil {
            return KargoReglagesPartages.masquerPinVerrouille
        }
        return entry.snapshot.masquerPinVerrouille
    }

    private func pinVisible(pour item: WidgetColisItem) -> String? {
        guard !masquerPin else { return nil }
        guard let pin = item.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines), !pin.isEmpty else {
            return nil
        }
        return pin
    }

    private func safeProgress(_ value: Double) -> Double {
        guard value.isFinite else { return 0.05 }
        return min(max(value, 0.05), 1.0)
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
            case .systemLarge:
                largeView
            case .accessoryRectangular:
                rectAccessoryView
            case .accessoryCircular:
                circAccessoryView
            case .accessoryInline:
                inlineAccessoryView
            default:
                smallView
            }
        }
        .containerBackground(for: .widget) {
            if family == .systemSmall || family == .systemMedium || family == .systemLarge {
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
                if let pin = pinVisible(pour: first) {
                    Label(pin, systemImage: "lock.open.fill")
                        .font(.caption2.monospaced().weight(.bold))
                        .foregroundStyle(estPleineCouleur ? .white : .primary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(estPleineCouleur ? AnyShapeStyle(.white.opacity(0.18)) : AnyShapeStyle(.quaternary), in: .capsule)
                        .widgetAccentable()
                }
                ProgressView(value: safeProgress(first.progression))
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
                    Text(entry.snapshot.nbLivres > 0 ? "Tous tes colis sont livrés." : "Aucun colis suivi pour l'instant.")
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
                                    if let pin = pinVisible(pour: item) {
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
                                ProgressView(value: safeProgress(item.progression))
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

    private var largeView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Kargo · Suivi actif", systemImage: "shippingbox.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(estPleineCouleur ? .white : .primary)
                    .widgetAccentable()
                Spacer()
                HStack(spacing: 6) {
                    if entry.snapshot.nbEnLivraison > 0 {
                        Text("\(entry.snapshot.nbEnLivraison) livr.")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(estPleineCouleur ? AnyShapeStyle(.white.opacity(0.20)) : AnyShapeStyle(.quaternary), in: .capsule)
                            .foregroundStyle(estPleineCouleur ? .white : .primary)
                    }
                    Text("\(entry.snapshot.nbActifs) actif\(entry.snapshot.nbActifs > 1 ? "s" : "")")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(estPleineCouleur ? AnyShapeStyle(.white.opacity(0.14)) : AnyShapeStyle(.quaternary), in: .capsule)
                        .foregroundStyle(estPleineCouleur ? .white.opacity(0.9) : .secondary)
                }
            }

            if entry.snapshot.items.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.largeTitle)
                        .foregroundStyle(estPleineCouleur ? .white.opacity(0.75) : .secondary)
                        .widgetAccentable()
                    Text(entry.snapshot.nbLivres > 0 ? "Tous tes colis sont livrés" : "Aucun colis suivi")
                        .font(.headline)
                        .foregroundStyle(estPleineCouleur ? .white : .primary)
                    Text("Ouvre Kargo pour ajouter un suivi ou synchroniser Gmail.")
                        .font(.caption)
                        .foregroundStyle(estPleineCouleur ? .white.opacity(0.7) : .secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ForEach(entry.snapshot.items.prefix(4)) { item in
                    Link(destination: deepLink(pour: item.id)) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 10) {
                                Image(systemName: item.symbole)
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(estPleineCouleur ? .white : .primary)
                                    .frame(width: 34, height: 34)
                                    .background(
                                        estPleineCouleur ? AnyShapeStyle(item.statut.couleur.opacity(0.38)) : AnyShapeStyle(.quaternary),
                                        in: .rect(cornerRadius: 10, style: .continuous)
                                    )
                                    .widgetAccentable()

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.nom)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(estPleineCouleur ? .white : .primary)
                                        .lineLimit(1)
                                    Text("\(item.transporteur) · \(item.dernierEvenement ?? item.statutLibelle)")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(estPleineCouleur ? .white.opacity(0.78) : .secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                VStack(alignment: .trailing, spacing: 2) {
                                    if let pin = pinVisible(pour: item) {
                                        Label(pin, systemImage: "lock.open.fill")
                                            .font(.caption2.monospaced().weight(.bold))
                                            .foregroundStyle(estPleineCouleur ? .white : .primary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(estPleineCouleur ? AnyShapeStyle(.white.opacity(0.2)) : AnyShapeStyle(.quaternary), in: .capsule)
                                            .widgetAccentable()
                                    } else {
                                        HStack(spacing: 2) {
                                            if item.etaIA != nil {
                                                Image(systemName: "sparkles").font(.system(size: 8, weight: .semibold))
                                            }
                                            Text(item.etaAffichee.isEmpty ? item.lieu : item.etaAffichee)
                                        }
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(estPleineCouleur ? .white.opacity(0.9) : .primary)
                                        .lineLimit(1)
                                    }
                                    if pinVisible(pour: item) != nil && !item.etaAffichee.isEmpty {
                                        Text(item.etaAffichee)
                                            .font(.caption2)
                                            .foregroundStyle(estPleineCouleur ? .white.opacity(0.72) : .secondary)
                                            .lineLimit(1)
                                    }
                                }
                            }

                            ProgressView(value: safeProgress(item.progression))
                                .tint(estPleineCouleur ? item.statut.couleur : .primary)
                                .background(estPleineCouleur ? AnyShapeStyle(.white.opacity(0.18)) : AnyShapeStyle(.quaternary), in: .capsule)
                                .widgetAccentable()
                        }
                        .padding(.vertical, 2)
                    }
                }
                Spacer(minLength: 0)
                HStack {
                    Text("\(entry.snapshot.nbLivres) livré\(entry.snapshot.nbLivres > 1 ? "s" : "") au total")
                        .font(.caption2)
                        .foregroundStyle(estPleineCouleur ? .white.opacity(0.65) : .secondary)
                    Spacer()
                    Text("MàJ \(entry.snapshot.misAJour.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).hour().minute()))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(estPleineCouleur ? .white.opacity(0.65) : .secondary)
                }
            }
        }
        .widgetURL(URL(string: "kargo://colis"))
    }

    private var rectAccessoryView: some View {
        let first = entry.snapshot.items.first
        return VStack(alignment: .leading, spacing: 3) {
            if let first {
                HStack(alignment: .center, spacing: 5) {
                    Image(systemName: first.statut.symbole)
                        .font(.caption).imageScale(.small).frame(width: 14, height: 14, alignment: .center)
                        .widgetAccentable()
                    Text(first.nom)
                        .font(.headline)
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)
                }
                ProgressView(value: safeProgress(first.progression))
                    .widgetAccentable()
                if let dl = first.dateLimiteRetrait, dl > Date(), dl.timeIntervalSinceNow < 3 * 86_400 {
                    Label("Retrait avant le \(dl.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.abbreviated)))", systemImage: "calendar.badge.clock")
                        .font(.caption2.weight(.semibold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)
                        .widgetAccentable()
                } else if let pin = pinVisible(pour: first) {
                    Label("PIN \(pin)", systemImage: "lock.open.fill")
                        .font(.caption2.monospaced().weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text("\(first.statutLibelle) · \(first.etaAffichee.isEmpty ? first.lieu : first.etaAffichee)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)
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
                Gauge(value: safeProgress(first.progression)) {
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

    private var inlineAccessoryView: some View {
        let first = entry.snapshot.items.first
        return Group {
            if let first {
                if let pin = pinVisible(pour: first) {
                    Label("\(first.nom) · PIN \(pin)", systemImage: first.statut.symbole)
                } else if !first.etaAffichee.isEmpty {
                    Label("\(first.nom) · \(first.etaAffichee)", systemImage: first.statut.symbole)
                } else {
                    Label("\(first.nom) · \(first.statutLibelle)", systemImage: first.statut.symbole)
                }
            } else {
                Label("Kargo · Aucun colis", systemImage: "shippingbox.fill")
            }
        }
        .widgetURL(deepLink(pour: first?.id))
    }
}
