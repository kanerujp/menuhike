import Foundation
import SystemConfiguration

nonisolated enum NetworkAddress {
    /// The Mac's address on the local network. With a VPN on, this stays the Wi-Fi or Ethernet address.
    static func local() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var found: [(name: String, address: String)] = []
        var next = list
        while let item = next?.pointee {
            next = item.ifa_next
            guard let address = item.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  item.ifa_flags & UInt32(IFF_UP | IFF_RUNNING) == UInt32(IFF_UP | IFF_RUNNING), item.ifa_flags & UInt32(IFF_LOOPBACK) == 0 else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            found.append((String(cString: item.ifa_name), String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)))
        }
        return choose(found, primary: primaryInterface())
    }

    static func choose(_ found: [(name: String, address: String)], primary: String?) -> String? {
        let usable = found.filter { !$0.address.hasPrefix("169.254.") }
        let wired = usable.filter { $0.name.hasPrefix("en") }
        return (wired.first { $0.name == primary } ?? wired.first ?? usable.first { $0.name == primary })?.address
    }

    /// Changes when the Mac joins another network or a VPN takes over.
    static func signature() -> String { "\(primaryInterface() ?? "-") \(local() ?? "-")" }

    private static func primaryInterface() -> String? {
        (SCDynamicStoreCopyValue(nil, "State:/Network/Global/IPv4" as CFString) as? [String: Any])?["PrimaryInterface"] as? String
    }
}
