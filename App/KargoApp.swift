import SwiftUI
import UserNotifications
import BackgroundTasks
import AppIntents
import LocalAuthentication

extension Notification.Name {
    static let kargoOpenParcel = Notification.Name("kargoOpenParcel")
    static let kargoOpenMap = Notification.Name("kargoOpenMap")
    static let kargoReturnHome = Notification.Name("kargoReturnHome")
}

enum KargoRuntime {
    /// Vrai uniquement lors des tests UI automatisés sur simulateur CI (jamais sur un vrai iPhone).
    static var estModeUITest: Bool {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--uitest") || args.contains("--ui-testing") || args.contains("-UITesting") {
            return true
        }
        return ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }
}

final class KargoAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static var pendingParcelId: UUID?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        if KargoRuntime.estModeUITest {
            UIView.setAnimationsEnabled(false)
        }
        UNUserNotificationCenter.current().delegate = self
        enregistrerTacheArrierePlan()
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo
        if let idStr = userInfo["colisId"] as? String, let uuid = UUID(uuidString: idStr) {
            await MainActor.run {
                KargoAppDelegate.pendingParcelId = uuid
                NotificationCenter.default.post(name: .kargoOpenParcel, object: uuid)
            }
        }
    }

    private func enregistrerTacheArrierePlan() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: KargoApp.refreshTaskIdentifier,
            using: nil
        ) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            KargoApp.planifierRefreshArrierePlan()
            final class RefreshCompletionBox: @unchecked Sendable {
                private let lock = NSLock()
                private var expired = false
                private var completed = false
                private let task: BGAppRefreshTask

                init(task: BGAppRefreshTask) { self.task = task }

                func markExpired() {
                    var shouldComplete = false
                    lock.lock()
                    expired = true
                    if !completed {
                        completed = true
                        shouldComplete = true
                    }
                    lock.unlock()
                    if shouldComplete {
                        task.setTaskCompleted(success: false)
                    }
                }

                func finish(cancelled: Bool) {
                    var shouldComplete = false
                    var success = false
                    lock.lock()
                    if !completed {
                        completed = true
                        shouldComplete = true
                        success = !expired && !cancelled
                    }
                    lock.unlock()
                    if shouldComplete {
                        task.setTaskCompleted(success: success)
                    }
                }
            }
            let completion = RefreshCompletionBox(task: refreshTask)
            let work = Task { @MainActor in
                let store = KargoStore.shared
                await store.rafraichirTout(silencieux: true)
                completion.finish(cancelled: Task.isCancelled)
            }
            refreshTask.expirationHandler = {
                work.cancel()
                completion.markExpired()
            }
        }
    }
}

@main
struct KargoApp: App {
    static let refreshTaskIdentifier = "com.rayanslm.kargo.refresh"

    @UIApplicationDelegateAdaptor(KargoAppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = KargoStore.shared
    @AppStorage(KargoAccent.key) private var accentRaw = KargoAccent.monochrome.rawValue
    @AppStorage("kargo_accent_migration_color_refresh_v1") private var accentMigration125 = false
    @AppStorage("kargo_accent_migration_32") private var accentMigration32 = false
    @AppStorage(KargoApparence.key) private var apparenceRaw = KargoApparence.systeme.rawValue
    @AppStorage("kargo_onboarding_done_v1") private var onboardingDone = false
    @AppStorage("kargo_app_lock_face_id_v1") private var verrouillageFaceID = false
    @State private var afficherOnboarding = false
    @State private var appVerrouille = UserDefaults.standard.bool(forKey: "kargo_app_lock_face_id_v1")
    @State private var authentificationEnCours = false

    private var accent: KargoAccent {
        KargoAccent(rawValue: accentRaw) ?? .monochrome
    }

    private var apparence: KargoApparence {
        KargoApparence(rawValue: apparenceRaw) ?? .systeme
    }

    /// Flag interne uniquement utilisé par KargoUITests pour valider Clair et Sombre en CI.
    private var colorSchemeEffectif: ColorScheme? {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "--force-appearance"), i + 1 < args.count {
            switch args[i + 1].lowercased() {
            case "dark", "sombre": return .dark
            case "light", "clair": return .light
            default: break
            }
        }
        return apparence.colorScheme
    }

    private func authentifierFaceID() {
        guard verrouillageFaceID else { appVerrouille = false; return }
        let contexte = LAContext()
        var erreur: NSError?
        guard contexte.canEvaluatePolicy(.deviceOwnerAuthentication, error: &erreur) else {
            appVerrouille = true
            return
        }
        authentificationEnCours = true
        Task { @MainActor in
            do {
                let valide = try await contexte.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Déverrouiller Kargo pour accéder à tes colis.")
                appVerrouille = !valide
            } catch {
                appVerrouille = true
            }
            authentificationEnCours = false
        }
    }

    private var ecranVerrouillage: some View {
        ZStack {
            KargoGlassBackground().ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "faceid")
                    .font(.system(size: 54, weight: .light))
                    .foregroundStyle(KargoPalette.accent)
                Text("Kargo est verrouillé")
                    .font(.title2.weight(.bold))
                Text("Authentifie-toi avec Face ID ou le code de ton iPhone pour consulter tes colis.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
                Button { authentifierFaceID() } label: {
                    if authentificationEnCours { ProgressView().frame(maxWidth: .infinity) }
                    else { Label("Déverrouiller", systemImage: "lock.open.fill").frame(maxWidth: .infinity) }
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .disabled(authentificationEnCours)
                .frame(maxWidth: 260)
            }
            .padding(28)
        }
        .transition(.opacity)
    }

    static func planifierRefreshArrierePlan() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                RacineView()
                    .environment(store)
                    .preferredColorScheme(colorSchemeEffectif)
                if appVerrouille { ecranVerrouillage.zIndex(10) }
            }
                .fullScreenCover(isPresented: $afficherOnboarding) {
                    OnboardingView()
                        .tint(KargoPalette.accent)
                        .preferredColorScheme(colorSchemeEffectif)
                }
                .task {
                    KargoWatchConnectivityManager.shared.activer()
                    // Migration visuelle : remplacer l'ancien accent monochrome par Océan.
                    // L'utilisateur peut ensuite choisir librement une autre palette dans Réglages.
                    if !accentMigration125 {
                        if accentRaw == KargoAccent.monochrome.rawValue {
                            accentRaw = KargoAccent.ocean.rawValue
                        }
                        accentMigration125 = true
                    }
                    if !accentMigration32 {
                        if accentRaw == KargoAccent.ocean.rawValue || accentRaw == KargoAccent.cobalt.rawValue {
                            accentRaw = KargoAccent.monochrome.rawValue
                        }
                        accentMigration32 = true
                    }
                    if verrouillageFaceID { authentifierFaceID() }
                    KargoShortcutsProvider.updateAppShortcutParameters()
                    if !onboardingDone && !ProcessInfo.processInfo.arguments.contains("--screenshot-tab") && !ProcessInfo.processInfo.arguments.contains("--uitest") {
                        afficherOnboarding = true
                    }
                    // Kargo 2.0 : l'ouverture ne dépend plus du mini-PC.
                    // Les données locales sont chargées par KargoStore avant tout accès réseau.
                    if let pending = KargoAppDelegate.pendingParcelId {
                        store.colisSelectionnePourDetail = pending
                        KargoAppDelegate.pendingParcelId = nil
                    }
                    await LiveActivityManager.shared.synchroniserAutoActivation(colis: store.colis)
                    await store.synchroniserGmailSilencieusementSiConnecte()
                    for colis in store.colis { await NotificationsManager.shared.programmerAlerteBlocage(colis: colis) }
                    if UserDefaults.standard.bool(forKey: "kargo_rappels_proximite_v1") {
                        _ = KargoLocationManager.shared.configurerRappelsProximite(colis: store.colis, actif: true)
                    }
                }
                .onChange(of: verrouillageFaceID) { _, active in
                    if active {
                        appVerrouille = true
                        authentifierFaceID()
                    } else {
                        appVerrouille = false
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .kargoOpenParcel)) { note in
                    if let uuid = note.object as? UUID {
                        store.colisSelectionnePourDetail = uuid
                        KargoAppDelegate.pendingParcelId = nil
                    }
                }
                .onOpenURL { url in
                    guard url.scheme?.lowercased() == "kargo" else { return }
                    switch url.host?.lowercased() {
                    case "colis":
                        let idStr = url.lastPathComponent
                        if let uuid = UUID(uuidString: idStr) {
                            store.colisSelectionnePourDetail = uuid
                        }
                    case "guichet":
                        let idStr = url.lastPathComponent
                        if let uuid = UUID(uuidString: idStr) {
                            store.colisSelectionnePourGuichet = uuid
                        }
                    case "import-email":
                        _ = store.traiterDeepLinkImportEmail(url, pressePapiers: UIPasteboard.general.string)
                    case "import-shared":
                        let defaults = UserDefaults(suiteName: WidgetSnapshot.appGroupActif() ?? WidgetSnapshot.baseAppGroup)
                        let contenu = defaults?.string(forKey: "kargo_share_import_pending")
                        defaults?.removeObject(forKey: "kargo_share_import_pending")
                        if let contenu {
                            _ = store.traiterDeepLinkImportEmail(URL(string: "kargo://import-email")!, pressePapiers: contenu)
                        }
                    default:
                        break
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background {
                        if verrouillageFaceID { appVerrouille = true }
                        store.flusherSauvegarde()
                        Self.planifierRefreshArrierePlan()
                    } else if phase == .active {
                        if verrouillageFaceID && appVerrouille { authentifierFaceID() }
                        LiveActivityManager.shared.rafraichirEtat()
                        Task {
                            await LiveActivityManager.shared.synchroniserAutoActivation(colis: store.colis)
                            await store.synchroniserGmailSilencieusementSiConnecte()
                            for colis in store.colis { await NotificationsManager.shared.programmerAlerteBlocage(colis: colis) }
                            if UserDefaults.standard.bool(forKey: "kargo_rappels_proximite_v1") {
                                _ = KargoLocationManager.shared.configurerRappelsProximite(colis: store.colis, actif: true)
                            }
                        }
                    }
                }
        }
    }
}
