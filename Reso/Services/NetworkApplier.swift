import Foundation

// MARK: - ExecutionMode

/// Mode d'exécution des commandes réseau privilégiées.
enum ExecutionMode: String, Sendable {
    case sudo      = "accès rapide"
    case osascript = "invite administrateur"
}

// MARK: - NetworkApplier
// Applique un profil en un seul lot : planifier, relever l'état actuel, exécuter,
// et revenir en arrière si une commande échoue. Les applications passent l'une
// après l'autre, qu'elles viennent de l'utilisateur ou d'AutoSwitch.

@MainActor
final class NetworkApplier {

    typealias ConfigurationReader = @Sendable (_ bsdName: String) -> ServiceConfigurationReader.Result?

    private let executor: NetworkSetupExecutor
    private let readConfiguration: ConfigurationReader
    private let quickAccess: QuickAccess

    /// Dernière opération demandée ; la suivante attend qu'elle soit terminée.
    private var lastOperation: Task<Void, Error>?

    init(
        executor: NetworkSetupExecutor,
        readConfiguration: @escaping ConfigurationReader,
        quickAccess: QuickAccess
    ) {
        self.executor = executor
        self.readConfiguration = readConfiguration
        self.quickAccess = quickAccess
    }

    static func live() -> NetworkApplier {
        NetworkApplier(
            executor: RealNetworkSetupExecutor(),
            readConfiguration: { ServiceConfigurationReader.read(bsdName: $0) },
            quickAccess: .live)
    }

    /// Sans effet (aperçus Xcode).
    static func preview() -> NetworkApplier {
        NetworkApplier(
            executor: RealNetworkSetupExecutor(), readConfiguration: { _ in nil }, quickAccess: .fixed(.notInstalled))
    }

    // MARK: - Actions

    func apply(_ profile: NetworkProfile) async throws {
        try await serialized { [self] in
            let current = try currentConfiguration(of: profile.interfaceName, named: profile.interfaceDisplayName)
            let commands = try NetworkCommandPlanner.commands(for: profile, service: current.service)
            try await execute(commands, undoingTo: current)
            ResoLogger.apply.info("Profil « \(profile.name) » appliqué sur \(current.service)")
        }
    }

    /// Donne une adresse fixe à l'interface sans passer par un profil.
    func setAddress(_ settings: AddressSettings, for interface: NetworkInterface) async throws {
        try await serialized { [self] in
            let current = try currentConfiguration(of: interface.bsdName, named: interface.displayName)
            let commands = try NetworkCommandPlanner.commands(
                for: settings, dnsInUse: interface.dns, from: current.configuration, service: current.service)
            try await execute(commands, undoingTo: current)
            ResoLogger.apply.info("Adresse \(settings.address) appliquée sur \(current.service)")
        }
    }

    /// Demande un nouveau bail DHCP (et passe l'interface en DHCP si elle ne l'est pas).
    func renewDHCP(for interface: NetworkInterface) async throws {
        try await serialized { [self] in
            let current = try currentConfiguration(of: interface.bsdName, named: interface.displayName)
            try await execute([.networksetup("-setdhcp", [current.service])], undoingTo: nil)
            ResoLogger.apply.info("DHCP renouvelé sur \(current.service)")
        }
    }

    func flushDNS() async throws {
        try await serialized { [self] in
            try await execute(PrivilegedCommand.flushDNS, undoingTo: nil)
            ResoLogger.apply.info("Cache DNS vidé")
        }
    }

    // MARK: - Exécution

    private func currentConfiguration(
        of bsdName: String, named displayName: String
    ) throws -> ServiceConfigurationReader.Result {
        guard let current = readConfiguration(bsdName) else {
            throw AppError.networkApplyError(
                "l’interface \(displayName) (\(bsdName)) n’existe pas dans la configuration réseau de ce Mac.")
        }
        return current
    }

    private func execute(
        _ commands: [PrivilegedCommand], undoingTo previous: ServiceConfigurationReader.Result?
    ) async throws {
        let rollback = previous.map {
            NetworkCommandPlanner.commands(restoring: $0.configuration, service: $0.service, undoing: commands)
        } ?? []
        let mode = await executionMode(for: commands + rollback)
        for command in commands {
            ResoLogger.apply.debug("[\(mode.rawValue)] \(command.logDescription)")
        }
        try await executor.execute(commands, rollback: rollback, mode: mode)
    }

    /// `sudo` seulement si la règle couvre tout le lot, retour arrière compris.
    private func executionMode(for commands: [PrivilegedCommand]) async -> ExecutionMode {
        guard case .active(let includesProxy) = await quickAccess.status(),
              commands.allSatisfy({ QuickAccessRules.covers($0, includesProxy: includesProxy) }) else { return .osascript }
        return .sudo
    }

    /// Annulable tant que l'opération attend son tour. Une fois commencée, elle va au
    /// bout : l'interrompre laisserait l'interface dans un état mixte.
    private func serialized(_ operation: @escaping @MainActor () async throws -> Void) async throws {
        let previous = lastOperation
        let task = Task {
            _ = await previous?.result
            try Task.checkCancellation()
            try await Task { try await operation() }.value
        }
        lastOperation = task
        try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }
}
