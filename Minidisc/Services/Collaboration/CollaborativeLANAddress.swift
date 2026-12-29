import Darwin
import Foundation

nonisolated struct CollaborativeNetworkInterface: Sendable, Equatable, Hashable {
    var name: String
    var ipv4: String
}

nonisolated enum CollaborativeLANKind: String, Sendable, Equatable {
    case wifi
    case hotspot
    case other
}

nonisolated struct CollaborativeLANEndpoint: Sendable, Equatable, Hashable {
    var interfaceName: String
    var ipv4: String
    var kind: CollaborativeLANKind

    var displayLabel: String {
        switch kind {
        case .wifi: "Wi-Fi"
        case .hotspot: "Personal Hotspot"
        case .other: interfaceName
        }
    }
}

/// Picks the IPv4 address passengers should open. Wi-Fi (`en0`) wins when the
/// host is on a LAN; Personal Hotspot (`bridge100` / `172.20.10.0/28`) is used
/// in the car when that is the only reachable interface. Cellular (`pdp_ip*`),
/// loopback, link-local, and Apple Wireless Direct (`awdl0`) are ignored
/// because a passenger browser cannot route to them.
nonisolated enum CollaborativeLANAddressSelector {
    static func currentInterfaces() -> [CollaborativeNetworkInterface] {
        var addresses: [CollaborativeNetworkInterface] = []
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return [] }
        defer { freeifaddrs(pointer) }

        var current: UnsafeMutablePointer<ifaddrs>? = first
        while let iface = current {
            defer { current = iface.pointee.ifa_next }
            guard let addr = iface.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = utf8CString(iface.pointee.ifa_name)
            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(
                addr,
                socklen_t(addr.pointee.sa_len),
                &hostname,
                socklen_t(hostname.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            guard result == 0 else { continue }
            let ipv4 = utf8CString(hostname)
            addresses.append(CollaborativeNetworkInterface(name: name, ipv4: ipv4))
        }
        return addresses
    }

    static func candidates(from interfaces: [CollaborativeNetworkInterface]) -> [CollaborativeLANEndpoint] {
        var seen = Set<String>()
        var endpoints: [CollaborativeLANEndpoint] = []
        for iface in interfaces {
            guard isUsablePassengerAddress(iface) else { continue }
            let key = "\(iface.name)|\(iface.ipv4)"
            guard seen.insert(key).inserted else { continue }
            endpoints.append(
                CollaborativeLANEndpoint(
                    interfaceName: iface.name,
                    ipv4: iface.ipv4,
                    kind: kind(for: iface)
                )
            )
        }
        return endpoints.sorted { lhs, rhs in
            rank(lhs) < rank(rhs)
        }
    }

    static func select(
        from interfaces: [CollaborativeNetworkInterface],
        preferHotspot: Bool = false
    ) -> CollaborativeLANEndpoint? {
        let available = candidates(from: interfaces)
        if preferHotspot, let hotspot = available.first(where: { $0.kind == .hotspot }) {
            return hotspot
        }
        if let wifi = available.first(where: { $0.kind == .wifi && $0.interfaceName == "en0" }) {
            return wifi
        }
        if let wifi = available.first(where: { $0.kind == .wifi }) {
            return wifi
        }
        if let hotspot = available.first(where: { $0.kind == .hotspot }) {
            return hotspot
        }
        return available.first
    }

    /// `String(cString:)` is deprecated; decode UTF-8 up to the terminating NUL.
    private static func utf8CString(_ pointer: UnsafePointer<CChar>) -> String {
        let length = strlen(pointer)
        let bytes = UnsafeRawPointer(pointer).assumingMemoryBound(to: UInt8.self)
        return String(decoding: UnsafeBufferPointer(start: bytes, count: length), as: UTF8.self)
    }

    private static func utf8CString(_ buffer: [CChar]) -> String {
        let length = buffer.firstIndex(of: 0) ?? buffer.count
        return String(decoding: buffer.prefix(length).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    static func isPrivateIPv4(_ address: String) -> Bool {
        let parts = address.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4 else { return false }
        if parts[0] == 10 { return true }
        if parts[0] == 192 && parts[1] == 168 { return true }
        if parts[0] == 172 && (16...31).contains(parts[1]) { return true }
        if parts[0] == 127 { return true }
        return false
    }

    static func isHotspotIPv4(_ address: String) -> Bool {
        let parts = address.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4 else { return false }
        return parts[0] == 172 && parts[1] == 20 && parts[2] == 10
    }

    private static func isUsablePassengerAddress(_ iface: CollaborativeNetworkInterface) -> Bool {
        let name = iface.name.lowercased()
        if name == "lo0" || name.hasPrefix("lo") { return false }
        if name.hasPrefix("pdp_ip") || name.hasPrefix("utun") || name.hasPrefix("ipsec") { return false }
        if name.hasPrefix("awdl") || name.hasPrefix("llw") { return false }
        if iface.ipv4.hasPrefix("127.") || iface.ipv4.hasPrefix("169.254.") { return false }
        return isPrivateIPv4(iface.ipv4) || isHotspotIPv4(iface.ipv4)
    }

    private static func kind(for iface: CollaborativeNetworkInterface) -> CollaborativeLANKind {
        let name = iface.name.lowercased()
        if name.hasPrefix("bridge") || isHotspotIPv4(iface.ipv4) { return .hotspot }
        if name.hasPrefix("en") { return .wifi }
        return .other
    }

    private static func rank(_ endpoint: CollaborativeLANEndpoint) -> Int {
        switch (endpoint.kind, endpoint.interfaceName) {
        case (.wifi, "en0"): 0
        case (.wifi, _): 1
        case (.hotspot, "bridge100"): 2
        case (.hotspot, _): 3
        case (.other, _): 4
        }
    }
}

nonisolated enum CollaborativeBrowserJoinLink {
    static func url(
        host: String,
        port: UInt16,
        token: String,
        sessionID: String,
        peerName: String,
        pin: String
    ) -> URL? {
        var components = URLComponents()
        components.scheme = "http"
        components.host = host
        components.port = Int(port)
        components.path = "/"
        components.queryItems = [
            URLQueryItem(name: "t", value: token),
            URLQueryItem(name: "session", value: sessionID),
            URLQueryItem(name: "peer", value: peerName),
            URLQueryItem(name: "pin", value: pin)
        ]
        return components.url
    }

    /// Standard `WIFI:` payload. iOS does not expose the Personal Hotspot
    /// password to apps, so this is only built from values the host typed.
    static func wifiQRPayload(ssid: String, password: String) -> String? {
        let trimmedSSID = ssid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSSID.isEmpty else { return nil }
        let escapedSSID = escapeWIFI(trimmedSSID)
        let escapedPassword = escapeWIFI(password)
        if password.isEmpty {
            return "WIFI:T:nopass;S:\(escapedSSID);;"
        }
        return "WIFI:T:WPA;S:\(escapedSSID);P:\(escapedPassword);;"
    }

    private static func escapeWIFI(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: ":", with: "\\:")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
