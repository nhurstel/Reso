import SwiftUI
import XCTest
@testable import Reso

// MARK: - ScreenshotTests
// Images of the README and the site, with sample data. Skipped without RESO_CAPTURES, the folder
// where the demo images are written. Run by scripts/make-images.sh.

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
            throw XCTSkip("Images not requested")
        }
        demoFolder = URL(fileURLWithPath: folder)
        suite = "ResoTests-\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(true, forKey: AppSettings.hasSeenOnboardingKey)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    // MARK: - Screens

    func testProfiles() async throws {
        let scene = await Scene()
        scene.model.selectedSidebarItem = .profiles
        scene.model.profileVM.toggleProfileSelection(Example.main, extend: false)
        scene.address.value = Example.main.ipAddress
        await scene.network.reload()
        let images = try await save(window(scene), size: Self.windowSize, as: "reso")

        // Repository settings, "Social preview": 1,280 × 640 px.
        let screenshot = NSImage(size: Self.windowSize)
        screenshot.addRepresentation(images.light)
        let preview = SocialPreview(screenshot: screenshot).environment(\.colorScheme, .light)
        try write(
            try await bitmap(preview, size: NSSize(width: 1280, height: 640), scale: 1, .light),
            to: Self.docs.appendingPathComponent("social-preview.png"))
    }

    /// One minute of simulated measurements, taken at the real pace: the time axis is that of the app.
    func testMonitoring() async throws {
        let scene = await Scene()
        scene.model.monitoringService.start(interface: "en0", gateway: "192.168.1.1")
        try await Task.sleep(for: .seconds(62))
        // Full height, then cut under the first chart: no scroll bar in the image.
        let dashboard = MonitoringDashboardView().frame(height: 1100)
        try await save(panel(dashboard, scene), size: NSSize(width: 860, height: 544), as: "monitoring")
        scene.model.monitoringService.stop()
    }

    func testTraceroute() async throws {
        let scene = await Scene()
        let viewModel = DiagnosticViewModel()
        viewModel.selectedTab = .traceroute
        viewModel.tracerouteHost = "example.com"
        viewModel.tracerouteHops = Example.hops
        try await save(
            panel(DiagnosticView(viewModel: viewModel), scene), size: NSSize(width: 860, height: 544), as: "diagnostics")
    }

    // MARK: - Demo

    /// Two profiles applied one after the other. The last state is the first one: the loop is continuous.
    func testDemo() async throws {
        let scene = await Scene()
        let profileVM = scene.model.profileVM
        scene.model.selectedSidebarItem = .profiles
        let main = Example.main, lab = Example.lab
        let rest = CGPoint(x: 860, y: 536), apply = CGPoint(x: 590, y: 64)

        profileVM.toggleProfileSelection(lab, extend: false)
        var states = [try await state(scene, pointer: [rest], hold: 1.2)]
        for (profile, row) in [(main, CGPoint(x: 330, y: 421)), (lab, CGPoint(x: 330, y: 515))] {
            let start = states.last?.pointer.last ?? rest
            states[states.count - 1].pointer += path(from: start, to: row)
            profileVM.toggleProfileSelection(profile, extend: false)
            states.append(try await state(scene, pointer: [row], hold: 0.9))
            states[states.count - 1].pointer += path(from: row, to: apply)

            profileVM.applyProfile(profile)
            states.append(try await state(scene, pointer: [apply], hold: 0.6))
            while profileVM.isApplying { try await Task.sleep(for: .milliseconds(50)) }
            // The app reads the interfaces again after applying the profile.
            scene.address.value = profile.ipAddress
            await scene.network.reload()
            states.append(try await state(scene, pointer: [apply, rest], hold: 1.8))
        }

        for (theme, name) in [(Theme.light, "light"), (.dark, "dark")] {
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
            // ffmpeg ignores the duration of the last image unless it is repeated.
            try (list + "file '\(last)'\n").write(
                to: demoFolder.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)
        }
    }

    private struct DemoState {
        let light, dark: NSBitmapImageRep
        /// Successive positions of the pointer: the first is held for `hold`.
        var pointer: [CGPoint]
        let hold: Double
    }

    private func state(_ scene: Scene, pointer: [CGPoint], hold: Double) async throws -> DemoState {
        DemoState(
            light: try await bitmap(themed(window(scene), .light), size: Self.windowSize, .light),
            dark: try await bitmap(themed(window(scene), .dark), size: Self.windowSize, .dark),
            pointer: pointer, hold: hold)
    }

    /// Movement of the pointer, slower at the start and at the end.
    private func path(from start: CGPoint, to end: CGPoint) -> [CGPoint] {
        (1...9).map { step in
            let progress = (1 - cos(Double(step) / 9 * .pi)) / 2
            return CGPoint(x: start.x + (end.x - start.x) * progress, y: start.y + (end.y - start.y) * progress)
        }
    }

    /// GIF has no partial transparency: the corners take the color of the GitHub page.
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

    // MARK: - Rendering

    private enum Theme {
        case light, dark
        var scheme: ColorScheme { self == .light ? .light : .dark }
        var appearance: NSAppearance? { NSAppearance(named: self == .light ? .aqua : .darkAqua) }
    }

    /// Full window, with the sidebar.
    private func window(_ scene: Scene) -> some View { framed(environment(MainView(), scene)) }

    /// A single screen, without the sidebar: its content stays readable at the width of a README.
    private func panel(_ view: some View, _ scene: Scene) -> some View {
        framed(environment(view.frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top).appSurface(), scene))
    }

    /// Frame inside the image: GitHub adds none, and the screen would blend into the page.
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
        try write(light, to: Self.docs.appendingPathComponent("\(name)-light.png"))
        try write(dark, to: Self.docs.appendingPathComponent("\(name)-dark.png"))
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
        // The size comes from the test: otherwise a tall view enlarges the window and leaves the image.
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host
        defer { window.close() }
        // Lets SwiftUI finish its layout.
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

/// Full app on sample data: no real network, Keychain or saved profiles.
@MainActor
private final class Scene {
    let model: MainViewModel
    let network: NetworkService
    /// Address of the Ethernet adapter, changed by the demo.
    let address = Box(Example.lab.ipAddress)

    init() async {
        let executor = MockNetworkSetupExecutor()
        // Long enough to take the "applying" image in both themes.
        executor.delay = .seconds(3)
        network = .simulated { [address] in Example.interfaces(wired: address.value) }
        model = MainViewModel(services: ServiceContainer(
            storage: .ephemeral(), networkService: network, networkApplier: .test(executor),
            monitoringService: MonitoringService(probe: Example.probe())))
        model.profileVM.profileStore.add(contentsOf: Example.profiles)
        // A DHCP profile is only recognized as active if it appears in the history.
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

// MARK: - Sample data

private enum Example {

    // MARK: Interfaces

    static func interfaces(wired address: String) -> [NetworkInterface] {
        [
            interface("en0", "Wi-Fi", .wifi, ip: "192.168.1.42", method: .dhcp),
            interface("en7", "USB 10/100/1000 LAN", .ethernet, ip: address, method: .manual),
            interface("en8", "USB-C LAN", .ethernet, ip: "172.16.0.9", method: .manual),
            interface("bridge0", "Thunderbolt Bridge", .thunderbolt),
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

    // MARK: Profiles

    static let home = profile("Home", "house", "indigo", isFavorite: true)
    static let main = profile(
        "Main network", "network", "blue", group: "Workshop",
        ip: "10.0.0.20", gateway: "10.0.0.1", dns: ["1.1.1.1"], wired: true, isFavorite: true)
    static let lab = profile(
        "Test network", "network", "purple", group: "Workshop",
        ip: "172.16.20.5", gateway: "172.16.20.1", dns: ["172.16.20.1"], wired: true)

    static let profiles = [
        home,
        profile("Desktop", "building.2", "blue", group: "Office", ip: "192.168.10.5", wired: true),
        profile("Office Wi-Fi", "building.2", "blue", group: "Office"),
        main,
        profile("Backup network", "network", "blue", group: "Workshop", ip: "10.0.1.20", wired: true),
        lab,
        profile("Guests", "globe", "teal"),
        profile("Server", "globe", "teal", ip: "192.168.50.2", wired: true)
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

    // MARK: Traceroute

    /// Addresses reserved for documentation (RFC 5737), except the first one, private.
    static let hops = [
        TracerouteHop(number: 1, hostname: "router.local", ip: "192.168.1.1", latencies: [1.8]),
        TracerouteHop(number: 2, hostname: "access.example.net", ip: "198.51.100.1", latencies: [6.2]),
        TracerouteHop(number: 3),
        TracerouteHop(number: 4, hostname: "paris.example.net", ip: "198.51.100.17", latencies: [9.4]),
        TracerouteHop(number: 5, hostname: "amsterdam.example.net", ip: "203.0.113.9", latencies: [18.7]),
        TracerouteHop(number: 6, hostname: "frankfurt.example.net", ip: "203.0.113.24", latencies: [24.1]),
        TracerouteHop(number: 7, hostname: "example.com", ip: "203.0.113.80", latencies: [24.8])
    ]

    // MARK: Monitoring

    /// Traffic of a download: throughput and latency rise together, then return to rest.
    static func probe() -> MonitoringProbe {
        let start = Date()
        let second: @Sendable () -> Int = { Int(Date().timeIntervalSince(start).rounded()) }
        return MonitoringProbe(
            counters: { _ in
                var total = InterfaceCounters(bytesIn: 0, bytesOut: 0)
                for elapsed in 0..<max(second(), 0) {
                    let received: Double = 0.8 + 9 * load(elapsed) + 1.2 * noise(elapsed)
                    let sent: Double = 0.2 + 1.6 * load(elapsed) + 0.4 * noise(elapsed + 500)
                    total = InterfaceCounters(
                        bytesIn: total.bytesIn &+ UInt32(received * 1e6),
                        bytesOut: total.bytesOut &+ UInt32(sent * 1e6))
                }
                return total
            },
            latency: { _ in 3.5 + 17 * load(second()) + 2 * noise(second() + 900) },
            dnsTime: { 11 + 4 * noise(second() + 1300) })
    }

    /// Load from 0 to 1: rise, plateau, fall.
    private static func load(_ second: Int) -> Double {
        let time = Double(second)
        return 1 / (1 + exp(-(time - 22) / 1.6)) - 1 / (1 + exp(-(time - 42) / 2.2))
    }

    /// Variation from 0 to 1, always the same for a given second.
    private static func noise(_ seed: Int) -> Double {
        let value = sin(Double(seed) * 12.9898) * 43758.5453
        return value - value.rounded(.down)
    }
}

// MARK: - SocialPreview

/// Name and tagline on the left, screen cut by the right edge: readable as a thumbnail.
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
                Text("Network profiles\nfor Mac").font(.custom("Helvetica Neue", size: 38))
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
