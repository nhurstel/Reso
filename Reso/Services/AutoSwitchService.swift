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
        didSet { UserDefaults.standard.set(notificationsEnabled, forKey: Self.notificationsKey) }
    }
    @Published private(set) var lastAutoSwitchedProfileName: String?
    @Published private(set) var lastAutoSwitchDate: Date?
    @Published private(set) var recentEvents: [AutoSwitchEvent] = []

    // MARK: - Dependencies

    private let networkService: NetworkService
    private let profileStore: ProfileStore
    private var applier: NetworkApplier?
    private var historyStore: HistoryStore?
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Internal state

    private var lastKnownSSID: String?
    private var ssidCooldowns: [String: Date] = [:]
    private var applyTask: Task<Void, Never>?

    /// Durée du cooldown en secondes, configurable via Préférences.
    private var cooldownSeconds: Int {
        let val = UserDefaults.standard.integer(forKey: AppSettings.autoSwitchCooldownKey)
        return val > 0 ? val : AppSettings.defaultCooldown
    }

    private static let enabledKey = "com.reso.autoswitch.enabled"
    private static let notificationsKey = "com.reso.autoswitch.notifications"
    static let maxRecentEvents = 20

    // MARK: - Init

    init(networkService: NetworkService, profileStore: ProfileStore) {
        self.networkService = networkService
        self.profileStore = profileStore
        self.isEnabled = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
        self.notificationsEnabled = UserDefaults.standard.object(forKey: Self.notificationsKey) as? Bool ?? true

        // Démarrage différé pour éviter "Publishing changes from within view updates"
        Task { @MainActor [weak self] in
            self?.startObserving()
        }

        // Demander la permission de notification bien APRÈS le lancement, hors main thread
        if notificationsEnabled {
            Task.detached(priority: .background) { [weak self] in
                // Attendre que l'app soit complètement lancée
                try? await Task.sleep(for: .seconds(3))
                guard let self else { return }
                await self.requestNotificationPermission()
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
        // Capturer le SSID initial sans déclencher un switch
        lastKnownSSID = currentWiFiSSID()

        // Souscrire aux changements d'interfaces depuis NetworkService
        networkService.$interfaces
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.evaluateSSIDChange()
            }
            .store(in: &cancellables)

        ResoLogger.log(ResoLogger.autoswitch, category: "autoswitch", level: .info, "AutoSwitchService actif — SSID initial : \(self.lastKnownSSID ?? "aucun")")
    }

    // MARK: - Core Logic

    private func evaluateSSIDChange() {
        guard isEnabled else { return }

        let currentSSID = currentWiFiSSID()

        // N'agir que quand le SSID change réellement
        guard currentSSID != lastKnownSSID else { return }

        let previousSSID = lastKnownSSID
        lastKnownSSID = currentSSID

        ResoLogger.log(ResoLogger.autoswitch, category: "autoswitch", level: .info, "SSID changé : \(previousSSID ?? "nil") → \(currentSSID ?? "nil")")

        // Cas déconnexion Wi-Fi : chercher un profil "disconnected"
        guard let ssid = currentSSID, !ssid.isEmpty else {
            ResoLogger.autoswitch.debug("Wi-Fi déconnecté — recherche profil de déconnexion")
            if let disconnectProfile = findDisconnectProfile() {
                applyAutoSwitchProfile(disconnectProfile, ssid: "(déconnexion)", isDisconnect: true)
            }
            return
        }

        // Vérifier le cooldown pour ce SSID
        if isSSIDInCooldown(ssid) {
            ResoLogger.autoswitch.debug("SSID '\(ssid)' en cooldown — switch ignoré")
            return
        }

        // Chercher le profil correspondant (avec priorité)
        guard let matchingProfile = findMatchingProfile(for: ssid) else {
            ResoLogger.autoswitch.debug("Aucun profil AutoSwitch pour SSID '\(ssid)'")
            return
        }

        applyAutoSwitchProfile(matchingProfile, ssid: ssid)
    }

    /// Trouve le profil AutoSwitch le plus prioritaire dont les SSIDs matchent.
    /// Priorité : le champ `autoSwitchPriority` le plus bas gagne (0 = max priorité).
    /// En cas d'égalité, le profil par défaut gagne, puis l'ordre alphabétique.
    func findMatchingProfile(for ssid: String) -> NetworkProfile? {
        profileStore.profiles
            .filter { $0.isAutoSwitchEnabled && matchesSSID(ssid, patterns: $0.autoSwitchSSIDs) }
            .sorted { lhs, rhs in
                if lhs.autoSwitchPriority != rhs.autoSwitchPriority {
                    return lhs.autoSwitchPriority < rhs.autoSwitchPriority
                }
                if lhs.isDefault != rhs.isDefault {
                    return lhs.isDefault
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

        ResoLogger.log(ResoLogger.autoswitch, category: "autoswitch", level: .info, "AutoSwitch : application du profil '\(profile.name)' pour SSID '\(ssid)'")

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
                    sendNotification(
                        title: "Profil appliqué",
                        body: "\(profile.name) — SSID \(ssid)"
                    )
                }

                ResoLogger.log(ResoLogger.autoswitch, category: "autoswitch", level: .info, "AutoSwitch réussi : '\(profile.name)'")
            } catch {
                historyStore?.record(profile: profile, success: false, errorMessage: "AutoSwitch: \(error.localizedDescription)")
                recordEvent(profileName: profile.name, ssid: ssid, success: false, error: error.localizedDescription)

                if notificationsEnabled {
                    sendNotification(
                        title: "AutoSwitch échoué",
                        body: "\(profile.name) — \(error.localizedDescription)"
                    )
                }

                ResoLogger.log(ResoLogger.autoswitch, category: "autoswitch", level: .error, "AutoSwitch échoué : \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Cooldown (par SSID)

    func isSSIDInCooldown(_ ssid: String) -> Bool {
        guard let lastSwitch = ssidCooldowns[ssid.lowercased()] else { return false }
        return Date().timeIntervalSince(lastSwitch) < Double(cooldownSeconds)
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

    // MARK: - Notifications macOS

    /// Demande la permission de notification sur un thread séparé pour ne JAMAIS bloquer le main thread.
    private func requestNotificationPermission() {
        Task.detached(priority: .utility) {
            do {
                let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                if granted {
                    ResoLogger.autoswitch.debug("Notification permission granted")
                } else {
                    ResoLogger.autoswitch.debug("Notification permission denied — notifications désactivées")
                }
            } catch {
                ResoLogger.autoswitch.debug("Notifications non disponibles : \(error.localizedDescription)")
            }
        }
    }

    private nonisolated func sendNotification(title: String, body: String) {
        Task.detached(priority: .utility) {
            // Vérifier que les notifications sont autorisées avant d'envoyer
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            guard settings.authorizationStatus == .authorized else { return }

            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default

            let request = UNNotificationRequest(
                identifier: "autoswitch-\(UUID().uuidString)",
                content: content,
                trigger: nil
            )

            do {
                try await UNUserNotificationCenter.current().add(request)
            } catch {
                ResoLogger.autoswitch.debug("Notification send error: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Helpers

    private func currentWiFiSSID() -> String? {
        networkService.interfaces
            .first(where: { $0.type == .wifi && $0.isActive })
            .flatMap { $0.ssid }
    }

    private func saveEnabledState() {
        UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
    }
}
