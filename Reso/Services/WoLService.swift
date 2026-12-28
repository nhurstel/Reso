import Foundation
import Darwin

// MARK: - WoLService
// Envoi de magic packets Wake-on-LAN via sockets BSD.
// Fonctionne sans privilèges root.

enum WoLService {

    /// Envoie un magic packet WoL à l'adresse MAC donnée.
    /// Le magic packet = 6 octets 0xFF + MAC address répétée 16 fois = 102 octets.
    /// Envoyé en UDP broadcast sur le port 9.
    static func wake(macAddress: String, broadcastAddress: String = "255.255.255.255") throws {
        let macBytes = try parseMACAddress(macAddress)
        let packet = buildMagicPacket(macBytes: macBytes)
        try sendUDPBroadcast(packet: packet, broadcastAddress: broadcastAddress, port: 9)
        ResoLogger.scanner.info("WoL magic packet envoyé à \(macAddress) via \(broadcastAddress)")
    }

    // MARK: - Internal

    /// Parse une adresse MAC (formats : "aa:bb:cc:dd:ee:ff" ou "aa-bb-cc-dd-ee-ff").
    static func parseMACAddress(_ mac: String) throws -> [UInt8] {
        let cleaned = mac.replacingOccurrences(of: "-", with: ":")
        let parts = cleaned.split(separator: ":").compactMap { UInt8($0, radix: 16) }
        guard parts.count == 6 else {
            throw AppError.scannerError("Adresse MAC invalide : \(mac)")
        }
        return parts
    }

    /// Construit le magic packet de 102 octets.
    static func buildMagicPacket(macBytes: [UInt8]) -> [UInt8] {
        var packet: [UInt8] = Array(repeating: 0xFF, count: 6)
        for _ in 0..<16 {
            packet.append(contentsOf: macBytes)
        }
        return packet
    }

    /// Envoie un paquet UDP en broadcast.
    private static func sendUDPBroadcast(packet: [UInt8], broadcastAddress: String, port: UInt16) throws {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else {
            throw AppError.networkApplyError("création du socket UDP impossible")
        }
        defer { close(fd) }

        // Activer le broadcast
        var broadcast: Int32 = 1
        guard setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &broadcast, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            throw AppError.networkApplyError("activation de SO_BROADCAST impossible")
        }

        // Adresse de destination
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr(broadcastAddress)

        // Envoi
        let result = packet.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: &addr) { addrPtr in
                addrPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPtr in
                    sendto(fd, buffer.baseAddress, buffer.count, 0, sockaddrPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }

        guard result >= 0 else {
            throw AppError.networkApplyError("envoi du paquet Wake-on-LAN impossible (errno : \(errno))")
        }
    }
}
