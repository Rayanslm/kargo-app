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
                HStack(spacing: 12) {
                    Image(systemName: icone)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(s.statut.couleur, in: .rect(cornerRadius: 11, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.nom)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text("\(s.transporteurNom) · \(s.statutLibelle)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    if let pin {
                        Label(pin, systemImage: "lock.open.fill")
                            .font(.caption.monospaced().weight(.bold))
                            .foregroundStyle(s.statut.couleur)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(s.statut.couleur.opacity(0.14), in: .capsule)
                    } else if let ia = s.etaIA, !ia.isEmpty {
                        Label(ia, systemImage: "sparkles")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .foregroundStyle(s.statut.couleur)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(s.statut.couleur.opacity(0.14), in: .capsule)
                    } else if !s.etaTexte.isEmpty {
                        Text(s.etaTexte)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(s.statut.couleur)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(s.statut.couleur.opacity(0.14), in: .capsule)
                            .lineLimit(1)
                    }
                }

                ProgressView(value: max(prog, 0.05))
                    .tint(Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.36, green: 0.56, blue: 1.00, alpha: 1) : UIColor(red: 0.11, green: 0.31, blue: 0.85, alpha: 1) }))

                HStack {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(s.lieuActuel.isEmpty ? a.numeroSuivi : s.lieuActuel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Text("\(pct) %")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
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
                            .tint(Color(red: 0.36, green: 0.56, blue: 1.00))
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
                Text("\(pct)%")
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
