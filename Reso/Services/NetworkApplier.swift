import Foundation

// MARK: - NetworkApplier
// Applies a profile as a single batch: plan, record the current state, run,
// and roll back if a command fails. Applications run one after the
// other, whether they come from the user or from AutoSwitch.

@MainActor
final class NetworkApplier {

    typealias ConfigurationReader = @Sendable (_ bsdName: String) -> ServiceConfigurationReader.Result?

    private let executor: NetworkSetupExecutor
    private let readConfiguration: ConfigurationReader

    /// Last requested operation; the next one waits for it to finish.
    private var lastOperation: Task<Void, Error>?

    init(executor: NetworkSetupExecutor, readConfiguration: @escaping ConfigurationReader) {
        self.executor = executor
        self.readConfiguration = readConfiguration
    }

    static func live() -> NetworkApplier {
        NetworkApplier(
            executor: RealNetworkSetupExecutor(service: .live),
            readConfiguration: { ServiceConfigurationReader.read(bsdName: $0) })
    }

    /// No effect (Xcode previews).
    static func preview() -> NetworkApplier {
        NetworkApplier(executor: RealNetworkSetupExecutor(), readConfiguration: { _ in nil })
    }

    // MARK: - Actions

    func apply(_ profile: NetworkProfile) async throws {
        try await serialized { [self] in
            let current = try currentConfiguration(of: profile.interfaceName, named: profile.interfaceDisplayName)
            let commands = try NetworkCommandPlanner.commands(for: profile, service: current.service)
            try await execute(commands, undoingTo: current)
            ResoLogger.apply.info("Profile “\(profile.name)” applied to \(current.service)")
        }
    }

    /// Gives the interface a fixed address without going through a profile.
    func setAddress(_ settings: AddressSettings, for interface: NetworkInterface) async throws {
        try await serialized { [self] in
            let current = try currentConfiguration(of: interface.bsdName, named: interface.displayName)
            let commands = try NetworkCommandPlanner.commands(
                for: settings, dnsInUse: interface.dns, from: current.configuration, service: current.service)
            try await execute(commands, undoingTo: current)
            ResoLogger.apply.info("Address \(settings.address) applied to \(current.service)")
        }
    }

    /// Requests a new DHCP lease (and switches the interface to DHCP if needed).
    func renewDHCP(for interface: NetworkInterface) async throws {
        try await serialized { [self] in
            let current = try currentConfiguration(of: interface.bsdName, named: interface.displayName)
            try await execute([.networksetup("-setdhcp", [current.service])], undoingTo: nil)
            ResoLogger.apply.info("DHCP renewed on \(current.service)")
        }
    }

    func flushDNS() async throws {
        try await serialized { [self] in
            try await execute(PrivilegedCommand.flushDNS, undoingTo: nil)
            ResoLogger.apply.info("DNS cache flushed")
        }
    }

    // MARK: - Running

    private func currentConfiguration(
        of bsdName: String, named displayName: String
    ) throws -> ServiceConfigurationReader.Result {
        guard let current = readConfiguration(bsdName) else {
            throw AppError.networkApplyError(
                String(localized: "the interface \(displayName) (\(bsdName)) is not in this Mac’s network configuration."))
        }
        return current
    }

    private func execute(
        _ commands: [PrivilegedCommand], undoingTo previous: ServiceConfigurationReader.Result?
    ) async throws {
        let rollback = previous.map {
            NetworkCommandPlanner.commands(restoring: $0.configuration, service: $0.service, undoing: commands)
        } ?? []
        for command in commands {
            ResoLogger.apply.debug(command.logDescription)
        }
        try await executor.execute(commands, rollback: rollback)
    }

    /// Can be cancelled while the operation waits its turn. Once started, it runs to
    /// the end: interrupting it would leave the interface in a mixed state.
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
