import SwiftUI
import XCTest
@testable import Reso

// MARK: - ScreenshotTests
// Captures et image de partage du README et du site, avec des données d'exemple. Ignoré sans RESO_CAPTURES :
// TEST_RUNNER_RESO_CAPTURES=1 xcodebuild test … -only-testing:ResoTests/ScreenshotTests

final class ScreenshotTests: XCTestCase {

    private static let size = NSSize(width: 1040, height: 620)
    private static let docs = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("docs/images")

    @MainActor
    func testRenderProfilesScreen() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RESO_CAPTURES"] != nil, "Captures non demandées")

        let suite = "ResoTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: AppSettings.hasSeenOnboardingKey)

        let network = NetworkService.simulated { Self.interfaces }
        let model = MainViewModel(services: ServiceContainer(storage: .ephemeral(), networkService: network))
        model.profileVM.profileStore.add(contentsOf: Self.profiles)
        model.selectedSidebarItem = .profiles
        await network.reload()

        let light = try await capture(model, defaults, .aqua, .light)
        try write(light, to: "reso-clair.png")
        try write(try await capture(model, defaults, .darkAqua, .dark), to: "reso-sombre.png")

        // Réglages du dépôt, « Social preview » : 1 280 × 640 px.
        let screenshot = NSImage(size: Self.size)
        screenshot.addRepresentation(light)
        let preview = SocialPreview(screenshot: screenshot).environment(\.colorScheme, .light)
        try write(try await bitmap(preview, size: NSSize(width: 1280, height: 640), scale: 1, .aqua), to: "apercu-social.png")
    }

    // MARK: - Rendu

    @MainActor
    private func capture(
        _ model: MainViewModel, _ defaults: UserDefaults,
        _ appearance: NSAppearance.Name, _ scheme: ColorScheme
    ) async throws -> NSBitmapImageRep {
        let view = MainView()
            .environmentObject(model)
            .environmentObject(model.profileVM)
            .environmentObject(model.legacyRuleVM)
            .environmentObject(model.passwordVM)
            .environmentObject(model.networkService)
            .environmentObject(model.profileVM.profileStore)
            .environmentObject(model.profileVM.historyStore)
            .environmentObject(model.autoSwitchService)
            .environmentObject(model.services.locationPermission)
            .environmentObject(model.wolStore)
            .environmentObject(model.monitoringService)
            .environmentObject(DebugConsoleService.shared)
            .defaultAppStorage(defaults)
            // Cadre dans l'image : GitHub n'en ajoute pas, et l'écran se confondrait avec la page.
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(DashboardTheme.separation, lineWidth: 1))
            .environment(\.colorScheme, scheme)
        return try await bitmap(view, size: Self.size, scale: 2, appearance)
    }

    @MainActor
    private func bitmap(
        _ view: some View, size: NSSize, scale: CGFloat, _ appearance: NSAppearance.Name
    ) async throws -> NSBitmapImageRep {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host
        defer { window.close() }
        // Laisse SwiftUI terminer sa mise en page.
        try await Task.sleep(nanoseconds: 700_000_000)
        host.layoutSubtreeIfNeeded()

        let image = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        image.size = size
        host.cacheDisplay(in: host.bounds, to: image)
        return image
    }

    private func write(_ image: NSBitmapImageRep, to file: String) throws {
        let png = try XCTUnwrap(image.representation(using: .png, properties: [:]))
        try png.write(to: Self.docs.appendingPathComponent(file))
    }

    // MARK: - Données d'exemple

    private static let interfaces: [NetworkInterface] = [
        interface("en0", "Wi-Fi", .wifi, ip: "192.168.1.42", method: .dhcp),
        interface("en7", "USB 10/100/1000 LAN", .ethernet, ip: "10.0.0.20", method: .manual),
        interface("en8", "USB-C LAN", .ethernet, ip: "172.16.0.9", method: .manual),
        interface("bridge0", "Pont Thunderbolt", .thunderbolt),
        interface("en5", "Ethernet", .ethernet)
    ]

    private static func interface(
        _ bsdName: String, _ name: String, _ type: NetworkInterface.InterfaceType,
        ip: String? = nil, method: NetworkInterface.IPv4Method? = nil
    ) -> NetworkInterface {
        var interface = NetworkInterface(
            bsdName: bsdName, displayName: name, type: type, isActive: ip != nil, ipv4Address: ip,
            subnetMask: ip == nil ? nil : "255.255.255.0", dns: [])
        interface.ipv4Method = method
        return interface
    }

    private static let profiles: [NetworkProfile] = [
        profile("Maison", "house", "indigo", isFavorite: true),
        profile("Dante principal", "globe", "blue", group: "Studio", ip: "172.16.0.5", wired: true),
        profile("Dante secours", "globe", "blue", group: "Studio", ip: "172.16.1.5"),
        profile("Console façade", "slider.horizontal.3", "blue", group: "Tournée 2027",
                ip: "10.0.0.20", gateway: "10.0.0.1", dns: ["1.1.1.1"], wired: true, isFavorite: true),
        profile("Console retours", "slider.horizontal.3", "blue", group: "Tournée 2027", ip: "10.0.0.21", wired: true),
        profile("Lumière Art-Net", "lightbulb", "purple", group: "Tournée 2027", ip: "2.0.0.10", wired: true),
        profile("Bureau", "building.2", "blue", ip: "192.168.1.60"),
        profile("Atelier", "network", "teal")
    ]

    private static func profile(
        _ name: String, _ icon: String, _ color: String, group: String = "", ip: String? = nil,
        gateway: String = "", dns: [String] = [], wired: Bool = false, isFavorite: Bool = false
    ) -> NetworkProfile {
        var profile = NetworkProfile(
            name: name, icon: icon, color: color, groupName: group,
            interfaceName: wired ? "en7" : "en0", interfaceDisplayName: wired ? "USB 10/100/1000 LAN" : "Wi-Fi")
        if let ip {
            profile.ipMode = .staticIP
            profile.ipAddress = ip
        }
        profile.gateway = gateway
        profile.dnsServers = dns
        profile.isFavorite = isFavorite
        let date = DateComponents(calendar: .current, year: 2026, month: 12, day: 30, hour: 10).date ?? Date()
        profile.createdAt = date
        profile.updatedAt = date
        return profile
    }
}

// MARK: - SocialPreview

/// Nom et descriptif à gauche, écran coupé par le bord droit : lisible en vignette.
private struct SocialPreview: View {
    let screenshot: NSImage

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 20) {
                Image(nsImage: NSImage(named: "AppIcon") ?? NSImage())
                    .resizable()
                    .frame(width: 168, height: 168)
                    .padding(.leading, -20)
                Text("Reso").font(.custom("Helvetica Neue", size: 84).bold())
                Text("Gestion des profils\nréseau sur Mac").font(.custom("Helvetica Neue", size: 38))
            }
            .foregroundColor(DashboardTheme.ink)
            .padding(.leading, 80)
            .frame(width: 520, alignment: .leading)
            Image(nsImage: screenshot)
                .resizable()
                .frame(width: 1040, height: 620)
                .offset(y: 70)
        }
        .frame(width: 1280, height: 640, alignment: .leading)
        .clipped()
        .background(DashboardTheme.background)
    }
}
