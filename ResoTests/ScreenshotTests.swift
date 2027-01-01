import SwiftUI
import XCTest
@testable import Reso

// MARK: - ScreenshotTests
// Images du README et du site, avec des données d'exemple. Ignoré sans RESO_CAPTURES, le dossier
// où déposer les images de la démonstration. Lancé par scripts/make-images.sh.

@MainActor
final class ScreenshotTests: XCTestCase {

    private static let windowSize = NSSize(width: 1040, height: 620)
    private static let docs = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("docs/images")

    private var defaults = UserDefaults()
    private var suite = ""
    private var demoFolder = URL(fileURLWithPath: "/")

    override func setUp() async throws {
        guard let folder = ProcessInfo.processInfo.environment["RESO_CAPTURES"] else {
            throw XCTSkip("Captures non demandées")
        }
        demoFolder = URL(fileURLWithPath: folder)
        suite = "ResoTests-\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(true, forKey: AppSettings.hasSeenOnboardingKey)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    // MARK: - Écrans

    func testProfiles() async throws {
        let scene = await Scene(defaults: defaults)
        scene.model.selectedSidebarItem = .profiles
        scene.model.profileVM.toggleProfileSelection(Example.console, extend: false)
        scene.address.value = Example.console.ipAddress
        await scene.network.reload()
        let images = try await save(window(scene), size: Self.windowSize, as: "reso")

        // Réglages du dépôt, « Social preview » : 1 280 × 640 px.
        let screenshot = NSImage(size: Self.windowSize)
        screenshot.addRepresentation(images.light)
        let preview = SocialPreview(screenshot: screenshot).environment(\.colorScheme, .light)
        try write(
            try await bitmap(preview, size: NSSize(width: 1280, height: 640), scale: 1, .light),
            to: Self.docs.appendingPathComponent("apercu-social.png"))
    }

    /// Une minute de mesures simulées, prises à la cadence réelle : l'axe des temps est celui de l'application.
    func testMonitoring() async throws {
        let scene = await Scene(defaults: defaults)
        scene.model.monitoringService.start(interface: "en0", gateway: "192.168.1.1")
        try await Task.sleep(for: .seconds(62))
        // Hauteur complète, puis coupe sous la première courbe : aucune barre de défilement dans l'image.
        let dashboard = MonitoringDashboardView().frame(height: 1100)
        try await save(panel(dashboard, scene), size: NSSize(width: 860, height: 544), as: "supervision")
        scene.model.monitoringService.stop()
    }

    func testTraceroute() async throws {
        let scene = await Scene(defaults: defaults)
        let viewModel = DiagnosticViewModel()
        viewModel.selectedTab = .traceroute
        viewModel.tracerouteHost = "example.com"
        viewModel.tracerouteHops = Example.hops
        try await save(
            panel(DiagnosticView(viewModel: viewModel), scene), size: NSSize(width: 860, height: 490), as: "diagnostic")
    }

    func testLocalNetwork() async throws {
        let scene = await Scene(defaults: defaults)
        let viewModel = LANScannerViewModel(networkService: scene.network, wolStore: scene.model.wolStore)
        viewModel.hosts = Example.hosts
        viewModel.scanDuration = 4.2
        try await save(
            panel(LANScannerView(viewModel: viewModel), scene), size: NSSize(width: 860, height: 392), as: "reseau-local")
    }

    func testMenuBar() async throws {
        let scene = await Scene(defaults: defaults, profiles: Example.menuBarProfiles)
        try await save(environment(MenuBarScene(), scene), size: NSSize(width: 860, height: 560), as: "barre-menus")
    }

    // MARK: - Démonstration

    /// Deux profils appliqués l'un après l'autre. Le dernier état est le premier : la boucle est continue.
    func testDemo() async throws {
        let scene = await Scene(defaults: defaults)
        let profileVM = scene.model.profileVM
        scene.model.selectedSidebarItem = .profiles
        let console = Example.console, light = Example.light
        let rest = CGPoint(x: 860, y: 536), apply = CGPoint(x: 590, y: 64)

        profileVM.toggleProfileSelection(light, extend: false)
        var states = [try await state(scene, pointer: [rest], hold: 1.2)]
        for (profile, row) in [(console, CGPoint(x: 330, y: 421)), (light, CGPoint(x: 330, y: 515))] {
            let start = states.last?.pointer.last ?? rest
            states[states.count - 1].pointer += path(from: start, to: row)
            profileVM.toggleProfileSelection(profile, extend: false)
            states.append(try await state(scene, pointer: [row], hold: 0.9))
            states[states.count - 1].pointer += path(from: row, to: apply)

            profileVM.applyProfile(profile)
            states.append(try await state(scene, pointer: [apply], hold: 0.6))
            while profileVM.isApplying { try await Task.sleep(for: .milliseconds(50)) }
            // L'application relit les interfaces après l'application du profil.
            scene.address.value = profile.ipAddress
            await scene.network.reload()
            states.append(try await state(scene, pointer: [apply, rest], hold: 1.8))
        }

        for (theme, name) in [(Theme.light, "clair"), (.dark, "sombre")] {
            var list = "", index = 0, last = ""
            for state in states {
                for (step, pointer) in state.pointer.enumerated() {
                    last = "\(name)-\(index).png"
                    let image = try composite(theme == .light ? state.light : state.dark, pointer: pointer, theme)
                    try write(image, to: demoFolder.appendingPathComponent(last))
                    list += "file '\(last)'\nduration \(step == 0 ? state.hold : 0.04)\n"
                    index += 1
                }
            }
            // ffmpeg ignore la durée de la dernière image si elle n'est pas répétée.
            try (list + "file '\(last)'\n").write(
                to: demoFolder.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)
        }
    }

    private struct DemoState {
        let light, dark: NSBitmapImageRep
        /// Positions successives du pointeur : la première est tenue pendant `hold`.
        var pointer: [CGPoint]
        let hold: Double
    }

    private func state(_ scene: Scene, pointer: [CGPoint], hold: Double) async throws -> DemoState {
        DemoState(
            light: try await bitmap(themed(window(scene), .light), size: Self.windowSize, .light),
            dark: try await bitmap(themed(window(scene), .dark), size: Self.windowSize, .dark),
            pointer: pointer, hold: hold)
    }

    /// Déplacement du pointeur, ralenti au départ et à l'arrivée.
    private func path(from start: CGPoint, to end: CGPoint) -> [CGPoint] {
        (1...9).map { step in
            let progress = (1 - cos(Double(step) / 9 * .pi)) / 2
            return CGPoint(x: start.x + (end.x - start.x) * progress, y: start.y + (end.y - start.y) * progress)
        }
    }

    /// Le GIF n'a pas de transparence partielle : les coins prennent la couleur de la page de GitHub.
    private func composite(_ image: NSBitmapImageRep, pointer: CGPoint, _ theme: Theme) throws -> NSBitmapImageRep {
        let result = try canvas(Self.windowSize, scale: 2)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: result)
        let bounds = NSRect(origin: .zero, size: Self.windowSize)
        (theme == .light ? NSColor.white : NSColor(srgbRed: 13 / 255, green: 17 / 255, blue: 23 / 255, alpha: 1)).set()
        bounds.fill()
        image.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)

        let arrow = NSBezierPath()
        let points: [(x: CGFloat, y: CGFloat)] = [(0, 0), (0, 17), (4, 13.2), (6.7, 19.4), (9.2, 18.3), (6.6, 12.2), (12, 12.2)]
        for (index, point) in points.enumerated() {
            let position = NSPoint(x: pointer.x + point.x, y: bounds.height - pointer.y - point.y)
            if index == 0 { arrow.move(to: position) } else { arrow.line(to: position) }
        }
        arrow.close()
        arrow.lineWidth = 2
        arrow.lineJoinStyle = .round
        NSColor.white.set()
        arrow.stroke()
        NSColor.black.set()
        arrow.fill()
        return result
    }

    // MARK: - Rendu

    private enum Theme {
        case light, dark
        var scheme: ColorScheme { self == .light ? .light : .dark }
        var appearance: NSAppearance? { NSAppearance(named: self == .light ? .aqua : .darkAqua) }
    }

    /// Fenêtre complète, avec la barre latérale.
    private func window(_ scene: Scene) -> some View { framed(environment(MainView(), scene)) }

    /// Un écran seul, sans la barre latérale : son contenu reste lisible à la largeur d'un README.
    private func panel(_ view: some View, _ scene: Scene) -> some View {
        framed(environment(view.frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top).appSurface(), scene))
    }

    /// Cadre dans l'image : GitHub n'en ajoute pas, et l'écran se confondrait avec la page.
    private func framed(_ view: some View) -> some View {
        view
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(DashboardTheme.separation, lineWidth: 1))
    }

    private func themed(_ view: some View, _ theme: Theme) -> some View { view.environment(\.colorScheme, theme.scheme) }

    private func environment(_ view: some View, _ scene: Scene) -> some View {
        let model = scene.model
        return view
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
    }

    @discardableResult
    private func save(
        _ view: some View, size: NSSize, as name: String
    ) async throws -> (light: NSBitmapImageRep, dark: NSBitmapImageRep) {
        let light = try await bitmap(themed(view, .light), size: size, .light)
        let dark = try await bitmap(themed(view, .dark), size: size, .dark)
        try write(light, to: Self.docs.appendingPathComponent("\(name)-clair.png"))
        try write(dark, to: Self.docs.appendingPathComponent("\(name)-sombre.png"))
        return (light, dark)
    }

    private func bitmap(
        _ view: some View, size: NSSize, scale: CGFloat = 2, _ theme: Theme
    ) async throws -> NSBitmapImageRep {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = theme.appearance
        let host = NSHostingView(rootView: view)
        // La taille vient du test : sans cela, une vue haute agrandit la fenêtre et sort de l'image.
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host
        defer { window.close() }
        // Laisse SwiftUI terminer sa mise en page.
        try await Task.sleep(for: .milliseconds(700))
        host.layoutSubtreeIfNeeded()

        let image = try canvas(size, scale: scale)
        host.cacheDisplay(in: host.bounds, to: image)
        return image
    }

    private func canvas(_ size: NSSize, scale: CGFloat) throws -> NSBitmapImageRep {
        let image = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        image.size = size
        return image
    }

    private func write(_ image: NSBitmapImageRep, to file: URL) throws {
        try XCTUnwrap(image.representation(using: .png, properties: [:])).write(to: file)
    }
}

// MARK: - Scene

/// Application complète sur des données d'exemple : ni réseau réel, ni trousseau, ni profils enregistrés.
@MainActor
private final class Scene {
    let model: MainViewModel
    let network: NetworkService
    /// Adresse de l'adaptateur Ethernet, modifiée par la démonstration.
    let address = Box(Example.light.ipAddress)

    init(defaults: UserDefaults, profiles: [NetworkProfile] = Example.profiles) async {
        let executor = MockNetworkSetupExecutor()
        // Le temps de prendre l'image « application en cours » dans les deux thèmes.
        executor.delay = .seconds(3)
        network = .simulated { [address] in Example.interfaces(wired: address.value) }
        model = MainViewModel(services: ServiceContainer(
            storage: .ephemeral(), networkService: network, networkApplier: .test(executor),
            monitoringService: MonitoringService(probe: Example.probe())))
        model.profileVM.profileStore.add(contentsOf: profiles)
        // Un profil DHCP n'est reconnu actif que s'il figure dans l'historique.
        model.profileVM.historyStore.record(profile: Example.home, success: true)
        await network.reload()
    }

    final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: String
        init(_ value: String) { stored = value }
        var value: String {
            get { lock.withLock { stored } }
            set { lock.withLock { stored = newValue } }
        }
    }
}

// MARK: - Données d'exemple

private enum Example {

    // MARK: Interfaces

    static func interfaces(wired address: String) -> [NetworkInterface] {
        [
            interface("en0", "Wi-Fi", .wifi, ip: "192.168.1.42", method: .dhcp),
            interface("en7", "USB 10/100/1000 LAN", .ethernet, ip: address, method: .manual),
            interface("en8", "USB-C LAN", .ethernet, ip: "172.16.0.9", method: .manual),
            interface("bridge0", "Pont Thunderbolt", .thunderbolt),
            interface("en5", "Ethernet", .ethernet)
        ]
    }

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

    // MARK: Profils

    static let home = profile("Maison", "house", "indigo", isFavorite: true)
    static let console = profile(
        "Console façade", "slider.horizontal.3", "blue", group: "Tournée 2027",
        ip: "10.0.0.20", gateway: "10.0.0.1", dns: ["1.1.1.1"], wired: true, isFavorite: true)
    static let light = profile("Lumière Art-Net", "lightbulb", "purple", group: "Tournée 2027", ip: "2.0.0.10", wired: true)

    static let profiles = [
        home,
        profile("Dante principal", "globe", "blue", group: "Studio", ip: "172.16.0.5", wired: true),
        profile("Dante secours", "globe", "blue", group: "Studio", ip: "172.16.1.5"),
        console,
        profile("Console retours", "slider.horizontal.3", "blue", group: "Tournée 2027", ip: "10.0.0.21", wired: true),
        light,
        profile("Bureau", "building.2", "blue", ip: "192.168.1.60"),
        profile("Atelier", "network", "teal")
    ]

    static let menuBarProfiles = [home, console, light].map { profile in
        var profile = profile
        profile.groupName = ""
        profile.isFavorite = false
        return profile
    }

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

    // MARK: Réseau local

    static let hosts = [
        host("192.168.1.1", "box.local", "3c:a6:2f:10:4b:01", 1.8, ["_http._tcp"]),
        host("192.168.1.12", "nas.local", "00:11:32:8e:51:c4", 0.9, ["_smb._tcp", "_ssh._tcp"]),
        host("192.168.1.20", "console-facade.local", "00:a0:de:42:17:9b", 1.2, []),
        host("192.168.1.31", "imprimante.local", "9c:93:4e:6a:0d:22", 6.4, ["_ipp._tcp"]),
        host("192.168.1.45", "salon.local", "d0:03:4b:71:e8:5f", 4.7, ["_airplay._tcp"]),
        host("192.168.1.58", nil, "b8:27:eb:35:c0:7a", 3.1, [])
    ]

    private static func host(
        _ ip: String, _ name: String?, _ mac: String, _ latency: Double, _ services: [String]
    ) -> LANHost {
        LANHost(
            ipAddress: ip, hostname: name, macAddress: mac, responseTime: latency, isReachable: true,
            bonjourServices: services, discoveredAt: Date())
    }

    // MARK: Traceroute

    /// Adresses réservées à la documentation (RFC 5737), sauf la première, privée.
    static let hops = [
        TracerouteHop(number: 1, hostname: "box.local", ip: "192.168.1.1", latencies: [1.8]),
        TracerouteHop(number: 2, hostname: "acces.example.net", ip: "198.51.100.1", latencies: [6.2]),
        TracerouteHop(number: 3),
        TracerouteHop(number: 4, hostname: "paris.example.net", ip: "198.51.100.17", latencies: [9.4]),
        TracerouteHop(number: 5, hostname: "amsterdam.example.net", ip: "203.0.113.9", latencies: [18.7]),
        TracerouteHop(number: 6, hostname: "example.com", ip: "203.0.113.80", latencies: [19.3])
    ]

    // MARK: Supervision

    /// Trafic d'un téléchargement : débit et latence montent ensemble, puis reviennent au repos.
    static func probe() -> MonitoringProbe {
        let start = Date()
        let second: @Sendable () -> Int = { Int(Date().timeIntervalSince(start).rounded()) }
        return MonitoringProbe(
            counters: { _ in
                let elapsed = 0..<max(second(), 0)
                return InterfaceCounters(
                    bytesIn: elapsed.reduce(0) { $0 &+ UInt32((0.8 + 9 * load($1) + 1.2 * noise($1)) * 1e6) },
                    bytesOut: elapsed.reduce(0) { $0 &+ UInt32((0.2 + 1.6 * load($1) + 0.4 * noise($1 + 500)) * 1e6) })
            },
            latency: { _ in 3.5 + 17 * load(second()) + 2 * noise(second() + 900) },
            dnsTime: { 11 + 4 * noise(second() + 1300) })
    }

    /// Charge de 0 à 1 : montée, palier, descente.
    private static func load(_ second: Int) -> Double {
        let time = Double(second)
        return 1 / (1 + exp(-(time - 22) / 1.6)) - 1 / (1 + exp(-(time - 42) / 2.2))
    }

    /// Variation de 0 à 1, toujours la même pour une seconde donnée.
    private static func noise(_ seed: Int) -> Double {
        let value = sin(Double(seed) * 12.9898) * 43758.5453
        return value - value.rounded(.down)
    }
}

// MARK: - MenuBarScene

/// Panneau ouvert sous son icône, dans une barre des menus dessinée : macOS ne laisse pas capturer la sienne.
private struct MenuBarScene: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 18) {
                Text("Finder").bold()
                Text("Fichier")
                Text("Édition")
                Text("Présentation")
                Spacer()
                Text("jeu. 14 janv. 14:02").monospacedDigit()
            }
            .overlay {
                Image("MenuBarIcon")
                    .renderingMode(.template)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(DashboardTheme.surface, in: RoundedRectangle(cornerRadius: 6))
            }
            .padding(.horizontal, 20)
            .frame(height: 32)
            .background(DashboardTheme.background)
            MenuBarView()
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(DashboardTheme.separation, lineWidth: 1))
                .padding(.top, 6)
            Spacer(minLength: 0)
        }
        .font(DashboardTheme.bodyFont)
        .foregroundStyle(DashboardTheme.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(DashboardTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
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
