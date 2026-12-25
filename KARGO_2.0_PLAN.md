# Kargo 2.0 — Architecture autonome & étude CloudKit

## Objectif atteint
Kargo 2.0 fonctionne intégralement sur iPhone et iPad **sans mini-PC ni serveur personnel obligatoire**. Toutes les données existantes des utilisateurs Kargo 1.x sont conservées automatiquement à la mise à jour, et le serveur personnel reste réactivable à tout moment comme option héritée dans **Réglages › Avancé**.

## Bilan technique Kargo 2.0
- [x] **Moteur local des 73 transporteurs (`App/DirectTrackingEngine.swift`)** : couverture complète du catalogue (suivi direct public pour La Poste/Colissimo, Chronopost, Mondial Relay, Cainiao/AliExpress, DHL, PostNL, La Poste Suisse, Correos, PostNord, Bpost, Canada Post, Australia Post, UPS/FedEx/GLS/DPD/Colis Privé/Vinted Go, plus clé API officielle La Poste Suivi v2 et relais universel 17TRACK API v2.2 depuis le Trousseau iOS).
- [x] **Suivi livreur en direct honnête (`Shared/Colis.swift` · `SuiviLivreur`)** : extraction des arrêts restants, créneaux horaires, coordonnées GPS uniquement lorsque fournies par le transporteur (zéro GPS inventé), actualisation automatique toutes les 90 s sur les colis en livraison, marqueur livreur dédié sur la carte, et lien 1-tap vers la carte livreur officielle du transporteur.
- [x] **Géocodeur local (`App/LocalGeocoder.swift`)** : 62 hubs logistiques intégrés + Apple `CLGeocoder` + Nominatim (OpenStreetMap) avec cache disque local.
- [x] **Gmail OAuth 2.0 PKCE + collage manuel (`App/GmailOAuthService.swift`, `App/GmailEmailParser.swift`)** : authentification directe via `ASWebAuthenticationSession` en lecture seule (`gmail.readonly`, zéro secret client embarqué, jetons dans le Trousseau iOS) + import immédiat sans OAuth par collage d'e-mail ou de SMS, sans présélection automatique.
- [x] **Moteur IA local + Gemini facultatif (`App/LocalAIPredictionEngine.swift`)** : prédiction déterministe hors ligne calibrée sur l'historique réel de livraisons, jours fériés français et progression, enrichissable par Gemini via clé personnelle dans le Trousseau iOS.
- [x] **Page d'accueil unifiée sans catégories (`App/ColisListView.swift`)** : liste unique de tous les colis non archivés avec tri intelligent par priorité (incidents > livraison en cours > retrait relais urgent/PIN > retours/rétractation > transit > livrés récents).
- [x] **Confidentialité, widgets, Live Activities & preuves** : masquage du code PIN par défaut sur l'écran verrouillé (`KargoReglagesPartages.masquerPinVerrouille = true`), preuves typées (`.photoPersonnelle`, `.evenementTransporteur`, `.documentOfficiel`), confirmations de suppression, cibles tactiles ≥ 44 pt et contraste corrigé en mode sombre.
- [x] **CI rapide sans captures simulateur lentes (`.github/workflows/build.yml`)** : compilation Release IPA + vérifications structurelles + `scripts/validate-source.py` + suite de tests unitaires `KargoTests` + publication automatique SideStore sur `main`.

## Étude d'intégration CloudKit facultative (compatibilité SideStore)
### Contrainte SideStore / compte Apple gratuit
Sur iOS, l'entitlement `com.apple.developer.icloud-services` (`CloudKit`) n'est pas autorisé sur les profils de provisionnement gratuits (7 jours) utilisés par SideStore / AltStore. L'inclusion statique de cet entitlement dans `App/Kargo.entitlements` provoque l'échec d'installation ou un crash au lancement lors de la re-signature par SideStore.

### Décision d'architecture retenue (`App/CloudSyncService.swift`)
1. **Build SideStore (par défaut)** : `KargoCloudKitEnabled = false` dans `App/Info.plist`, aucun entitlement CloudKit forcé → installation SideStore 100 % fiable et zéro crash.
2. **Build signé avec compte Apple Developer payant** : passer `KargoCloudKitEnabled = true` et ajouter le container `iCloud.com.rayanslm.kargo` dans les entitlements active instantanément la synchronisation `CKDatabase.private` (fusion par `derniereMaj` + tombstones de suppression + upload/download des preuves en `CKAsset`).
3. **Alternative universelle immédiate (compatible SideStore)** : **Sauvegarde portable JSON v2** (`SauvegardePortableKargo`) exportant et important les colis, l'historique et les photos de preuves encodées en base64 entre iPhone et iPad (avec rétrocompatibilité v1).
