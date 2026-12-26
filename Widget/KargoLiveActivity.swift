import WidgetKit
import SwiftUI
import ActivityKit

struct KargoLiveActivity: Widget {
    private static func safeProgress(_ value: Double) -> Double {
        guard value.isFinite else { return 0.05 }
        return min(max(value, 0.0), 1.0)
    }

    private static func safePercent(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return Int((min(max(value, 0.0), 1.0) * 100.0).rounded())
    }

    private static func pinVisible(_ code: String?) -> String? {
        guard !KargoReglagesPartages.masquerPinVerrouille else { return nil }
        guard let c = code?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty else { return nil }
        return c
    }

    private static func icone(pour state: KargoActivityAttributes.ContentState) -> String {
        let s = state.symbole.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? state.statut.symbole : s
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: KargoActivityAttributes.self) { context in
            let a = context.attributes
            let s = context.state
            let pin = Self.pinVisible(s.codeRetrait)
            let prog = Self.safeProgress(s.progression)
            let pct = Self.safePercent(s.progression)
            let icone = Self.icone(pour: s)
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 11) {
                    Image(systemName: icone)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(s.statut.couleur, in: .rect(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(s.nom)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .minimumScaleFactor(0.86)
                        Text("\(s.transporteurNom) · \(s.statutLibelle)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .minimumScaleFactor(0.86)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                ProgressView(value: max(prog, 0.05))
                    .tint(s.statut.couleur)

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(s.lieuActuel.isEmpty ? a.numeroSuivi : s.lieuActuel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    Text("\(pct) %")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if let pin {
                    Label(pin, systemImage: "lock.open.fill")
                        .font(.caption.monospaced().weight(.bold))
                        .foregroundStyle(s.statut.couleur)
                } else if let ia = s.etaIA, !ia.isEmpty {
                    Label(ia, systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(s.statut.couleur)
                        .lineLimit(2)
                } else if !s.etaTexte.isEmpty {
                    Label(s.etaTexte, systemImage: "calendar")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(s.statut.couleur)
                        .lineLimit(2)
                }
            }
            .padding(14)
            .widgetURL(URL(string: "kargo://colis/\(a.colisId)"))
            .activityBackgroundTint(Color(.secondarySystemGroupedBackground).opacity(0.88))
        } dynamicIsland: { context in
            let a = context.attributes
            let s = context.state
            let pin = Self.pinVisible(s.codeRetrait)
            let prog = Self.safeProgress(s.progression)
            let pct = Self.safePercent(s.progression)
            let icone = Self.icone(pour: s)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: icone)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(s.statut.couleur)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("\(pct) %")
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(s.statut.couleur)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 1) {
                        Text(s.nom).font(.headline).lineLimit(1)
                        Text("\(s.transporteurNom) · \(s.statutLibelle)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        ProgressView(value: max(prog, 0.05))
                            .tint(s.statut.couleur)
                        HStack {
                            Text(s.lieuActuel.isEmpty ? a.numeroSuivi : s.lieuActuel)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            if let pin {
                                Label(pin, systemImage: "lock.open.fill")
                                    .font(.caption2.monospaced().weight(.bold))
                                    .foregroundStyle(s.statut.couleur)
                            } else if let ia = s.etaIA, !ia.isEmpty {
                                Label(ia, systemImage: "sparkles")
                                    .font(.caption2.weight(.semibold))
                                    .lineLimit(1)
                                    .foregroundStyle(s.statut.couleur)
                            } else if !s.etaTexte.isEmpty {
                                Text(s.etaTexte)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(s.statut.couleur)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            } compactLeading: {
                Image(systemName: icone)
                    .foregroundStyle(s.statut.couleur)
            } compactTrailing: {
                Text(s.statut == .outForDelivery ? "Livr." : (s.statut == .exception ? "Alerte" : "\(pct)%"))
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(s.statut.couleur)
            } minimal: {
                Image(systemName: icone)
                    .foregroundStyle(s.statut.couleur)
            }
            .widgetURL(URL(string: "kargo://colis/\(a.colisId)"))
            .keylineTint(s.statut.couleur)
        }
    }
}
