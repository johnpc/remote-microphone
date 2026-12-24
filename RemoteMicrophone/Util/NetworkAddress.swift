import Foundation

/// Finds the phone's Wi-Fi IPv4 address so the user can type it into the PC client.
enum NetworkAddress {
    static let wifiInterface = "en0"

    static func wifiIPv4() -> String? {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return nil }
        defer { freeifaddrs(pointer) }
        var candidates: [(name: String, address: String)] = []
        for item in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let addr = item.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  (Int32(item.pointee.ifa_flags) & IFF_UP) != 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            candidates.append((String(cString: item.pointee.ifa_name), String(cString: host)))
        }
        return pick(from: candidates)
    }

    /// Prefers Wi-Fi (`en0`), then any other private LAN address, never loopback.
    static func pick(from candidates: [(name: String, address: String)]) -> String? {
        let usable = candidates.filter { $0.name != "lo0" && !$0.address.hasPrefix("127.") && !$0.address.hasPrefix("169.254.") }
        if let wifi = usable.first(where: { $0.name == wifiInterface }) { return wifi.address }
        return usable.first?.address
    }
}
