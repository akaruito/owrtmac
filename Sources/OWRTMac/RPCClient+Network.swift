import CryptoKit
import Darwin
import Foundation

struct WirelessClient: Identifiable, Equatable {
    let mac: String
    let interface: String
    let signal: Int?
    let noise: Int?
    let rxRate: Int?
    let txRate: Int?
    let connectedSeconds: Int?
    let hostname: String?
    let ipAddress: String?
    var id: String { "\(interface):\(mac.uppercased())" }
}

struct WirelessRadioConfig: Identifiable, Equatable {
    let name: String
    let channel: String
    let htmode: String
    let txpower: String
    let country: String
    let disabled: Bool
    let revision: String
    var id: String { name }
}

struct InterfaceConfig: Identifiable, Equatable {
    let id: String
    let proto: String
    let ipaddr: String
    let netmask: String
    let gateway: String
    let dns: [String]
    let device: String
    let mtu: String
    let revision: String
}

struct RouteEntry: Identifiable, Equatable {
    let id: String
    let destination: String
    let gateway: String?
    let device: String?
    let protocolName: String?
    let metric: String?
    let isIPv6: Bool
}

struct StaticRoute: Identifiable, Equatable {
    let id: String
    let interface: String
    let target: String
    let netmask: String
    let gateway: String
    let metric: String
    let revision: String
}

struct NeighborEntry: Identifiable, Equatable {
    let id: String
    let ip: String
    let device: String
    let mac: String?
    let state: String
}

struct WireGuardConfiguredPeer: Identifiable, Equatable {
    let id: String
    let interface: String
    let description: String
    let publicKey: String
    let presharedKeyPresent: Bool
    let allowedIPs: [String]
    let endpointHost: String
    let endpointPort: String
    let persistentKeepalive: String
    let routeAllowedIPs: Bool
    let revision: String
}

struct WireGuardKeyPair: Equatable {
    var privateKey: String
    var publicKey: String
}

struct DNSDomainEntry: Identifiable, Equatable {
    let id: String
    let name: String
    let ip: String
    let revision: String
}

struct DNSMasqSettings: Equatable {
    let section: String
    let servers: [String]
    let localDomain: String
    let rebindProtection: Bool
    let revision: String
}

extension RPCClient {
    static func sha256Revision(of dictionary: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: dictionary, options: [.sortedKeys])
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func isValidIPv4(_ value: String) -> Bool {
        var address = in_addr()
        return value.withCString { inet_pton(AF_INET, $0, &address) } == 1
    }

    static func isValidIPv6(_ value: String) -> Bool {
        var address = in6_addr()
        return value.withCString { inet_pton(AF_INET6, $0, &address) } == 1
    }

    static func isValidIP(_ value: String) -> Bool {
        isValidIPv4(value) || isValidIPv6(value)
    }

    static func isValidMAC(_ value: String) -> Bool {
        value.range(of: "^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$", options: .regularExpression) != nil
    }

    static func isValidHostname(_ value: String) -> Bool {
        let labels = value.split(separator: ".", omittingEmptySubsequences: false)
        return !value.isEmpty && value.utf8.count <= 253 && labels.allSatisfy { label in
            !label.isEmpty && label.utf8.count <= 63 && label.first != "-" && label.last != "-" &&
            label.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 }
        }
    }

    static func isValidWireGuardKey(_ value: String) -> Bool {
        guard value.count == 44, let data = Data(base64Encoded: value) else { return false }
        return data.count == 32
    }

    static func isValidCIDR(_ value: String) -> Bool {
        let parts = value.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, let prefix = Int(parts[1]) else { return false }
        let ip = String(parts[0])
        if isValidIPv4(ip) { return (0...32).contains(prefix) }
        if isValidIPv6(ip) { return (0...128).contains(prefix) }
        return false
    }

    static func generateWireGuardKeyPair() -> WireGuardKeyPair {
        let privateKey = Curve25519.KeyAgreement.PrivateKey()
        return WireGuardKeyPair(
            privateKey: privateKey.rawRepresentation.base64EncodedString(),
            publicKey: privateKey.publicKey.rawRepresentation.base64EncodedString()
        )
    }

    // MARK: - Wireless Clients & Radio Configuration

    func wirelessClients(token: String, interfaces: [String]) async throws -> [WirelessClient] {
        let leasesByMAC: [String: DHCPLease]
        if let leases = try? await dhcpLeases(token: token) {
            leasesByMAC = Dictionary(
                leases.compactMap { lease -> (String, DHCPLease)? in
                    guard !lease.isIPv6, let mac = lease.identifier else { return nil }
                    return (mac.uppercased(), lease)
                },
                uniquingKeysWith: { first, _ in first }
            )
        } else {
            leasesByMAC = [:]
        }

        var collected: [WirelessClient] = []
        for interface in interfaces where !interface.isEmpty && !interface.contains("/") && !interface.contains(".") {
            if let hostapd = try? await call(token: token, object: "hostapd.\(interface)", method: "get_clients"),
               let clients = hostapd["clients"] as? [String: [String: Any]] {
                for (mac, info) in clients {
                    let lease = leasesByMAC[mac.uppercased()]
                    let bytes = info["bytes"] as? [String: Any]
                    _ = bytes
                    let rxRate = ((info["rate"] as? [String: Any])?["rx"] as? Int)
                    let txRate = ((info["rate"] as? [String: Any])?["tx"] as? Int)
                    collected.append(WirelessClient(
                        mac: mac.uppercased(),
                        interface: interface,
                        signal: info["signal"] as? Int,
                        noise: info["noise"] as? Int,
                        rxRate: rxRate,
                        txRate: txRate,
                        connectedSeconds: info["connected_time"] as? Int,
                        hostname: lease?.hostname,
                        ipAddress: lease?.addresses.first
                    ))
                }
                continue
            }
            if let iwinfo = try? await call(token: token, object: "iwinfo", method: "assoclist", arguments: ["device": interface]),
               let results = iwinfo["results"] as? [[String: Any]] {
                for item in results {
                    guard let mac = item["mac"] as? String else { continue }
                    let lease = leasesByMAC[mac.uppercased()]
                    let rxRate = (item["rx"] as? [String: Any])?["rate"] as? Int
                    let txRate = (item["tx"] as? [String: Any])?["rate"] as? Int
                    collected.append(WirelessClient(
                        mac: mac.uppercased(),
                        interface: interface,
                        signal: item["signal"] as? Int,
                        noise: item["noise"] as? Int,
                        rxRate: rxRate,
                        txRate: txRate,
                        connectedSeconds: item["connected_time"] as? Int,
                        hostname: lease?.hostname,
                        ipAddress: lease?.addresses.first
                    ))
                }
            }
        }
        return collected.sorted {
            let left = $0.hostname ?? $0.mac
            let right = $1.hostname ?? $1.mac
            return left.localizedStandardCompare(right) == .orderedAscending
        }
    }

    func disconnectWirelessClient(token: String, interface: String, mac: String) async throws {
        guard !interface.isEmpty, !interface.contains("/"), !interface.contains("."), Self.isValidMAC(mac) else {
            throw RPCError.server("Enter a valid wireless interface and MAC address.")
        }
        _ = try await call(token: token, object: "hostapd.\(interface)", method: "del_client", arguments: [
            "addr": mac.lowercased(),
            "reason": 5,
            "deauth": true,
            "ban_time": 0
        ])
    }

    func wirelessRadioConfigs(token: String) async throws -> [WirelessRadioConfig] {
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": "wireless", "type": "wifi-device"])
        guard let values = result["values"] as? [String: [String: Any]] else { throw RPCError.invalidResponse }
        return try values.map { name, raw in
            let revision = try Self.sha256Revision(of: raw)
            return WirelessRadioConfig(
                name: name,
                channel: raw["channel"] as? String ?? "auto",
                htmode: raw["htmode"] as? String ?? "",
                txpower: raw["txpower"] as? String ?? "",
                country: raw["country"] as? String ?? "",
                disabled: (raw["disabled"] as? String) == "1",
                revision: revision
            )
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func stageWirelessRadio(token: String, original: WirelessRadioConfig, channel: String,
                            htmode: String, txpower: String, country: String, disabled: Bool) async throws {
        let validChannel = channel == "auto" || (UInt16(channel).map { $0 > 0 } ?? false)
        let validCountry = country.isEmpty || country.range(of: "^[A-Z]{2}$", options: .regularExpression) != nil
        let validPower = txpower.isEmpty || (Int(txpower).map { (0...30).contains($0) } ?? false)
        let validHT = htmode.isEmpty || htmode.range(of: "^[A-Za-z0-9_+]+$", options: .regularExpression) != nil
        guard validChannel, validCountry, validPower, validHT else {
            throw RPCError.server("Enter a valid channel, country code (e.g. US), HT mode, and TX power (0–30 dBm).")
        }
        let current = try await wirelessRadioConfigs(token: token)
        guard current.contains(original) else {
            throw RPCError.server("The wireless radio configuration changed. Refresh and try again.")
        }
        try await ensureNoStagedChanges(token: token)
        var values: [String: String] = [:]
        if channel != original.channel { values["channel"] = channel }
        if htmode != original.htmode { values["htmode"] = htmode }
        if txpower != original.txpower { values["txpower"] = txpower }
        if country != original.country { values["country"] = country }
        if disabled != original.disabled { values["disabled"] = disabled ? "1" : "0" }
        guard !values.isEmpty else { return }
        _ = try await call(token: token, object: "uci", method: "set", arguments: ["config": "wireless", "section": original.name, "values": values])
    }

    func wirelessNetworkKey(token: String, section: String) async throws -> String {
        guard !section.isEmpty else { throw RPCError.invalidResponse }
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": "wireless", "section": section])
        guard let values = result["values"] as? [String: Any], values[".type"] as? String == "wifi-iface" else {
            throw RPCError.server("The wireless network configuration is no longer available.")
        }
        return values["key"] as? String ?? ""
    }

    // MARK: - Interfaces, Routing & ARP

    func interfaceConfigs(token: String) async throws -> [InterfaceConfig] {
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": "network", "type": "interface"])
        guard let values = result["values"] as? [String: [String: Any]] else { throw RPCError.invalidResponse }
        return try values.map { name, raw in
            let revision = try Self.sha256Revision(of: raw)
            let dnsList: [String]
            if let list = raw["dns"] as? [String] {
                dnsList = list
            } else if let str = raw["dns"] as? String {
                dnsList = str.split(whereSeparator: \.isWhitespace).map(String.init)
            } else {
                dnsList = []
            }
            return InterfaceConfig(
                id: name,
                proto: raw["proto"] as? String ?? "none",
                ipaddr: raw["ipaddr"] as? String ?? "",
                netmask: raw["netmask"] as? String ?? "",
                gateway: raw["gateway"] as? String ?? "",
                dns: dnsList,
                device: raw["device"] as? String ?? (raw["ifname"] as? String ?? ""),
                mtu: raw["mtu"] as? String ?? "",
                revision: revision
            )
        }.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    func stageInterfaceConfig(token: String, original: InterfaceConfig, proto: String, ipaddr: String,
                              netmask: String, gateway: String, dns: [String], mtu: String) async throws {
        guard ["static", "dhcp", "none"].contains(proto) else {
            throw RPCError.server("Only static, dhcp, and none protocols are supported in this editor.")
        }
        if proto == "static" {
            guard Self.isValidIPv4(ipaddr), Self.isValidIPv4(netmask) else {
                throw RPCError.server("Enter a valid IPv4 address and subnet mask.")
            }
            if !gateway.isEmpty && !Self.isValidIPv4(gateway) {
                throw RPCError.server("Enter a valid IPv4 gateway address.")
            }
        }
        for server in dns {
            guard Self.isValidIP(server) else {
                throw RPCError.server("Enter valid IPv4 or IPv6 DNS server addresses.")
            }
        }
        if !mtu.isEmpty {
            guard let mtuValue = Int(mtu), (68...9000).contains(mtuValue) else {
                throw RPCError.server("Enter an MTU between 68 and 9000.")
            }
        }
        let current = try await interfaceConfigs(token: token)
        guard current.contains(original) else {
            throw RPCError.server("The interface configuration changed. Refresh and try again.")
        }
        try await ensureNoStagedChanges(token: token)
        var values: [String: Any] = [:]
        if proto != original.proto { values["proto"] = proto }
        if proto == "static" {
            if ipaddr != original.ipaddr { values["ipaddr"] = ipaddr }
            if netmask != original.netmask { values["netmask"] = netmask }
            if gateway != original.gateway { values["gateway"] = gateway }
        }
        if dns != original.dns { values["dns"] = dns }
        if mtu != original.mtu { values["mtu"] = mtu }
        guard !values.isEmpty else { return }
        _ = try await call(token: token, object: "uci", method: "set", arguments: ["config": "network", "section": original.id, "values": values])
    }

    func routingTable(token: String) async throws -> [RouteEntry] {
        var routes: [RouteEntry] = []
        for (isIPv6, flag) in [(false, "-4"), (true, "-6")] {
            let result = try await call(token: token, object: "file", method: "exec", arguments: [
                "command": "/sbin/ip", "params": [flag, "route", "show"]
            ])
            guard let stdout = result["stdout"] as? String else { continue }
            for (index, rawLine) in stdout.components(separatedBy: .newlines).enumerated() {
                let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !line.isEmpty else { continue }
                let tokens = line.split(separator: " ").map(String.init)
                guard let destination = tokens.first else { continue }
                func value(after key: String) -> String? {
                    guard let idx = tokens.firstIndex(of: key), idx + 1 < tokens.count else { return nil }
                    return tokens[idx + 1]
                }
                routes.append(RouteEntry(
                    id: "\(flag):\(index):\(line)",
                    destination: destination,
                    gateway: value(after: "via"),
                    device: value(after: "dev"),
                    protocolName: value(after: "proto"),
                    metric: value(after: "metric"),
                    isIPv6: isIPv6
                ))
            }
        }
        return routes
    }

    func arpNeighbors(token: String) async throws -> [NeighborEntry] {
        let result = try await call(token: token, object: "file", method: "exec", arguments: [
            "command": "/sbin/ip", "params": ["neigh", "show"]
        ])
        guard let stdout = result["stdout"] as? String else { throw RPCError.invalidResponse }
        return stdout.components(separatedBy: .newlines).enumerated().compactMap { index, rawLine in
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { return nil }
            let tokens = line.split(separator: " ").map(String.init)
            guard let ip = tokens.first else { return nil }
            func value(after key: String) -> String? {
                guard let idx = tokens.firstIndex(of: key), idx + 1 < tokens.count else { return nil }
                return tokens[idx + 1]
            }
            let state = tokens.last ?? ""
            return NeighborEntry(
                id: "\(index):\(ip)",
                ip: ip,
                device: value(after: "dev") ?? "—",
                mac: value(after: "lladdr")?.uppercased(),
                state: state
            )
        }
    }

    func staticRoutes(token: String) async throws -> [StaticRoute] {
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": "network", "type": "route"])
        guard let values = result["values"] as? [String: [String: Any]] else { throw RPCError.invalidResponse }
        return try values.map { id, raw in
            StaticRoute(
                id: id,
                interface: raw["interface"] as? String ?? "",
                target: raw["target"] as? String ?? "",
                netmask: raw["netmask"] as? String ?? "",
                gateway: raw["gateway"] as? String ?? "",
                metric: raw["metric"] as? String ?? "",
                revision: try Self.sha256Revision(of: raw)
            )
        }.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    func stageStaticRoute(token: String, interface: String, target: String, netmask: String, gateway: String, metric: String) async throws {
        guard !interface.isEmpty, Self.isValidIPv4(target),
              (netmask.isEmpty || Self.isValidIPv4(netmask)),
              (gateway.isEmpty || Self.isValidIPv4(gateway)),
              (metric.isEmpty || (Int(metric).map { $0 >= 0 } ?? false)) else {
            throw RPCError.server("Enter a valid interface, IPv4 target, netmask, gateway, and metric.")
        }
        try await ensureNoStagedChanges(token: token)
        var values: [String: Any] = ["interface": interface, "target": target]
        if !netmask.isEmpty { values["netmask"] = netmask }
        if !gateway.isEmpty { values["gateway"] = gateway }
        if !metric.isEmpty { values["metric"] = metric }
        _ = try await call(token: token, object: "uci", method: "add", arguments: ["config": "network", "type": "route", "values": values])
    }

    func stageRemoveStaticRoute(token: String, route: StaticRoute) async throws {
        let current = try await staticRoutes(token: token)
        guard current.contains(route) else {
            throw RPCError.server("The static route changed or was removed. Refresh and try again.")
        }
        try await ensureNoStagedChanges(token: token)
        _ = try await call(token: token, object: "uci", method: "delete", arguments: ["config": "network", "section": route.id])
    }

    // MARK: - WireGuard Peer Management

    func wireGuardConfiguredPeers(token: String, interface: String) async throws -> [WireGuardConfiguredPeer] {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_")
        guard !interface.isEmpty, interface.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw RPCError.server("Invalid WireGuard interface name.")
        }
        let result = try await call(token: token, object: "uci", method: "get", arguments: [
            "config": "network", "type": "wireguard_\(interface)"
        ])
        guard let values = result["values"] as? [String: [String: Any]] else { throw RPCError.invalidResponse }
        return try values.map { id, raw in
            let allowedIPs = (raw["allowed_ips"] as? [String])
                ?? (raw["allowed_ips"] as? String).map { $0.split(whereSeparator: \.isWhitespace).map(String.init) }
                ?? []
            return WireGuardConfiguredPeer(
                id: id,
                interface: interface,
                description: raw["description"] as? String ?? "",
                publicKey: raw["public_key"] as? String ?? "",
                presharedKeyPresent: !((raw["preshared_key"] as? String) ?? "").isEmpty,
                allowedIPs: allowedIPs,
                endpointHost: raw["endpoint_host"] as? String ?? "",
                endpointPort: raw["endpoint_port"] as? String ?? "",
                persistentKeepalive: raw["persistent_keepalive"] as? String ?? "",
                routeAllowedIPs: (raw["route_allowed_ips"] as? String) == "1",
                revision: try Self.sha256Revision(of: raw)
            )
        }.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    func stageNewWireGuardPeer(token: String, interface: String, description: String, publicKey: String,
                               presharedKey: String, allowedIPs: [String], persistentKeepalive: String,
                               routeAllowedIPs: Bool) async throws {
        guard Self.isValidWireGuardKey(publicKey),
              presharedKey.isEmpty || Self.isValidWireGuardKey(presharedKey),
              !allowedIPs.isEmpty, allowedIPs.allSatisfy({ Self.isValidCIDR($0) }),
              persistentKeepalive.isEmpty || (Int(persistentKeepalive).map { (0...65535).contains($0) } ?? false),
              description.utf8.count <= 128, !description.contains("\0") else {
            throw RPCError.server("Enter a valid WireGuard public key, allowed IPs (CIDR), and keepalive interval.")
        }
        try await ensureNoStagedChanges(token: token)
        var values: [String: Any] = [
            "public_key": publicKey,
            "allowed_ips": allowedIPs,
            "route_allowed_ips": routeAllowedIPs ? "1" : "0"
        ]
        if !description.isEmpty { values["description"] = description }
        if !presharedKey.isEmpty { values["preshared_key"] = presharedKey }
        if !persistentKeepalive.isEmpty { values["persistent_keepalive"] = persistentKeepalive }
        _ = try await call(token: token, object: "uci", method: "add", arguments: [
            "config": "network", "type": "wireguard_\(interface)", "values": values
        ])
    }

    func stageRemoveWireGuardPeer(token: String, peer: WireGuardConfiguredPeer) async throws {
        let current = try await wireGuardConfiguredPeers(token: token, interface: peer.interface)
        guard current.contains(peer) else {
            throw RPCError.server("The WireGuard peer changed or was removed. Refresh and try again.")
        }
        try await ensureNoStagedChanges(token: token)
        _ = try await call(token: token, object: "uci", method: "delete", arguments: ["config": "network", "section": peer.id])
    }

    // MARK: - DNS & dnsmasq

    func dnsSettings(token: String) async throws -> (dnsmasq: DNSMasqSettings, domains: [DNSDomainEntry]) {
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": "dhcp"])
        guard let values = result["values"] as? [String: [String: Any]] else { throw RPCError.invalidResponse }
        var dnsmasqSettings: DNSMasqSettings?
        var domains: [DNSDomainEntry] = []
        for (id, raw) in values {
            let type = raw[".type"] as? String
            if type == "dnsmasq" && dnsmasqSettings == nil {
                let servers = (raw["server"] as? [String])
                    ?? (raw["server"] as? String).map { $0.split(whereSeparator: \.isWhitespace).map(String.init) }
                    ?? []
                dnsmasqSettings = DNSMasqSettings(
                    section: id,
                    servers: servers,
                    localDomain: raw["local"] as? String ?? "",
                    rebindProtection: (raw["rebind_protection"] as? String ?? "1") != "0",
                    revision: try Self.sha256Revision(of: raw)
                )
            } else if type == "domain" {
                domains.append(DNSDomainEntry(
                    id: id,
                    name: raw["name"] as? String ?? "",
                    ip: raw["ip"] as? String ?? "",
                    revision: try Self.sha256Revision(of: raw)
                ))
            }
        }
        guard let dnsmasqSettings else { throw RPCError.invalidResponse }
        domains.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return (dnsmasqSettings, domains)
    }

    func stageDNSMasqSettings(token: String, original: DNSMasqSettings, servers: [String],
                              localDomain: String, rebindProtection: Bool) async throws {
        guard servers.allSatisfy({ !$0.contains("\0") && !$0.isEmpty && $0.utf8.count <= 253 }),
              !localDomain.contains("\0"), localDomain.utf8.count <= 253 else {
            throw RPCError.server("Enter valid DNS server addresses and local domain.")
        }
        let current = try await dnsSettings(token: token).dnsmasq
        guard current == original else {
            throw RPCError.server("DNS settings changed on the router. Refresh and try again.")
        }
        try await ensureNoStagedChanges(token: token)
        var values: [String: Any] = [:]
        if servers != original.servers { values["server"] = servers }
        if localDomain != original.localDomain { values["local"] = localDomain }
        if rebindProtection != original.rebindProtection { values["rebind_protection"] = rebindProtection ? "1" : "0" }
        guard !values.isEmpty else { return }
        _ = try await call(token: token, object: "uci", method: "set", arguments: [
            "config": "dhcp", "section": original.section, "values": values
        ])
    }

    func stageNewDNSDomain(token: String, name: String, ip: String) async throws {
        guard Self.isValidHostname(name), Self.isValidIP(ip) else {
            throw RPCError.server("Enter a valid hostname and IPv4/IPv6 address.")
        }
        try await ensureNoStagedChanges(token: token)
        _ = try await call(token: token, object: "uci", method: "add", arguments: [
            "config": "dhcp", "type": "domain", "values": ["name": name, "ip": ip]
        ])
    }

    func stageRemoveDNSDomain(token: String, domain: DNSDomainEntry) async throws {
        let current = try await dnsSettings(token: token).domains
        guard current.contains(domain) else {
            throw RPCError.server("The DNS host entry changed or was removed. Refresh and try again.")
        }
        try await ensureNoStagedChanges(token: token)
        _ = try await call(token: token, object: "uci", method: "delete", arguments: ["config": "dhcp", "section": domain.id])
    }

    // MARK: - Wake-on-LAN

    func wakeOnLANViaRouter(token: String, mac: String, interface: String? = nil) async throws {
        guard Self.isValidMAC(mac) else { throw RPCError.server("Enter a valid MAC address.") }
        let candidates = ["/usr/bin/etherwake", "/usr/sbin/etherwake", "/bin/etherwake", "/usr/bin/wol"]
        var found: String?
        for path in candidates {
            do {
                _ = try await call(token: token, object: "file", method: "stat", arguments: ["path": path])
                found = path
                break
            } catch RPCError.rpc(4) {
                continue
            }
        }
        guard let executable = found else {
            throw RPCError.server("No Wake-on-LAN tool (etherwake or wol) is installed on the router.")
        }
        var params: [String] = []
        if executable.hasSuffix("etherwake") {
            if let interface, !interface.isEmpty, !interface.contains("/") {
                params.append(contentsOf: ["-i", interface])
            }
        }
        params.append(mac.uppercased())
        let result = try await call(token: token, object: "file", method: "exec", arguments: [
            "command": executable, "params": params
        ])
        guard let code = result["code"] as? Int, code == 0 else {
            let stderr = result["stderr"] as? String ?? ""
            throw RPCError.server(stderr.isEmpty ? "Wake-on-LAN command failed." : stderr)
        }
    }
}
