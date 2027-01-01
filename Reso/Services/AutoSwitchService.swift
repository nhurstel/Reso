import Foundation
import Combine
import UserNotifications

// MARK: - AutoSwitchEvent
// AutoSwitch event log, for traceability.

struct AutoSwitchEvent: Identifiable {
    let id = UUID()
    let date: Date
    let profileName: String
    let ssid: String
    let success: Bool
    let errorMessage: String?
}

// MARK: - AutoSwitchNotifier

/// macOS notifications. `.silent` avoids any permission request during tests.
struct AutoSwitchNotifier: Sendable {
    var requestAuthorization: @Sendable () async -> Void
    var send: @Sendable (_ title: String, _ body: String) async -> Void

    static let silent = AutoSwitchNotifier(requestAuthorization: {}, send: { _, _ in })

    static let live = AutoSwitchNotifier(
        requestAuthorization: {
            do {
                let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                ResoLogger.autoswitch.debug("Notifications \(granted ? "allowed" : "denied")")
            } catch {
                ResoLogger.autoswitch.debug("Notifications unavailable: \(error.localizedDescription)")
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
                ResoLogger.autoswitch.debug("Could not send the notification: \(error.localizedDescription)")
            }
        }
    )
}

// MARK: - AutoSwitchService
// Watches SSID changes through NetworkService and automatically applies
// the matching profile. Supports:
// - Priority between profiles (priority field of the profile, the lowest wins)
// - Pattern matching on SSIDs (trailing * wildcard)
// - Native macOS notification when a profile is applied
// - Cooldown per SSID (not global)
// - Disconnection profile (applied when Wi-Fi disconnects)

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

    /// Avoids applying a profile twice when Wi-Fi drops and comes back.
    /// No visible setting: the key only serves tests and earlier choices.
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

        // Deferred start to avoid "Publishing changes from within view updates"
        Task { @MainActor [weak self] in
            self?.startObserving()
        }

        // Ask for the notification permission well AFTER launch, off the main thread
        if notificationsEnabled {
            Task.detached(priority: .background) {
                // Wait until the app has fully launched
                try? await Task.sleep(for: .seconds(3))
                await notifier.requestAuthorization()
            }
        }
    }

    /// Sets the dependencies that need MainViewModel (avoids a circular dependency)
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
        ResoLogger.autoswitch.info("AutoSwitchService active")
    }

    // MARK: - Core Logic

    private func handle(_ state: WiFiState?) {
        // Track the network even when disabled: enabling AutoSwitch again must not replay an old change.
        guard let change = detector.transition(to: state) else { return }
        postponedTask?.cancel()
        guard isEnabled else { return }

        switch change {
        case .connected(let ssid):
            ResoLogger.autoswitch.info("Wi-Fi network: \(ssid)")
            switchProfile(for: ssid)
        case .disconnected:
            ResoLogger.autoswitch.info("Wi-Fi disconnected")
            if let profile = findDisconnectProfile() {
                applyAutoSwitchProfile(profile, ssid: "(disconnected)", isDisconnect: true)
            }
        case .hidden:
            break
        }
    }

    private func switchProfile(for ssid: String) {
        guard let profile = findMatchingProfile(for: ssid) else {
            ResoLogger.autoswitch.debug("No AutoSwitch profile for “\(ssid)”")
            return
        }
        // Opening Reso again, for example: nothing to change, hence neither password nor notification.
        guard !isActive(profile) else {
            ResoLogger.autoswitch.debug("“\(profile.name)” already active")
            return
        }
        let remaining = remainingCooldown(for: ssid)
        guard remaining > 0 else {
            applyAutoSwitchProfile(profile, ssid: ssid)
            return
        }
        // Quick return to this network: try again at the end of the delay if still on it.
        ResoLogger.autoswitch.debug("“\(ssid)”: next attempt in \(Int(remaining.rounded(.up))) s")
        postponedTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled, let self, self.isEnabled,
                  self.detector.current == .connected(ssid) else { return }
            self.switchProfile(for: ssid)
        }
    }

    private func isActive(_ profile: NetworkProfile) -> Bool {
        ActiveProfiles.ids(
            profiles: profileStore.profiles, interfaces: networkService.interfaces,
            history: historyStore?.snapshots ?? []
        ).contains(profile.id)
    }

    /// Finds the highest-priority AutoSwitch profile whose SSIDs match.
    /// Priority: the lowest `autoSwitchPriority` wins (0 = highest priority).
    /// Ties are broken alphabetically.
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

    /// Finds a profile to apply when Wi-Fi disconnects.
    /// Looks for profiles whose SSIDs contain the special token "(disconnected)".
    func findDisconnectProfile() -> NetworkProfile? {
        profileStore.profiles
            .filter { $0.isAutoSwitchEnabled && $0.autoSwitchSSIDs.contains(where: { $0.lowercased() == "(disconnected)" }) }
            .sorted { $0.autoSwitchPriority < $1.autoSwitchPriority }
            .first
    }

    /// Whether an SSID matches a list of patterns.
    /// Supports a trailing `*` wildcard: "Office-*" matches "Office-5G", "Office-2.4G", etc.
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
            ResoLogger.autoswitch.error("NetworkApplier not configured, cannot apply")
            return
        }

        // Record the cooldown for this SSID
        if !isDisconnect {
            registerSSIDCooldown(ssid)
        }

        ResoLogger.autoswitch.info("AutoSwitch: applying profile '\(profile.name)' for SSID '\(ssid)'")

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
                        String(localized: "Profile applied at \(Measure.time(Date()))"), String(localized: "Profile: \(profile.name). Wi-Fi network: \(ssid)."))
                }

                ResoLogger.autoswitch.info("AutoSwitch succeeded: '\(profile.name)'")
            } catch is CancellationError {
                // Replaced by a more recent change before it started: nothing was changed.
                ResoLogger.autoswitch.debug("“\(profile.name)” replaced before being applied")
            } catch {
                historyStore?.record(profile: profile, success: false, errorMessage: String(localized: "Wi-Fi switching: \(error.localizedDescription)"))
                recordEvent(profileName: profile.name, ssid: ssid, success: false, error: error.localizedDescription)

                if notificationsEnabled {
                    await notifier.send(String(localized: "Profile not applied"), String(localized: "Profile: \(profile.name). Cause: \(error.localizedDescription)"))
                }

                ResoLogger.autoswitch.error("AutoSwitch failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Cooldown (per SSID)

    func isSSIDInCooldown(_ ssid: String) -> Bool {
        remainingCooldown(for: ssid) > 0
    }

    private func remainingCooldown(for ssid: String) -> TimeInterval {
        guard let lastSwitch = ssidCooldowns[ssid.lowercased()] else { return 0 }
        return max(0, Double(cooldownSeconds) - Date().timeIntervalSince(lastSwitch))
    }

    func registerSSIDCooldown(_ ssid: String) {
        ssidCooldowns[ssid.lowercased()] = Date()
        // Remove expired cooldowns to avoid memory leaks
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
