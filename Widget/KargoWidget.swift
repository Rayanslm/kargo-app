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
                        lieu: "Paris",
                        eta: "Avant 18h"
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
                .containerBackground(for: .widget) {
                    LinearGradient(
                        colors: [
                            Color(red: 0.06, green: 0.14, blue: 0.34),
                            Color(red: 0.11, green: 0.25, blue: 0.62)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
        }
        .configurationDisplayName("Suivi Kargo")
        .description("Tes prochains colis et leur progression en un coup d'œil.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

struct KargoWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: KargoTimelineEntry

    var body: some View {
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

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Kargo", systemImage: "shippingbox.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.88))
                Spacer()
                if entry.snapshot.nbActifs > 0 {
                    Text("\(entry.snapshot.nbActifs)")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.white.opacity(0.18), in: .capsule)
                        .foregroundStyle(.white)
                }
            }

            if let first = entry.snapshot.items.first {
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Image(systemName: first.statut.symbole)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(first.statut.couleur)
                    Text(first.statutLibelle)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                }
                Text(first.nom)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                ProgressView(value: first.progression)
                    .tint(first.statut.couleur)
                    .background(.white.opacity(0.22), in: .capsule)
                Text(first.eta.isEmpty ? first.lieu : first.eta)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
            } else {
                Spacer()
                Text("Aucun colis en cours")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                Text("Ouvre Kargo pour synchroniser Gmail")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.65))
                Spacer()
            }
        }
        .widgetURL(URL(string: "kargo://colis"))
    }

    private var mediumView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Kargo · Colis actifs", systemImage: "shippingbox.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Text("\(entry.snapshot.nbActifs) en cours")
                    .font(.caption2.weight(.medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.75))
            }

            if entry.snapshot.items.isEmpty {
                Spacer()
                HStack {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.white.opacity(0.7))
                    Text("Tous tes colis sont livrés ou aucun suivi actif.")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.82))
                }
                Spacer()
            } else {
                ForEach(entry.snapshot.items.prefix(3)) { item in
                    HStack(spacing: 10) {
                        Image(systemName: item.symbole)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(item.statut.couleur.opacity(0.35), in: .rect(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(item.nom)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Spacer()
                                Text(item.eta.isEmpty ? item.statutLibelle : item.eta)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.8))
                                    .lineLimit(1)
                            }
                            ProgressView(value: item.progression)
                                .tint(item.statut.couleur)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .widgetURL(URL(string: "kargo://colis"))
    }

    private var rectAccessoryView: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let first = entry.snapshot.items.first {
                HStack(spacing: 4) {
                    Image(systemName: first.statut.symbole)
                    Text(first.nom).font(.headline).lineLimit(1)
                }
                ProgressView(value: first.progression)
                Text("\(first.statutLibelle) · \(first.eta.isEmpty ? first.lieu : first.eta)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "shippingbox.fill")
                    Text("Kargo").font(.headline)
                }
                Text("Aucun colis en cours").font(.caption)
            }
        }
    }

    private var circAccessoryView: some View {
        ZStack {
            if let first = entry.snapshot.items.first {
                Gauge(value: first.progression) {
                    Image(systemName: "shippingbox.fill")
                }
                .gaugeStyle(.accessoryCircular)
            } else {
                Image(systemName: "shippingbox")
                    .font(.title3)
            }
        }
    }
}
