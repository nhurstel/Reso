import XCTest
@testable import Reso

// MARK: - WoLService Tests

final class WoLServiceTests: XCTestCase {

    // MARK: - parseMACAddress

    func test_parseMACAddress_colonFormat() throws {
        let bytes = try WoLService.parseMACAddress("aa:bb:cc:dd:ee:ff")
        XCTAssertEqual(bytes, [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF])
    }

    func test_parseMACAddress_dashFormat() throws {
        let bytes = try WoLService.parseMACAddress("AA-BB-CC-DD-EE-FF")
        XCTAssertEqual(bytes, [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF])
    }

    func test_parseMACAddress_mixedCase() throws {
        let bytes = try WoLService.parseMACAddress("aA:Bb:cC:Dd:eE:fF")
        XCTAssertEqual(bytes, [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF])
    }

    func test_parseMACAddress_invalid_5octets() {
        XCTAssertThrowsError(try WoLService.parseMACAddress("aa:bb:cc:dd:ee")) { error in
            guard case AppError.scannerError = error else {
                return XCTFail("Erreur attendue : AppError.scannerError, reçu : \(error)")
            }
        }
    }

    func test_parseMACAddress_invalid_empty() {
        XCTAssertThrowsError(try WoLService.parseMACAddress("")) { error in
            guard case AppError.scannerError = error else {
                return XCTFail("Erreur attendue : AppError.scannerError, reçu : \(error)")
            }
        }
    }

    func test_parseMACAddress_invalid_chars() {
        // "GG" n'est pas un octet hexadécimal valide
        XCTAssertThrowsError(try WoLService.parseMACAddress("GG:HH:II:JJ:KK:LL")) { error in
            guard case AppError.scannerError = error else {
                return XCTFail("Erreur attendue : AppError.scannerError, reçu : \(error)")
            }
        }
    }

    // MARK: - buildMagicPacket

    func test_buildMagicPacket_length() {
        let mac: [UInt8] = [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF]
        let packet = WoLService.buildMagicPacket(macBytes: mac)
        // 6 octets d'en-tête + 16 répétitions × 6 octets = 102
        XCTAssertEqual(packet.count, 102)
    }

    func test_buildMagicPacket_header() {
        let mac: [UInt8] = [0x11, 0x22, 0x33, 0x44, 0x55, 0x66]
        let packet = WoLService.buildMagicPacket(macBytes: mac)
        let header = Array(packet.prefix(6))
        XCTAssertEqual(header, [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF])
    }

    func test_buildMagicPacket_mac_repeated() {
        let mac: [UInt8] = [0x11, 0x22, 0x33, 0x44, 0x55, 0x66]
        let packet = WoLService.buildMagicPacket(macBytes: mac)
        // Les 6 octets d'en-tête sont ignorés, on vérifie les 16 répétitions suivantes
        for repetition in 0..<16 {
            let start = 6 + repetition * 6
            let slice = Array(packet[start..<(start + 6)])
            XCTAssertEqual(
                slice, mac,
                "Répétition \(repetition) incorrecte : attendu \(mac), reçu \(slice)"
            )
        }
    }
}
