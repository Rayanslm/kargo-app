# Kargo 2.0 — plan de migration autonome

## Objectif
Faire de Kargo une application iOS/iPadOS autonome : les colis, l'historique, les préférences et les preuves restent stockés localement sur l'appareil. Aucun mini-PC ni serveur personnel ne doit être nécessaire au démarrage ou à l'utilisation quotidienne.

## État de départ vérifié
- Application native SwiftUI, cible iOS 26, iPhone et iPad.
- Données colis déjà persistées localement en JSON dans le répertoire Documents.
- Widgets et Live Activities alimentés par un snapshot partagé via App Group.
- Le démarrage de l'application appelle actuellement la vérification du serveur.
- Le stockage multi-appareils, la synchronisation des colis, les preuves, le statut Gmail, le watcher, les clés API et une partie du géocodage passent par le backend personnel.
- Le backend Python expose le suivi transporteurs, Gmail, prédictions IA, géocodage et synchronisation.
- La branche main contient déjà les lots de stabilité « sprint nocturne » A et B ; ils doivent être conservés.

## Principes non négociables
1. Ne pas supprimer ni réécrire les fonctionnalités existantes avant d'avoir identifié leurs dépendances.
2. Ne pas modifier la branche main pendant le chantier 2.0.
3. Ne jamais effacer les données existantes ; prévoir migration, export et sauvegarde avant toute évolution du modèle.
4. L'application doit démarrer et afficher les colis sans réseau et sans serveur personnel.
5. Les fonctions nécessitant Internet doivent indiquer clairement leur état et ne jamais bloquer le suivi local.
6. Synchronisation iPhone/iPad facultative, avec CloudKit uniquement après validation de la stratégie et des capacités de compte.
7. Respecter les limites iOS en arrière-plan : aucune promesse de surveillance continue lorsque l'app est fermée.

## Avancement du chantier (branche release/kargo-2.0)
- [x] Création de la branche isolée `release/kargo-2.0` ; `main` n'a pas été modifiée.
- [x] Le démarrage et le retour au premier plan ne lancent plus de requête automatique vers le mini-PC.
- [x] Ajout d'un mode serveur personnel désactivé par défaut, réactivable dans Réglages pour compatibilité temporaire.
- [x] Les colis et preuves ajoutés restent stockés localement ; les envois/lectures de preuves et la synchronisation serveur sont désactivés en mode local.
- [x] Les fonctions Gmail IMAP et prédictions Gemini côté mini-PC sont explicitement signalées comme indisponibles en mode local, en attendant leur remplacement.
- [ ] Suivi direct des transporteurs, Gmail OAuth, synchronisation CloudKit et tests sur appareils réels : non réalisés à ce stade.
- [ ] Compilation IPA de cette branche : pas encore confirmée par GitHub Actions.

**Limite actuelle du premier incrément :** en mode local, le suivi en direct des colis n'est pas encore implémenté pour la majorité des transporteurs. L'application conserve et affiche les données, mais le bouton d'actualisation ne doit pas être présenté comme un suivi live tant que le lot transporteurs n'est pas terminé.

## Lots de réalisation

### Lot 0 — audit et sécurisation
- Cartographier chaque appel réseau et chaque fonctionnalité dépendante du backend.
- Identifier les modèles, formats persistés, migrations, secrets et flux d'authentification.
- Établir une base de tests de non-régression et vérifier les lots A/B déjà intégrés.
- Conserver le backend et les données actuelles pendant toute la transition.

### Lot 1 — cœur local
- Séparer le domaine colis du client réseau.
- Introduire des protocoles de stockage et de suivi testables.
- Garantir lancement, consultation, ajout, modification, archivage et export hors ligne.
- Renforcer les écritures atomiques, sauvegardes et migrations de données.

### Lot 2 — suivi transporteurs sans serveur personnel
- Déplacer dans l'app les règles de normalisation et de détection déjà portables.
- Interroger directement les sources officielles ou fournisseurs autorisés lorsque c'est possible.
- Documenter les transporteurs nécessitant une API tierce ou un accès serveur ; ne pas simuler de résultat.
- Conserver les 73 transporteurs connus comme catalogue, sans promettre une API directe pour chacun.

### Lot 3 — Gmail indépendant
- Remplacer le relais IMAP personnel par OAuth Google côté application, avec flux conforme aux exigences Google.
- Stocker les jetons dans le Trousseau iOS.
- Prévoir import manuel et gestion des erreurs/permissions.
- Ne pas embarquer de secret client confidentiel dans l'app.

### Lot 4 — synchronisation iPhone/iPad
- Proposer une synchronisation CloudKit privée facultative.
- Gérer conflits, suppressions, pièces jointes et reprise après perte réseau.
- Conserver un mode strictement local si iCloud est désactivé.

### Lot 5 — IA, notifications et finition
- Évaluer une prédiction locale simple et explicable ; les modèles cloud restent optionnels.
- Maintenir les notifications locales et les widgets/Live Activities.
- Rendre les rafraîchissements en arrière-plan opportunistes et transparents.
- Vérifier accessibilité, confidentialité, performances et interface iPhone/iPad.

## Critères d'acceptation 2.0
- Démarrage sans mini-PC, sans réseau local et sans Tailscale.
- Toutes les données locales existantes sont conservées après mise à jour.
- Ajout/modification/suppression/archivage/export fonctionnent hors ligne.
- Aucune vue essentielle ne dépend de la disponibilité du backend.
- Gmail et chaque fournisseur externe affichent clairement les permissions et erreurs.
- Tests unitaires et UI couvrent les parcours critiques ; IPA générée par CI avant publication.
- La version 1.x reste disponible tant que la 2.0 n'a pas passé les tests.

## Risques à traiter
- Les transporteurs n'exposent pas tous une API publique stable.
- OAuth Gmail et certaines APIs nécessitent une configuration Google valide et une revue éventuelle.
- iOS limite l'exécution périodique en arrière-plan.
- CloudKit exige une stratégie de conflits et une validation sur les appareils réels.
