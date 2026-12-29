import Foundation
import Combine
import UserNotifications

// MARK: - AutoSwitchEvent
// Journal des événements AutoSwitch pour traçabilité.

struct AutoSwitchEvent: Identifiable {
    let id = UUID()
    let date: Date
    let profileName: String
    let ssid: String
    let success: Bool
    let errorMessage: String?
}

// MARK: - AutoSwitchNotifier

/// Notifications macOS. `.silent` évite toute demande d'autorisation pendant les tests.
struct AutoSwitchNotifier: Sendable {
    var requestAuthorization: @Sendable () async -> Void
    var send: @Sendable (_ title: String, _ body: String) async -> Void

    static let silent = AutoSwitchNotifier(requestAuthorization: {}, send: { _, _ in })

    static let live = AutoSwitchNotifier(
        requestAuthorization: {
            do {
                let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                ResoLogger.autoswitch.debug("Notifications \(granted ? "autorisées" : "refusées")")
            } catch {
                ResoLogger.autoswitch.debug("Notifications non disponibles : \(error.localizedDescription)")
            }
        },
        send: { title, body in
            let center = UNUserNotificationCenter.current()
            guard await center.notificationSettings().authorizationStatus == .authorized else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            do {
                try await center.add(UNNotificationRequest(
                    identifier: "autoswitch-\(UUID().uuidString)", content: content, trigger: nil))
            } catch {
                ResoLogger.autoswitch.debug("Envoi de la notification impossible : \(error.localizedDescription)")
            }
        }
    )
}

// MARK: - AutoSwitchService
// Surveille les changements de SSID via NetworkService et applique automatiquement
// le profil correspondant. Supporte :
// - Priorité entre profils (champ priority sur le profil, le plus bas gagne)
// - Pattern matching sur les SSIDs (wildcard * en fin de chaîne)
// - Notification macOS native quand un profil est appliqué
// - Cooldown intelligent par SSID (pas global)
// - Profil de déconnexion (appliqué quand le Wi-Fi se déconnecte)

@MainActor
final class AutoSwitchService: ObservableObject {

    // MARK: - Published state

    @Published var isEnabled: Bool = true {
        didSet { saveEnabledState() }
    }
    @Published var notificationsEnabled: Bool = true {
        didSet { defaults.set(notificationsEnabled, forKey: Self.notificationsKey) }
    }
    @Published private(set) var lastAutoSwitchedProfileName: String?
    @Published private(set) var lastAutoSwitchDate: Date?
    @Published private(set) var recentEvents: [AutoSwitchEvent] = []

    // MARK: - Dependencies

    private let defaults: UserDefaults
    private let notifier: AutoSwitchNotifier
    private let networkService: NetworkService
    private let profileStore: ProfileStore
    private var applier: NetworkApplier?
    private var historyStore: HistoryStore?
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Internal state

    private var detector = WiFiTransitionDetector()
    private var postponedTask: Task<Void, Never>?
    private var ssidCooldowns: [String: Date] = [:]
    private var applyTask: Task<Void, Never>?

    /// Évite d'appliquer deux fois un profil quand le Wi-Fi coupe puis revient.
    /// Sans réglage affiché : la clé ne sert plus qu'aux tests et aux anciens choix.
    private var cooldownSeconds: Int {
        let val = defaults.integer(forKey: AppSettings.autoSwitchCooldownKey)
        return val > 0 ? val : AppSettings.defaultCooldown
    }

    private static let enabledKey = "com.reso.autoswitch.enabled"
    private static let notificationsKey = "com.reso.autoswitch.notifications"
    static let maxRecentEvents = 20

    // MARK: - Init

    init(
        networkService: NetworkService,
        profileStore: ProfileStore,
        defaults: UserDefaults = .standard,
        notifier: AutoSwitchNotifier = AppEnvironment.isRunningTests ? .silent : .live
    ) {
        self.defaults = defaults
        self.notifier = notifier
        self.networkService = networkService
        self.profileStore = profileStore
        self.isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        self.notificationsEnabled = defaults.object(forKey: Self.notificationsKey) as? Bool ?? true

        // Démarrage différé pour éviter "Publishing changes from within view updates"
        Task { @MainActor [weak self] in
            self?.startObserving()
        }

        // Demander la permission de notification bien APRÈS le lancement, hors main thread
        if notificationsEnabled {
            Task.detached(priority: .background) {
                // Attendre que l'app soit complètement lancée
                try? await Task.sleep(for: .seconds(3))
                await notifier.requestAuthorization()
            }
        }
    }

    /// Configure les dépendances qui nécessitent MainViewModel (évite la dépendance circulaire)
    func configure(applier: NetworkApplier, historyStore: HistoryStore) {
        self.applier = applier
        self.historyStore = historyStore
    }

    // MARK: - Observation

    private func startObserving() {
        networkService.$interfaces
            .receive(on: DispatchQueue.main)
            .sink { [weak self] interfaces in
                self?.handle(WiFiState(interfaces: interfaces))
            }
            .store(in: &cancellables)
        ResoLogger.autoswitch.info("AutoSwitchService actif")
    }

    // MARK: - Core Logic

    private func handle(_ state: WiFiState?) {
        // Suivre le réseau même désactivé : réactiver AutoSwitch ne doit pas rejouer un ancien changement.
        guard let change = detector.transition(to: state) else { return }
        postponedTask?.cancel()
        guard isEnabled else { return }

        switch change {
        case .connected(let ssid):
            ResoLogger.autoswitch.info("Réseau Wi-Fi : \(ssid)")
            switchProfile(for: ssid)
        case .disconnected:
            ResoLogger.autoswitch.info("Wi-Fi déconnecté")
            if let profile = findDisconnectProfile() {
                applyAutoSwitchProfile(profile, ssid: "(déconnexion)", isDisconnect: true)
            }
        case .hidden:
            break
        }
    }

    private func switchProfile(for ssid: String) {
        guard let profile = findMatchingProfile(for: ssid) else {
            ResoLogger.autoswitch.debug("Aucun profil AutoSwitch pour « \(ssid) »")
            return
        }
        let remaining = remainingCooldown(for: ssid)
        guard remaining > 0 else {
            applyAutoSwitchProfile(profile, ssid: ssid)
            return
        }
        // Retour rapide sur ce réseau : réessayer à la fin du délai si on y est toujours.
        ResoLogger.autoswitch.debug("« \(ssid) » : nouvel essai dans \(Int(remaining.rounded(.up))) s")
        postponedTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled, let self, self.isEnabled,
                  self.detector.current == .connected(ssid) else { return }
            self.switchProfile(for: ssid)
        }
    }

    /// Trouve le profil AutoSwitch le plus prioritaire dont les SSIDs matchent.
    /// Priorité : le champ `autoSwitchPriority` le plus bas gagne (0 = max priorité).
    /// En cas d'égalité, l'ordre alphabétique départage.
    func findMatchingProfile(for ssid: String) -> NetworkProfile? {
        profileStore.profiles
            .filter { $0.isAutoSwitchEnabled && matchesSSID(ssid, patterns: $0.autoSwitchSSIDs) }
            .sorted { lhs, rhs in
                if lhs.autoSwitchPriority != rhs.autoSwitchPriority {
                    return lhs.autoSwitchPriority < rhs.autoSwitchPriority
                }
                return lhs.name < rhs.name
            }
            .first
    }

    /// Trouve un profil à appliquer quand le Wi-Fi se déconnecte.
    /// Cherche les profils dont les SSIDs contiennent le token spécial "(disconnected)".
    func findDisconnectProfile() -> NetworkProfile? {
        profileStore.profiles
            .filter { $0.isAutoSwitchEnabled && $0.autoSwitchSSIDs.contains(where: { $0.lowercased() == "(disconnected)" }) }
            .sorted { $0.autoSwitchPriority < $1.autoSwitchPriority }
            .first
    }

    /// Vérifie si un SSID matche une liste de patterns.
    /// Supporte le wildcard `*` en fin de chaîne : "Bureau-*" matche "Bureau-5G", "Bureau-2.4G", etc.
    private func matchesSSID(_ ssid: String, patterns: [String]) -> Bool {
        patterns.contains { pattern in
            if pattern.hasSuffix("*") {
                let prefix = String(pattern.dropLast())
                return ssid.lowercased().hasPrefix(prefix.lowercased())
            }
            return pattern.caseInsensitiveCompare(ssid) == .orderedSame
        }
    }

    private func applyAutoSwitchProfile(_ profile: NetworkProfile, ssid: String, isDisconnect: Bool = false) {
        guard let applier = applier else {
            ResoLogger.autoswitch.error("NetworkApplier non configuré — impossible d'appliquer")
            return
        }

        // Enregistrer le cooldown pour ce SSID
        if !isDisconnect {
            registerSSIDCooldown(ssid)
        }

        ResoLogger.autoswitch.info("AutoSwitch : application du profil '\(profile.name)' pour SSID '\(ssid)'")

        applyTask?.cancel()
        applyTask = Task {
            do {
                try await applier.apply(profile)
                lastAutoSwitchedProfileName = profile.name
                lastAutoSwitchDate = Date()
                historyStore?.record(profile: profile, success: true, errorMessage: nil)
                networkService.refresh()

                recordEvent(profileName: profile.name, ssid: ssid, success: true)

                if notificationsEnabled {
                    await notifier.send(
                        "Profil appliqué à \(Measure.time(Date()))", "Profil : \(profile.name). Réseau Wi-Fi : \(ssid).")
                }

                ResoLogger.autoswitch.info("AutoSwitch réussi : '\(profile.name)'")
            } catch is CancellationError {
                // Remplacé par un changement plus récent avant d'avoir commencé : rien n'a été modifié.
                ResoLogger.autoswitch.debug("« \(profile.name) » remplacé avant application")
            } catch {
                historyStore?.record(profile: profile, success: false, errorMessage: "Profil par Wi-Fi : \(error.localizedDescription)")
                recordEvent(profileName: profile.name, ssid: ssid, success: false, error: error.localizedDescription)

                if notificationsEnabled {
                    await notifier.send("Profil non appliqué", "Profil : \(profile.name). Cause : \(error.localizedDescription)")
                }

                ResoLogger.autoswitch.error("AutoSwitch échoué : \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Cooldown (par SSID)

    func isSSIDInCooldown(_ ssid: String) -> Bool {
        remainingCooldown(for: ssid) > 0
    }

    private func remainingCooldown(for ssid: String) -> TimeInterval {
        guard let lastSwitch = ssidCooldowns[ssid.lowercased()] else { return 0 }
        return max(0, Double(cooldownSeconds) - Date().timeIntervalSince(lastSwitch))
    }

    func registerSSIDCooldown(_ ssid: String) {
        ssidCooldowns[ssid.lowercased()] = Date()
        // Nettoyer les cooldowns expirés pour éviter les fuites mémoire
        let threshold = Date().addingTimeInterval(-Double(cooldownSeconds * 2))
        ssidCooldowns = ssidCooldowns.filter { $0.value > threshold }
    }

    // MARK: - Events log

    func recordEvent(profileName: String, ssid: String, success: Bool, error: String? = nil) {
        let event = AutoSwitchEvent(date: Date(), profileName: profileName, ssid: ssid, success: success, errorMessage: error)
        recentEvents.insert(event, at: 0)
        if recentEvents.count > Self.maxRecentEvents {
            recentEvents = Array(recentEvents.prefix(Self.maxRecentEvents))
        }
    }

    // MARK: - Helpers

    private func saveEnabledState() {
        defaults.set(isEnabled, forKey: Self.enabledKey)
    }
}
