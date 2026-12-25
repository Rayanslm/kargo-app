import CloudKit
import Foundation

/// Format de sauvegarde portable Kargo 2.0 (v2) : colis + tombstones + preuves locales encodées,
/// partageable via Fichiers, iCloud Drive ou AirDrop même sans entitlement CloudKit payant (SideStore).
struct KargoBackupBundle: Codable {
    var version: Int = 2
    var exportedAt: Date = Date()
    var parcels: [Colis]
    var tombstones: [String: String] = [:]
    var proofsBase64: [String: String] = [:]
}

enum CloudSyncDiagnostic: Equatable {
    case actif
    case desactiveParUtilisateur
    case nonDisponibleSideStore
    case iCloudNonConnecte

    var libelle: String {
        switch self {
        case .actif: return "CloudKit actif"
        case .desactiveParUtilisateur: return "Désactivé"
        case .nonDisponibleSideStore: return "Indisponible sur compte Apple gratuit (SideStore)"
        case .iCloudNonConnecte: return "Aucun compte iCloud actif"
        }
    }
}

enum CloudSyncError: LocalizedError {
    case nonDisponibleSurCeBuild
    case iCloudNonConnecte
    case formatSauvegardeInvalide

    var errorDescription: String? {
        switch self {
        case .nonDisponibleSurCeBuild:
            return "CloudKit nécessite une signature Apple Developer payante. Sur SideStore gratuit, utilise la sauvegarde portable Fichiers / iCloud Drive."
        case .iCloudNonConnecte:
            return "Connecte un compte iCloud dans Réglages iOS pour synchroniser avec CloudKit."
        case .formatSauvegardeInvalide:
            return "Fichier de sauvegarde Kargo non reconnu."
        }
    }
}

/// Service de synchronisation CloudKit facultative + sauvegarde/restauration portable v2/v1.
/// N'appelle jamais `CKContainer` si `KargoCloudKitEnabled` n'est pas explicitement activé dans Info.plist,
/// garantissant zéro crash et zéro refus d'entitlement sur SideStore (compte Apple gratuit).
actor CloudSyncService {
    static let shared = CloudSyncService()

    nonisolated static let enabledKey = "kargo_cloudkit_sync_enabled_v1"
    nonisolated static let lastSyncKey = "kargo_cloudkit_last_sync_v1"

    private static let parcelRecordType = "KargoParcel"
    private static let tombstoneRecordType = "KargoTombstone"

    /// Vrai uniquement si l'IPA a été compilée avec l'entitlement CloudKit (compte développeur payant).
    nonisolated static var cloudKitDisponibleDansBuild: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "KargoCloudKitEnabled") as? Bool) == true
    }

    nonisolated static var estActiveParUtilisateur: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    nonisolated static func diagnostic() -> CloudSyncDiagnostic {
        guard cloudKitDisponibleDansBuild else { return .nonDisponibleSideStore }
        guard estActiveParUtilisateur else { return .desactiveParUtilisateur }
        guard FileManager.default.ubiquityIdentityToken != nil else { return .iCloudNonConnecte }
        return .actif
    }

    // MARK: - Sauvegarde portable JSON v2 (100 % compatible SideStore + rétrocompatible v1)

    nonisolated static func creerSauvegardePortable(
        colis: [Colis],
        tombstones: [String: String],
        inclurePreuves: Bool = true
    ) throws -> Data {
        let reels = colis.filter { !$0.estDemo }
        var proofs: [String: String] = [:]
        if inclurePreuves {
            for c in reels {
                if let nom = c.preuveDepotFichier, !nom.isEmpty,
                   let data = PreuveDepotStorage.lireData(nomFichier: nom) {
                    proofs[nom] = data.base64EncodedString()
                }
                if let podNom = c.photoTransporteur?.fichierLocal, !podNom.isEmpty,
                   let data = PreuveDepotStorage.lireData(nomFichier: podNom) {
                    proofs[podNom] = data.base64EncodedString()
                }
            }
        }
        let bundle = KargoBackupBundle(
            version: 2,
            exportedAt: Date(),
            parcels: reels,
            tombstones: tombstones,
            proofsBase64: proofs
        )
        return try TrackingClient.isoEncoder().encode(bundle)
    }

    /// Lit indifféremment une sauvegarde v2 (`KargoBackupBundle`) ou un ancien export v1 (`[Colis]`).
    nonisolated static func decoderSauvegardePortable(_ data: Data) throws -> KargoBackupBundle {
        let decoder = TrackingClient.isoDecoder()
        if let v2 = try? decoder.decode(KargoBackupBundle.self, from: data) {
            return v2
        }
        if let v1 = try? decoder.decode([Colis].self, from: data) {
            return KargoBackupBundle(version: 1, exportedAt: Date(), parcels: v1, tombstones: [:], proofsBase64: [:])
        }
        if let v1Plain = try? JSONDecoder().decode([Colis].self, from: data) {
            return KargoBackupBundle(version: 1, exportedAt: Date(), parcels: v1Plain, tombstones: [:], proofsBase64: [:])
        }
        throw CloudSyncError.formatSauvegardeInvalide
    }

    // MARK: - CloudKit facultatif (base privée chiffrée, last-write-wins)

    func synchroniserAvecCloudKit(
        colisLocaux: [Colis],
        tombstonesLocaux: [String: String]
    ) async throws -> (parcels: [Colis], tombstones: [String: String]) {
        guard Self.cloudKitDisponibleDansBuild else {
            throw CloudSyncError.nonDisponibleSurCeBuild
        }
        let container = CKContainer.default()
        let status = try await container.accountStatus()
        guard status == .available else {
            throw CloudSyncError.iCloudNonConnecte
        }

        let db = container.privateCloudDatabase
        let isoEncoder = TrackingClient.isoEncoder()
        let isoDecoder = TrackingClient.isoDecoder()

        // 1) Récupérer les tombstones distants
        var mergedTombstones = tombstonesLocaux
        let tombQuery = CKQuery(recordType: Self.tombstoneRecordType, predicate: NSPredicate(value: true))
        if let (matchResults, _) = try? await db.records(matching: tombQuery) {
            for (_, res) in matchResults {
                if case .success(let rec) = res,
                   let deletedAt = rec["deletedAt"] as? String {
                    let key = rec.recordID.recordName.uppercased()
                    if let existing = mergedTombstones[key] {
                        if TrackingClient.parseDate(deletedAt) > TrackingClient.parseDate(existing) {
                            mergedTombstones[key] = deletedAt
                        }
                    } else {
                        mergedTombstones[key] = deletedAt
                    }
                }
            }
        }

        // 2) Récupérer les colis distants
        var byId: [String: Colis] = [:]
        let parcelQuery = CKQuery(recordType: Self.parcelRecordType, predicate: NSPredicate(value: true))
        if let (matchResults, _) = try? await db.records(matching: parcelQuery) {
            for (_, res) in matchResults {
                if case .success(let rec) = res,
                   let payload = rec["payload"] as? Data,
                   let distant = try? isoDecoder.decode(Colis.self, from: payload) {
                    let uid = distant.id.uuidString.uppercased()
                    if let delTs = mergedTombstones[uid], TrackingClient.parseDate(delTs) >= distant.derniereMaj {
                        continue
                    }
                    byId[uid] = distant
                }
            }
        }

        // 3) Fusionner avec les colis locaux (last-write-wins sur derniereMaj)
        var recordsToSave: [CKRecord] = []
        for local in colisLocaux where !local.estDemo {
            let uid = local.id.uuidString.uppercased()
            if let delTs = mergedTombstones[uid], TrackingClient.parseDate(delTs) >= local.derniereMaj {
                continue
            }
            if let distant = byId[uid], distant.derniereMaj > local.derniereMaj {
                continue
            }
            byId[uid] = local
            if let encoded = try? isoEncoder.encode(local) {
                let rec = CKRecord(recordType: Self.parcelRecordType, recordID: CKRecord.ID(recordName: uid))
                rec["payload"] = encoded as CKRecordValue
                rec["updatedAt"] = local.derniereMaj as CKRecordValue
                recordsToSave.append(rec)
            }
        }

        for (uid, ts) in mergedTombstones {
            let rec = CKRecord(recordType: Self.tombstoneRecordType, recordID: CKRecord.ID(recordName: uid))
            rec["deletedAt"] = ts as CKRecordValue
            recordsToSave.append(rec)
        }

        if !recordsToSave.isEmpty {
            _ = try? await db.modifyRecords(saving: recordsToSave, deleting: [], savePolicy: .changedKeys)
        }

        UserDefaults.standard.set(Date(), forKey: Self.lastSyncKey)
        let merged = Array(byId.values).sorted { $0.derniereMaj > $1.derniereMaj }
        return (merged, mergedTombstones)
    }
}
