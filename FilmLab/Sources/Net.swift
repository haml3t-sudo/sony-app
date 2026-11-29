import Foundation

enum NetUtil {
    static func clean(_ s: String) -> String {
        var r = s
        if let i = r.firstIndex(of: "%") { r = String(r[..<i]) }
        if r.hasPrefix("::ffff:") { r = String(r.dropFirst(7)) }
        return r
    }

    /// IPv4 of Wi-Fi (en0) or Personal Hotspot bridge (bridge100).
    static func wifiAddress() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var found: [String: String] = [:]
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let ifa = p.pointee
            if let sa = ifa.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: ifa.ifa_name)
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    found[name] = String(cString: host)
                }
            }
            ptr = ifa.ifa_next
        }
        return found["bridge100"] ?? found["en0"] ?? found.first { $0.key.hasPrefix("en") }?.value
    }
}
