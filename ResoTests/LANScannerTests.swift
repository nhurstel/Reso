import XCTest
@testable import Reso

final class LANScannerTests: XCTestCase {

    private var tempURL: URL!

    @MainActor
    override func setUpWithError() throws {
        tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempURL)
    }

    // MARK: - IP Range Calculation

    func testCalculateIPRangeSlash24() {
        let range = LANScannerService.calculateIPRange(ip: "192.168.1.0", mask: "255.255.255.0")
        XCTAssertEqual(range.count, 254) // .1 à .254
        XCTAssertEqual(range.first, "192.168.1.1")
        XCTAssertEqual(range.last, "192.168.1.254")
    }

    func testCalculateIPRangeWithHostIP() {
        // Doit fonctionner même avec une IP hôte (pas l'adresse réseau)
        let range = LANScannerService.calculateIPRange(ip: "192.168.1.42", mask: "255.255.255.0")
        XCTAssertEqual(range.count, 254)
        XCTAssertTrue(range.contains("192.168.1.42"))
        XCTAssertTrue(range.contains("192.168.1.1"))
        XCTAssertTrue(range.contains("192.168.1.254"))
    }

    func testCalculateIPRangeSlash30() {
        let range = LANScannerService.calculateIPRange(ip: "10.0.0.1", mask: "255.255.255.252")
        XCTAssertEqual(range.count, 2) // .1 et .2
    }

    func testCalculateIPRangeSlash22() {
        let range = LANScannerService.calculateIPRange(ip: "10.0.0.1", mask: "255.255.252.0")
        XCTAssertEqual(range.count, 1022) // /22 = 1024 - 2
    }

    func testCalculateIPRangeTooLargeSlash21() {
        // /21 = 2048 hôtes — doit retourner vide
        let range = LANScannerService.calculateIPRange(ip: "10.0.0.1", mask: "255.255.248.0")
        XCTAssertTrue(range.isEmpty, "Un sous-réseau /21 ne devrait pas être accepté")
    }

    func testCalculateIPRangeInvalidIP() {
        let range = LANScannerService.calculateIPRange(ip: "invalid", mask: "255.255.255.0")
        XCTAssertTrue(range.isEmpty)
    }

    func testCalculateIPRangeInvalidMask() {
        let range = LANScannerService.calculateIPRange(ip: "192.168.1.1", mask: "invalid")
        XCTAssertTrue(range.isEmpty)
    }

    // MARK: - IP Conversion

    func testIpToUInt32() {
        XCTAssertEqual(LANScannerService.ipToUInt32("192.168.1.1"), 3232235777)
        XCTAssertEqual(LANScannerService.ipToUInt32("0.0.0.0"), 0)
        XCTAssertEqual(LANScannerService.ipToUInt32("255.255.255.255"), 4294967295)
        XCTAssertEqual(LANScannerService.ipToUInt32("10.0.0.1"), 167772161)
    }

    func testUint32ToIP() {
        XCTAssertEqual(LANScannerService.uint32ToIP(3232235777), "192.168.1.1")
        XCTAssertEqual(LANScannerService.uint32ToIP(0), "0.0.0.0")
        XCTAssertEqual(LANScannerService.uint32ToIP(4294967295), "255.255.255.255")
    }

    func testIPConversionRoundTrip() {
        let ips = ["192.168.1.1", "10.0.0.1", "172.16.0.100", "8.8.8.8"]
        for ip in ips {
            XCTAssertEqual(LANScannerService.uint32ToIP(LANScannerService.ipToUInt32(ip)), ip)
        }
    }

    // MARK: - ARP Table Parsing

    func testParseARPOutputStandard() {
        let output = """
        gateway (192.168.1.1) at aa:bb:cc:dd:ee:ff on en0 ifscope [ethernet]
        ? (192.168.1.42) at 11:22:33:44:55:66 on en0 ifscope [ethernet]
        myhost.local (192.168.1.100) at ab:cd:ef:01:23:45 on en0 ifscope [ethernet]
        """
        let results = LANScannerService.parseARPOutput(output)
        XCTAssertEqual(results.count, 3)

        XCTAssertEqual(results[0].ip, "192.168.1.1")
        XCTAssertEqual(results[0].mac, "aa:bb:cc:dd:ee:ff")
        XCTAssertEqual(results[0].hostname, "gateway")

        XCTAssertEqual(results[1].ip, "192.168.1.42")
        XCTAssertEqual(results[1].mac, "11:22:33:44:55:66")
        XCTAssertNil(results[1].hostname) // "?" → nil

        XCTAssertEqual(results[2].ip, "192.168.1.100")
        XCTAssertEqual(results[2].hostname, "myhost.local")
    }

    func testParseARPOutputIncompleteEntry() {
        let output = "? (192.168.1.50) at (incomplete) on en0 ifscope [ethernet]\n"
        let results = LANScannerService.parseARPOutput(output)
        XCTAssertTrue(results.isEmpty, "Entrées ARP incomplètes doivent être ignorées")
    }

    func testParseARPOutputFilterByInterface() {
        let output = """
        ? (192.168.1.1) at aa:bb:cc:dd:ee:ff on en0 ifscope [ethernet]
        ? (10.0.0.1) at 11:22:33:44:55:66 on en1 ifscope [ethernet]
        """
        let results = LANScannerService.parseARPOutput(output, filterInterface: "en0")
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].ip, "192.168.1.1")
    }

    func testParseARPOutputEmpty() {
        let results = LANScannerService.parseARPOutput("")
        XCTAssertTrue(results.isEmpty)
    }

    // MARK: - RTT Parsing

    func testParseRTTStandard() {
        let output = "64 bytes from 192.168.1.1: icmp_seq=0 ttl=64 time=1.234 ms"
        let rtt = LANScannerService.parseRTT(from: output)
        XCTAssertNotNil(rtt)
        XCTAssertEqual(rtt!, 1.234, accuracy: 0.001)
    }

    func testParseRTTInteger() {
        let output = "64 bytes from 8.8.8.8: icmp_seq=0 ttl=115 time=12 ms"
        let rtt = LANScannerService.parseRTT(from: output)
        XCTAssertNotNil(rtt)
        XCTAssertEqual(rtt!, 12.0, accuracy: 0.001)
    }

    func testParseRTTLessThan() {
        // Certaines implémentations de ping utilisent "time<1 ms"
        let output = "64 bytes from 192.168.1.1: icmp_seq=0 ttl=64 time<1 ms"
        let rtt = LANScannerService.parseRTT(from: output)
        XCTAssertNotNil(rtt)
        XCTAssertEqual(rtt!, 1.0, accuracy: 0.001)
    }

    func testParseRTTNoMatch() {
        let rtt = LANScannerService.parseRTT(from: "Request timeout")
        XCTAssertNil(rtt)
    }

    // MARK: - LANHost Model

    func testLANHostDisplayName() {
        var host = LANHost(
            ipAddress: "192.168.1.1", hostname: nil, macAddress: nil,
            responseTime: nil, isReachable: false, bonjourServices: [],
            discoveredAt: Date()
        )
        XCTAssertEqual(host.displayName, "192.168.1.1")

        host.hostname = "gateway.local"
        XCTAssertEqual(host.displayName, "gateway.local")
    }

    func testLANHostResponseTimeDisplay() {
        var host = LANHost(
            ipAddress: "192.168.1.1", hostname: nil, macAddress: nil,
            responseTime: nil, isReachable: false, bonjourServices: [],
            discoveredAt: Date()
        )
        XCTAssertEqual(host.responseTimeDisplay, "—")

        host.responseTime = 1.234
        XCTAssertEqual(host.responseTimeDisplay, "1.2 ms")
    }

    func testLANHostMacDisplay() {
        var host = LANHost(
            ipAddress: "192.168.1.1", hostname: nil, macAddress: nil,
            responseTime: nil, isReachable: false, bonjourServices: [],
            discoveredAt: Date()
        )
        XCTAssertEqual(host.macDisplay, "—")

        host.macAddress = "aa:bb:cc:dd:ee:ff"
        XCTAssertEqual(host.macDisplay, "aa:bb:cc:dd:ee:ff")
    }

    func testLANHostServicesDisplay() {
        var host = LANHost(
            ipAddress: "192.168.1.1", hostname: nil, macAddress: nil,
            responseTime: nil, isReachable: false, bonjourServices: [],
            discoveredAt: Date()
        )
        XCTAssertEqual(host.servicesDisplay, "—")

        host.bonjourServices = ["_http._tcp", "_ssh._tcp"]
        XCTAssertEqual(host.servicesDisplay, "_http._tcp, _ssh._tcp")
    }

    func testLANHostHashable() {
        let host1 = LANHost.mockReachable
        let host2 = LANHost.mockUnreachable
        XCTAssertNotEqual(host1, host2)

        var set = Set<LANHost>()
        set.insert(host1)
        set.insert(host2)
        XCTAssertEqual(set.count, 2)
    }

    // MARK: - serviceNameToLocalHostname

    func testServiceNameSimple() {
        XCTAssertEqual(LANScannerService.serviceNameToLocalHostname("Freebox Server"), "Freebox-Server")
    }

    func testServiceNameWithEmoji() {
        XCTAssertEqual(LANScannerService.serviceNameToLocalHostname("MacBook Pro Nathan 🦔"), "MacBook-Pro-Nathan")
    }

    func testServiceNameAlreadyHyphenated() {
        XCTAssertEqual(LANScannerService.serviceNameToLocalHostname("My-NAS"), "My-NAS")
    }

    func testServiceNameSingleWord() {
        XCTAssertEqual(LANScannerService.serviceNameToLocalHostname("iPhone"), "iPhone")
    }

    func testServiceNameEmpty() {
        XCTAssertEqual(LANScannerService.serviceNameToLocalHostname(""), "")
    }

    func testServiceNameOnlyEmoji() {
        // Émoji seul → vide après filtrage
        XCTAssertEqual(LANScannerService.serviceNameToLocalHostname("🦔🐱"), "")
    }

    // MARK: - LANScannerViewModel Defaults

    @MainActor
    func testViewModelDefaults() {
        let ns = NetworkService()
        let vm = LANScannerViewModel(networkService: ns, wolStore: WoLStore(storageURL: tempURL))

        XCTAssertFalse(vm.isScanning)
        XCTAssertEqual(vm.scanProgress, 0)
        XCTAssertEqual(vm.scannedCount, 0)
        XCTAssertEqual(vm.totalCount, 0)
        XCTAssertTrue(vm.hosts.isEmpty)
        XCTAssertNil(vm.errorMessage)
        XCTAssertEqual(vm.sortOrder, .byIP)
        XCTAssertEqual(vm.reachableCount, 0)
        XCTAssertEqual(vm.durationDisplay, "—")
    }

    @MainActor
    func testViewModelSortOrders() {
        XCTAssertEqual(LANScannerViewModel.SortOrder.allCases.count, 3)
    }

    @MainActor
    func testViewModelSubnetRangeNoInterface() {
        let ns = NetworkService()
        let vm = LANScannerViewModel(networkService: ns, wolStore: WoLStore(storageURL: tempURL))
        vm.selectedInterface = nil
        XCTAssertEqual(vm.subnetRangeDisplay, "—")
    }
}
