import Foundation
import Darwin

// MARK: - WoLService
// Sends Wake-on-LAN magic packets through BSD sockets.
// Works without root privileges.

enum WoLService {

    /// Sends a WoL magic packet to the given MAC address.
    /// Magic packet = 6 bytes 0xFF + MAC address repeated 16 times = 102 bytes.
    /// Sent as a UDP broadcast on port 9.
    static func wake(macAddress: String, broadcastAddress: String = "255.255.255.255") throws {
        let macBytes = try parseMACAddress(macAddress)
        let packet = buildMagicPacket(macBytes: macBytes)
        try sendUDPBroadcast(packet: packet, broadcastAddress: broadcastAddress, port: 9)
        ResoLogger.scanner.info("WoL magic packet sent to \(macAddress) via \(broadcastAddress)")
    }

    // MARK: - Internal

    /// Parses a MAC address (formats: "aa:bb:cc:dd:ee:ff" or "aa-bb-cc-dd-ee-ff").
    static func parseMACAddress(_ mac: String) throws -> [UInt8] {
        let cleaned = mac.replacingOccurrences(of: "-", with: ":")
        let parts = cleaned.split(separator: ":").compactMap { UInt8($0, radix: 16) }
        guard parts.count == 6 else {
            throw AppError.scannerError(String(localized: "Invalid MAC address: \(mac)"))
        }
        return parts
    }

    /// Builds the 102-byte magic packet.
    static func buildMagicPacket(macBytes: [UInt8]) -> [UInt8] {
        var packet: [UInt8] = Array(repeating: 0xFF, count: 6)
        for _ in 0..<16 {
            packet.append(contentsOf: macBytes)
        }
        return packet
    }

    /// Sends a UDP broadcast packet.
    private static func sendUDPBroadcast(packet: [UInt8], broadcastAddress: String, port: UInt16) throws {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else {
            throw AppError.networkApplyError(String(localized: "could not create the UDP socket"))
        }
        defer { close(fd) }

        // Enable broadcast
        var broadcast: Int32 = 1
        guard setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &broadcast, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            throw AppError.networkApplyError(String(localized: "could not enable SO_BROADCAST"))
        }

        // Destination address
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr(broadcastAddress)

        // Sending
        let result = packet.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: &addr) { addrPtr in
                addrPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPtr in
                    sendto(fd, buffer.baseAddress, buffer.count, 0, sockaddrPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }

        guard result >= 0 else {
            throw AppError.networkApplyError(String(localized: "could not send the Wake-on-LAN packet (errno: \(errno))"))
        }
    }
}
