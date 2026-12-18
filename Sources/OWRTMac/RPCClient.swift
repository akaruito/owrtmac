import Foundation
import CoreFoundation
import Darwin
import CryptoKit

struct RouterOverview {
    let hostname: String
    let model: String
    let release: String
    let uptime: TimeInterval
    let interfaces: [NetworkInterface]
    let kernel: String?
    let architecture: String?
    let memory: MemoryStats?
    let loadAverage: [Double]
}

struct MemoryStats {
    let total: UInt64
    let free: UInt64
    let available: UInt64?
}

struct NetworkInterface: Identifiable {
    let name: String
    let isUp: Bool
    let addresses: [String]
    let protocolName: String?
    let device: String?
    let uptime: TimeInterval?
    var id: String { name }
}

struct RouterProcess: Identifiable {
    let pid: Int
    let user: String
    let command: String
    let cpu: String
    let memory: String
    var id: Int { pid }
}

enum ProcessSignal: Int, CaseIterable {
    case hangUp = 1, terminate = 15, kill = 9
    var title: String {
        switch self {
        case .hangUp: "Hang Up"
        case .terminate: "Terminate"
        case .kill: "Kill"
        }
    }
}

struct DeviceCounters: Identifiable {
    let name: String
    let received: UInt64
    let transmitted: UInt64
    var id: String { name }
}

struct TrafficRate {
    let received: Double
    let transmitted: Double

    static func between(_ previous: DeviceCounters, _ current: DeviceCounters, elapsed: TimeInterval) -> TrafficRate? {
        guard previous.name == current.name, elapsed > 0, elapsed <= 10,
              current.received >= previous.received, current.transmitted >= previous.transmitted else { return nil }
        return TrafficRate(received: Double(current.received - previous.received) / elapsed,
                           transmitted: Double(current.transmitted - previous.transmitted) / elapsed)
    }
}

enum DiagnosticTool: String, CaseIterable, Identifiable {
    case ping = "IPv4 Ping"
    case ping6 = "IPv6 Ping"
    case traceroute = "IPv4 Traceroute"
    case traceroute6 = "IPv6 Traceroute"
    case dns = "DNS Lookup"
    var id: Self { self }

    var command: String {
        switch self {
        case .ping: "ping"
        case .ping6: "ping6"
        case .traceroute: "traceroute"
        case .traceroute6: "traceroute6"
        case .dns: "nslookup"
        }
    }

    func arguments(host: String) -> [String] {
        switch self {
        case .ping: ["-4", "-c", "5", "-W", "1", host]
        case .ping6: ["-6", "-c", "5", host]
        case .traceroute: ["-4", "-q", "1", "-w", "1", "-n", "-m", "20", host]
        case .traceroute6: ["-q", "1", "-w", "2", "-n", host]
        case .dns: [host]
        }
    }
}

struct DiagnosticResult {
    let output: String
    let exitCode: Int
}

enum SSHBinding: Equatable {
    case all
    case addresses(String)
    case direct(String)
}

struct SSHInstance: Identifiable, Equatable {
    let id: String
    let enabled: Bool
    let port: String
    let passwordAuth: Bool
    let rootPasswordAuth: Bool
    let gatewayPorts: Bool
    let binding: SSHBinding
    let revision: String
}

struct WirelessStatus {
    let radios: [WirelessRadio]
    let configurationError: String?
}

struct WirelessRadio: Identifiable {
    let name: String
    let up: Bool
    let pending: Bool
    let disabled: Bool
    let channel: String?
    let networks: [WirelessNetwork]
    var id: String { name }
}

struct WirelessNetwork: Identifiable {
    let id: String
    let name: String?
    let section: String?
    let mode: String?
    let interface: String?
    let encryption: String?
    let disabled: Bool?
}

struct SystemSettings {
    let section: String
    let hostname: String
    let zoneName: String?
}

struct RouterTimeZone: Identifiable {
    let name: String
    let posix: String
    var id: String { name }
}

struct UPnPSettings: Equatable {
    let enabled: Bool
    let upnp: Bool
    let natpmp: Bool
    let secureMode: Bool
    let revision: String
}

struct UPnPMapping: Identifiable {
    let id: String
    let host: String?
    let internalAddress: String
    let internalPort: Int
    let externalPort: Int
    let proto: String
    let description: String?
    let expires: Int?

    func sameMapping(as other: UPnPMapping) -> Bool {
        id == other.id && internalAddress == other.internalAddress && internalPort == other.internalPort &&
            externalPort == other.externalPort && proto == other.proto && description == other.description
    }
}

struct SQMQueue: Identifiable, Equatable {
    let id: String
    let interface: String
    let enabled: Bool
    let download: String
    let upload: String
    let revision: String
}

struct InstalledPackage: Identifiable {
    let name: String
    let version: String
    var id: String { "\(name)\0\(version)" }
}

enum PackageBackend: Equatable {
    case packageManager, opkg, rpcSys

    var executable: String? {
        switch self {
        case .packageManager: "/usr/libexec/package-manager-call"
        case .opkg: "/usr/libexec/opkg-call"
        case .rpcSys: nil
        }
    }
}

struct PackageInventory {
    let packages: [InstalledPackage]
    let backend: PackageBackend
}

enum PackageAction: String {
    case install, remove, update, upgrade
}

struct PackageActionResult {
    let code: Int
    let stdout: String
    let stderr: String
}

struct CrontabSnapshot: Equatable {
    let text: String
    let unverifiedEmpty: Bool
}

enum UCIOptionValue: Equatable {
    case string(String)
    case list([String])
}

struct UCIOption: Identifiable, Equatable {
    let name: String
    let value: UCIOptionValue
    var id: String { name }
}

struct UCISection: Identifiable, Equatable {
    let id: String
    let type: String
    let index: Int
    let options: [UCIOption]
    let revision: String

    func string(_ name: String) -> String? {
        guard let option = options.first(where: { $0.name == name }), case .string(let value) = option.value else { return nil }
        return value
    }

    static func parse(id: String, values: [String: Any]) throws -> UCISection {
        guard let type = values[".type"] as? String else { throw RPCError.invalidResponse }
        var comparableValues = values
        comparableValues.removeValue(forKey: ".index")
        let data = try JSONSerialization.data(withJSONObject: comparableValues, options: [.sortedKeys])
        let revision = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let options = values.compactMap { key, value -> UCIOption? in
            guard !key.hasPrefix(".") else { return nil }
            if let string = value as? String { return UCIOption(name: key, value: .string(string)) }
            if let list = value as? [String] { return UCIOption(name: key, value: .list(list)) }
            return nil
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return UCISection(id: id, type: type, index: values[".index"] as? Int ?? Int.max, options: options, revision: revision)
    }
}

struct WireGuardPeer: Identifiable {
    let id: String
    let name: String?
    let publicKey: String
    let endpoint: String?
    let allowedIPs: [String]
    let handshake: Date?
    let received: UInt64?
    let transmitted: UInt64?
}

struct WireGuardStatus: Identifiable {
    let id: String
    let publicKey: String?
    let listenPort: String?
    let peers: [WireGuardPeer]
}

struct NewTrafficRule {
    let name: String
    let sourceZone: String
    let destinationZone: String
    let port: String
    let protocols: [String]
    let target: String

    var isValid: Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let validPort = !port.isEmpty && port.utf8.allSatisfy { (48...57).contains($0) } && (Int(port).map { (1...65535).contains($0) } ?? false)
        return !trimmed.isEmpty && trimmed.utf8.count <= 128 && !trimmed.contains("\0") && !sourceZone.isEmpty &&
            (destinationZone.isEmpty || destinationZone != sourceZone) && validPort && !protocols.isEmpty &&
            Set(protocols).count == protocols.count && protocols.allSatisfy { ["tcp", "udp"].contains($0) } &&
            ["ACCEPT", "REJECT", "DROP"].contains(target)
    }
}

struct PortForward {
    let name: String
    let sourceZone: String
    let destinationZone: String
    let destinationIP: String
    let externalPort: String
    let internalPort: String
    let protocols: [String]

    var isValid: Bool {
        var address = in_addr()
        let validAddress = destinationIP.withCString { inet_pton(AF_INET, $0, &address) } == 1
        func validPort(_ value: String) -> Bool {
            !value.isEmpty && value.utf8.allSatisfy { (48...57).contains($0) } && (Int(value).map { (1...65535).contains($0) } ?? false)
        }
        return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.utf8.count <= 128 && !name.contains("\0") &&
            !sourceZone.isEmpty && !destinationZone.isEmpty && sourceZone != destinationZone && validAddress &&
            validPort(externalPort) && validPort(internalPort) && !protocols.isEmpty && Set(protocols).count == protocols.count &&
            protocols.allSatisfy { ["tcp", "udp"].contains($0) }
    }
}

struct FirewallRule: Identifiable, Equatable {
    let id: String
    let name: String
    let type: String
    let enabled: Bool
    let order: Int
    let fields: [String: String]
    let revision: String
}

struct StaticLease: Identifiable, Equatable {
    let id: String
    let hostname: String?
    let ip: String?
    let macs: [String]
    let duid: String?
    let revision: String
}

struct DHCPLease: Identifiable {
    enum Expiry: Equatable {
        case unlimited, expired, seconds(Int), unknown
    }
    let id: String
    let hostname: String?
    let addresses: [String]
    let identifier: String?
    let expiry: Expiry
    let isIPv6: Bool
}

struct InitScript: Identifiable, Equatable {
    let name: String
    let priority: Int?
    let enabled: Bool
    let running: Bool?
    var id: String { name }
}

enum InitAction: String, CaseIterable {
    case start, stop, restart, reload, enable, disable
}

enum RPCError: LocalizedError {
    case invalidAddress, invalidResponse, accessDenied, rpc(Int), server(String)

    var isAccessDenied: Bool {
        switch self {
        case .accessDenied, .rpc(6): true
        default: false
        }
    }

    var errorDescription: String? {
        switch self {
        case .invalidAddress: "Enter a router address, for example https://192.168.1.1"
        case .invalidResponse: "The router returned an unexpected response."
        case .accessDenied: "Access denied. The session may have expired, or this account may not have permission."
        case .rpc(let code): "ubus error: \(code). Check user permissions and method availability."
        case .server(let message): message
        }
    }
}

struct RPCClient {
    let endpoint: URL
    let baseURL: URL
    let session: URLSession
    let pendingChangeStore: PendingChangeStore

    init(address: String, session: URLSession = .shared, pendingChangeStore: PendingChangeStore = .shared) throws {
        guard let components = URLComponents(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
              components.host != nil, components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              let base = components.url else { throw RPCError.invalidAddress }
        baseURL = base
        endpoint = base.appendingPathComponent("ubus")
        self.session = session
        self.pendingChangeStore = pendingChangeStore
    }

    func login(username: String, password: String) async throws -> String {
        let result = try await call(token: "00000000000000000000000000000000", object: "session", method: "login", arguments: ["username": username, "password": password])
        guard let token = result["ubus_rpc_session"] as? String else { throw RPCError.invalidResponse }
        return token
    }

    func keepSessionAlive(token: String) async throws {
        _ = try await call(token: token, object: "system", method: "info")
    }

    func runDiagnostic(token: String, tool: DiagnosticTool, host: String) async throws -> DiagnosticResult {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.:-")
        guard !host.isEmpty, host.utf8.count <= 253, !host.hasPrefix("-"),
              host.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw RPCError.server("Enter a valid hostname or IP address.")
        }
        let result = try await call(token: token, object: "file", method: "exec", arguments: [
            "command": tool.command, "params": tool.arguments(host: host)
        ])
        guard let code = result["code"] as? Int else { throw RPCError.invalidResponse }
        let output = [result["stdout"] as? String, result["stderr"] as? String]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
        return DiagnosticResult(output: output, exitCode: code)
    }

    func overview(token: String) async throws -> RouterOverview {
        let board = try await call(token: token, object: "system", method: "board")
        let info = try await call(token: token, object: "system", method: "info")
        let network = try await call(token: token, object: "network.interface", method: "dump")
        let release = board["release"] as? [String: Any]
        let interfaces = (network["interface"] as? [[String: Any]] ?? []).compactMap { item -> NetworkInterface? in
            guard let name = item["interface"] as? String else { return nil }
            let addresses = ["ipv4-address", "ipv6-address"].flatMap { key in
                (item[key] as? [[String: Any]] ?? []).compactMap { address -> String? in
                    guard let value = address["address"] as? String else { return nil }
                    if let mask = address["mask"] as? Int { return "\(value)/\(mask)" }
                    return value
                }
            }
            return NetworkInterface(name: name, isUp: item["up"] as? Bool ?? false, addresses: addresses,
                                    protocolName: item["proto"] as? String, device: item["l3_device"] as? String ?? item["device"] as? String,
                                    uptime: item["uptime"] as? TimeInterval)
        }
        let memoryFields = info["memory"] as? [String: Any]
        let memory: MemoryStats?
        if let total = memoryFields?["total"] as? UInt64, let free = memoryFields?["free"] as? UInt64, free <= total {
            memory = MemoryStats(total: total, free: free, available: memoryFields?["available"] as? UInt64)
        } else {
            memory = nil
        }
        let loadAverage = (info["load"] as? [Double] ?? []).map { $0 / 65535.0 }
        return RouterOverview(hostname: board["hostname"] as? String ?? "—", model: board["model"] as? String ?? "—",
                              release: release?["description"] as? String ?? "—", uptime: info["uptime"] as? TimeInterval ?? 0,
                              interfaces: interfaces, kernel: board["kernel"] as? String, architecture: board["system"] as? String,
                              memory: memory, loadAverage: loadAverage)
    }

    func luciApplications(username: String, password: String) async throws -> [LuCIApplication] {
        let root = baseURL.appendingPathComponent("cgi-bin/luci/admin")
        var request = URLRequest(url: root)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var fields = URLComponents()
        fields.queryItems = [URLQueryItem(name: "luci_username", value: username), URLQueryItem(name: "luci_password", value: password)]
        request.httpBody = fields.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        let (_, loginResponse) = try await session.data(for: request)
        guard let login = loginResponse as? HTTPURLResponse, (200..<300).contains(login.statusCode) else {
            throw RPCError.server("Could not sign in to LuCI to discover installed applications.")
        }
        guard session.configuration.httpCookieStorage?.cookies(for: root)?.contains(where: {
            ($0.name == "sysauth_https" || $0.name == "sysauth_http") && !$0.value.isEmpty
        }) == true else {
            throw RPCError.server("LuCI did not create a login session. Check its authentication settings.")
        }
        var menuRequest = URLRequest(url: root.appendingPathComponent("menu"))
        menuRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        menuRequest.setValue("en", forHTTPHeaderField: "Accept-Language")
        let (data, response) = try await session.data(for: menuRequest)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw RPCError.server("Could not load the LuCI application menu.")
        }
        return try LuCIApplication.parseMenu(data)
    }

    func luciURL(for application: LuCIApplication) -> URL? {
        let prefix = application.category.rawValue + "/"
        guard application.id.hasPrefix(prefix) else { return nil }
        let name = String(application.id.dropFirst(prefix.count))
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
        guard !name.isEmpty, name.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return baseURL.appendingPathComponent("cgi-bin/luci/admin")
            .appendingPathComponent(application.category.rawValue)
            .appendingPathComponent(name)
    }

    func deviceCounters(token: String) async throws -> [DeviceCounters] {
        let result: [String: Any]
        do {
            result = try await call(token: token, object: "luci-rpc", method: "getNetworkDevices")
        } catch let error as RPCError {
            switch error {
            case .accessDenied, .rpc(3), .rpc(4), .rpc(5):
                result = try await call(token: token, object: "network.device", method: "status")
            default: throw error
            }
        }
        return result.compactMap { name, item in
            guard let device = item as? [String: Any], let stats = (device["stats"] ?? device["statistics"]) as? [String: Any],
                  let received = stats["rx_bytes"] as? UInt64, let transmitted = stats["tx_bytes"] as? UInt64 else { return nil }
            return DeviceCounters(name: name, received: received, transmitted: transmitted)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func wireGuardStatus(token: String) async throws -> [WireGuardStatus] {
        let result = try await call(token: token, object: "luci.wireguard", method: "getWgInstances")
        func number(_ value: Any?) -> UInt64? {
            if let string = value as? String { return UInt64(string) }
            return value as? UInt64
        }
        return result.compactMap { name, raw -> WireGuardStatus? in
            guard let fields = raw as? [String: Any], let peerValues = fields["peers"] as? [[String: Any]] else { return nil }
            let peers = peerValues.enumerated().compactMap { index, peer -> WireGuardPeer? in
                guard let key = peer["public_key"] as? String, !key.isEmpty else { return nil }
                let timestamp = number(peer["latest_handshake"]) ?? 0
                let handshake = timestamp > 0 ? Date(timeIntervalSince1970: TimeInterval(timestamp)) : nil
                let endpoint = (peer["endpoint"] as? String).flatMap { $0 == "(none)" || $0.isEmpty ? nil : $0 }
                return WireGuardPeer(id: "\(name):\(index):\(key)", name: peer["name"] as? String,
                                     publicKey: key, endpoint: endpoint, allowedIPs: peer["allowed_ips"] as? [String] ?? [],
                                     handshake: handshake, received: number(peer["transfer_rx"]), transmitted: number(peer["transfer_tx"]))
            }
            let port = (fields["listen_port"] as? String) ?? (fields["listen_port"] as? Int).map(String.init)
            return WireGuardStatus(id: name, publicKey: fields["public_key"] as? String, listenPort: port, peers: peers)
        }.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    func wirelessStatus(token: String) async throws -> WirelessStatus {
        let result = try await call(token: token, object: "luci-rpc", method: "getWirelessDevices")
        let configured: [String: [String: Any]]?
        let configurationError: String?
        do {
            let configResult = try await call(token: token, object: "uci", method: "get", arguments: ["config": "wireless", "type": "wifi-iface"])
            guard let values = configResult["values"] as? [String: [String: Any]] else { throw RPCError.invalidResponse }
            configured = values
            configurationError = nil
        } catch {
            configured = nil
            configurationError = error.localizedDescription
        }
        let radios = result.compactMap { name, value -> WirelessRadio? in
            guard let radio = value as? [String: Any], let up = radio["up"] as? Bool else { return nil }
            let config = radio["config"] as? [String: Any] ?? [:]
            let channel = (config["channel"] as? String) ?? (config["channel"] as? Int).map(String.init)
            let runtime = radio["interfaces"] as? [[String: Any]] ?? []
            var networks = runtime.enumerated().map { index, entry in
                let config = entry["config"] as? [String: Any] ?? [:]
                let section = entry["section"] as? String
                let saved = section.flatMap { configured?[$0] }
                return WirelessNetwork(id: "\(name):\(section ?? String(index))",
                                       name: (saved?["ssid"] as? String) ?? (config["ssid"] as? String), section: section,
                                       mode: (saved?["mode"] as? String) ?? (config["mode"] as? String),
                                       interface: entry["ifname"] as? String,
                                       encryption: (saved?["encryption"] as? String) ?? (config["encryption"] as? String),
                                       disabled: saved.map { ($0["disabled"] as? String) == "1" })
            }
            for (section, saved) in configured ?? [:] where (saved["device"] as? String) == name && !networks.contains(where: { $0.section == section }) {
                networks.append(WirelessNetwork(id: "\(name):\(section)", name: saved["ssid"] as? String,
                                                section: section, mode: saved["mode"] as? String, interface: nil,
                                                encryption: saved["encryption"] as? String, disabled: (saved["disabled"] as? String) == "1"))
            }
            networks.sort { ($0.name ?? $0.id).localizedStandardCompare($1.name ?? $1.id) == .orderedAscending }
            return WirelessRadio(name: name, up: up, pending: radio["pending"] as? Bool ?? false,
                                 disabled: radio["disabled"] as? Bool ?? false, channel: channel, networks: networks)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return WirelessStatus(radios: radios, configurationError: configurationError)
    }

    func dhcpLeases(token: String) async throws -> [DHCPLease] {
        let result = try await call(token: token, object: "luci-rpc", method: "getDHCPLeases")
        guard result["dhcp_leases"] is [[String: Any]] || result["dhcp6_leases"] is [[String: Any]] else {
            throw RPCError.invalidResponse
        }
        return ["dhcp_leases", "dhcp6_leases"].flatMap { key in
            let isIPv6 = key == "dhcp6_leases"
            return (result[key] as? [[String: Any]] ?? []).enumerated().map { index, item in
                let addresses: [String]
                if isIPv6 {
                    addresses = (item["ip6addrs"] as? [String]) ?? (item["ip6addr"] as? String).map { [$0] } ?? []
                } else {
                    addresses = (item["ipaddr"] as? String).map { [$0] } ?? []
                }
                let expiry: DHCPLease.Expiry
                if let value = item["expires"] as? NSNumber {
                    if CFGetTypeID(value) == CFBooleanGetTypeID() {
                        expiry = value.boolValue ? .unknown : .unlimited
                    } else {
                        let seconds = value.intValue
                        expiry = seconds <= 0 ? .expired : .seconds(seconds)
                    }
                } else { expiry = .unknown }
                return DHCPLease(id: "\(key):\(index)", hostname: item["hostname"] as? String,
                                 addresses: addresses, identifier: item[isIPv6 ? "duid" : "macaddr"] as? String,
                                 expiry: expiry, isIPv6: isIPv6)
            }
        }
    }

    func firewallZones(token: String) async throws -> [String] {
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": "firewall", "type": "zone"])
        guard let values = result["values"] as? [String: [String: Any]] else { throw RPCError.invalidResponse }
        return Array(Set(values.values.compactMap { $0["name"] as? String }.filter { !$0.isEmpty })).sorted()
    }

    func stageTrafficRule(token: String, rule: NewTrafficRule) async throws {
        guard rule.isValid else { throw RPCError.server("Enter a valid name, zone, port, protocol and action.") }
        let zones = try await firewallZones(token: token)
        guard zones.contains(rule.sourceZone), rule.destinationZone.isEmpty || zones.contains(rule.destinationZone) else {
            throw RPCError.server("The selected firewall zones are no longer available. Refresh and try again.")
        }
        try await ensureNoStagedChanges(token: token)
        var values: [String: Any] = ["name": rule.name.trimmingCharacters(in: .whitespacesAndNewlines), "src": rule.sourceZone,
                                     "dest_port": rule.port, "proto": rule.protocols, "target": rule.target]
        if !rule.destinationZone.isEmpty { values["dest"] = rule.destinationZone }
        _ = try await call(token: token, object: "uci", method: "add", arguments: ["config": "firewall", "type": "rule", "values": values])
    }

    func stagePortForward(token: String, forward: PortForward) async throws {
        guard forward.isValid else { throw RPCError.server("Enter valid zones, an IPv4 address, ports and a protocol.") }
        let zones = try await firewallZones(token: token)
        guard zones.contains(forward.sourceZone), zones.contains(forward.destinationZone) else {
            throw RPCError.server("The selected firewall zones are no longer available. Refresh and try again.")
        }
        try await ensureNoStagedChanges(token: token)
        let values: [String: Any] = ["name": forward.name.trimmingCharacters(in: .whitespacesAndNewlines), "src": forward.sourceZone,
                                     "dest": forward.destinationZone, "src_dport": forward.externalPort, "dest_ip": forward.destinationIP,
                                     "dest_port": forward.internalPort, "proto": forward.protocols, "target": "DNAT"]
        _ = try await call(token: token, object: "uci", method: "add", arguments: ["config": "firewall", "type": "redirect", "values": values])
    }

    func firewallRules(token: String) async throws -> [FirewallRule] {
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": "firewall"])
        guard let values = result["values"] as? [String: [String: Any]] else { throw RPCError.invalidResponse }
        return try values.compactMap { id, value -> FirewallRule? in
            guard let type = value[".type"] as? String, ["rule", "redirect"].contains(type) else { return nil }
            let data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
            let revision = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            var fields: [String: String] = [:]
            for (key, raw) in value where !key.hasPrefix(".") && key != "name" && key != "enabled" {
                if let text = raw as? String { fields[key] = text }
                else if let list = raw as? [String] { fields[key] = list.joined(separator: ", ") }
            }
            return FirewallRule(id: id, name: (value["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id,
                                type: type, enabled: (value["enabled"] as? String) != "0",
                                order: value[".index"] as? Int ?? Int.max, fields: fields, revision: revision)
        }.sorted { $0.order == $1.order ? $0.id < $1.id : $0.order < $1.order }
    }

    func stageFirewallEnabled(token: String, rule: FirewallRule, enabled: Bool) async throws {
        let current = try await firewallRules(token: token)
        guard current.contains(rule) else { throw RPCError.server("The firewall rule changed or was removed. Refresh and try again.") }
        try await ensureNoStagedChanges(token: token)
        _ = try await call(token: token, object: "uci", method: "set", arguments: ["config": "firewall", "section": rule.id, "values": ["enabled": enabled ? "1" : "0"]])
    }

    func stageFirewallRename(token: String, rule: FirewallRule, name: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf8.count <= 128, !trimmed.contains("\0") else {
            throw RPCError.server("Enter a rule name of up to 128 bytes.")
        }
        let current = try await firewallRules(token: token)
        guard current.contains(rule) else { throw RPCError.server("The firewall rule changed or was removed. Refresh and try again.") }
        try await ensureNoStagedChanges(token: token)
        _ = try await call(token: token, object: "uci", method: "set", arguments: ["config": "firewall", "section": rule.id, "values": ["name": trimmed]])
    }

    func stageFirewallRemoval(token: String, rule: FirewallRule) async throws {
        let current = try await firewallRules(token: token)
        guard current.contains(rule) else { throw RPCError.server("The firewall rule changed or was removed. Refresh and try again.") }
        try await ensureNoStagedChanges(token: token)
        _ = try await call(token: token, object: "uci", method: "delete", arguments: ["config": "firewall", "section": rule.id])
    }

    func staticLeases(token: String) async throws -> [StaticLease] {
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": "dhcp", "type": "host"])
        guard let values = result["values"] as? [String: [String: Any]] else { throw RPCError.invalidResponse }
        return try values.map { name, value in
            let fingerprintData = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
            let revision = SHA256.hash(data: fingerprintData).map { String(format: "%02x", $0) }.joined()
            let macs = (value["mac"] as? [String]) ?? (value["mac"] as? String).map { $0.split(whereSeparator: \.isWhitespace).map(String.init) } ?? []
            return StaticLease(id: name, hostname: value["name"] as? String, ip: value["ip"] as? String,
                               macs: macs, duid: value["duid"] as? String, revision: revision)
        }.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    func stageStaticLeaseRemoval(token: String, lease: StaticLease) async throws {
        let current = try await staticLeases(token: token)
        guard current.contains(lease) else { throw RPCError.server("The static lease changed or was removed. Refresh the list and try again.") }
        try await ensureNoStagedChanges(token: token)
        _ = try await call(token: token, object: "uci", method: "delete", arguments: ["config": "dhcp", "section": lease.id])
    }

    func stageStaticLease(token: String, address: String, mac: String) async throws {
        let active = try await dhcpLeases(token: token)
        guard active.contains(where: { !$0.isIPv6 && $0.addresses.contains(address) && $0.identifier?.caseInsensitiveCompare(mac) == .orderedSame && $0.expiry != .expired }) else {
            throw RPCError.server("The lease changed or expired. Refresh the list and try again.")
        }
        try await stageNewStaticLease(token: token, address: address, mac: mac, hostname: "")
    }

    func stageNewStaticLease(token: String, address: String, mac: String, hostname: String) async throws {
        try Self.validateStaticLease(address: address, mac: mac, hostname: hostname)
        try await ensureNoStagedChanges(token: token)
        let hosts = try await staticLeases(token: token)
        try Self.checkStaticLeaseConflicts(hosts, excluding: nil, address: address, mac: mac)
        var values: [String: Any] = ["mac": [mac.uppercased()], "ip": address]
        if !hostname.isEmpty { values["name"] = hostname }
        _ = try await call(token: token, object: "uci", method: "add", arguments: ["config": "dhcp", "type": "host", "values": values])
    }

    func stageStaticLeaseEdit(token: String, original: StaticLease, address: String, mac: String, hostname: String) async throws {
        guard original.macs.count == 1, original.ip != nil else {
            throw RPCError.server("This reservation cannot be edited using the IPv4 lease editor.")
        }
        try Self.validateStaticLease(address: address, mac: mac, hostname: hostname)
        try await ensureNoStagedChanges(token: token)
        let hosts = try await staticLeases(token: token)
        guard hosts.contains(original) else { throw RPCError.server("The static lease changed or was removed. Refresh the list and try again.") }
        try Self.checkStaticLeaseConflicts(hosts, excluding: original.id, address: address, mac: mac)
        var values: [String: Any] = [:]
        if address != original.ip { values["ip"] = address }
        if mac.caseInsensitiveCompare(original.macs[0]) != .orderedSame { values["mac"] = [mac.uppercased()] }
        if hostname != (original.hostname ?? "") { values["name"] = hostname }
        guard !values.isEmpty else { return }
        _ = try await call(token: token, object: "uci", method: "set", arguments: ["config": "dhcp", "section": original.id, "values": values])
    }

    private static func validateStaticLease(address: String, mac: String, hostname: String) throws {
        var parsedAddress = in_addr()
        let validMAC = mac.range(of: "^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$", options: .regularExpression) != nil
        guard validMAC, address.withCString({ inet_pton(AF_INET, $0, &parsedAddress) }) == 1 else {
            throw RPCError.server("Enter a valid IPv4 address and MAC address.")
        }
        let labels = hostname.split(separator: ".", omittingEmptySubsequences: false)
        guard hostname.isEmpty || (hostname.utf8.count <= 253 && labels.allSatisfy({ label in
            !label.isEmpty && label.utf8.count <= 63 && label.first != "-" && label.last != "-" &&
            label.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 }
        })) else { throw RPCError.server("Enter a valid hostname.") }
    }

    private static func checkStaticLeaseConflicts(_ hosts: [StaticLease], excluding section: String?, address: String, mac: String) throws {
        for host in hosts where host.id != section {
            if host.macs.contains(where: { $0.caseInsensitiveCompare(mac) == .orderedSame }) || host.ip == address {
                throw RPCError.server("A static lease already uses this MAC address or IP address.")
            }
        }
    }

    func setInterface(token: String, name: String, up: Bool) async throws {
        guard !name.isEmpty, !name.contains("/"), !name.contains(".") else { throw RPCError.invalidResponse }
        _ = try await call(token: token, object: "network.interface.\(name)", method: up ? "up" : "down")
    }

    enum LogKind: String, CaseIterable {
        case system = "System Log"
        case kernel = "Kernel Log"
    }

    func log(token: String, kind: LogKind) async throws -> String {
        let command: String
        switch kind {
        case .kernel:
            command = "/bin/dmesg -r"
        case .system:
            let candidates = [("/usr/libexec/syslog-wrapper", ""), ("/sbin/logread", " -e ^"), ("/usr/sbin/logread", " -e ^")]
            var found: String?
            for (path, arguments) in candidates {
                do {
                    _ = try await call(token: token, object: "file", method: "stat", arguments: ["path": path])
                    found = path + arguments
                    break
                } catch RPCError.rpc(4) {
                    continue
                }
            }
            guard let found else { throw RPCError.server("No supported system log command was found.") }
            command = found
        }
        var fields = URLComponents()
        fields.queryItems = [URLQueryItem(name: "sessionid", value: token), URLQueryItem(name: "command", value: command)]
        var request = URLRequest(url: baseURL.appendingPathComponent("cgi-bin/cgi-exec"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = fields.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        let data = try await boundedData(for: request, maximumBytes: 8_000_000, statusErrorPrefix: "Could not load log")
        guard let text = String(data: data, encoding: .utf8) else { throw RPCError.invalidResponse }
        return text
    }

    func routerLocalTime(token: String) async throws -> Date {
        let result = try await call(token: token, object: "system", method: "info")
        guard let value = result["localtime"] as? TimeInterval, value > 0 else { throw RPCError.invalidResponse }
        return Date(timeIntervalSince1970: value)
    }

    func syncRouterTime(token: String, date: Date) async throws {
        let timestamp = date.timeIntervalSince1970
        guard timestamp.isFinite, timestamp > 0, timestamp <= Double(UInt32.max) else { throw RPCError.invalidResponse }
        let result = try await call(token: token, object: "luci", method: "setLocaltime", arguments: ["localtime": Int(timestamp)])
        guard let status = result["result"] as? Int else { throw RPCError.invalidResponse }
        guard status == 0 || status == Int(timestamp) else { throw RPCError.server("Unexpected clock synchronization result: \(status).") }
    }

    func systemSettings(token: String) async throws -> SystemSettings {
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": "system", "type": "system"])
        guard let values = result["values"] as? [String: [String: Any]],
              let section = values.sorted(by: { $0.key < $1.key }).first,
              let hostname = section.value["hostname"] as? String else { throw RPCError.invalidResponse }
        return SystemSettings(section: section.key, hostname: hostname, zoneName: section.value["zonename"] as? String)
    }

    func ensureNoStagedChanges(token: String) async throws {
        let existing = try await call(token: token, object: "uci", method: "changes")
        guard let changes = existing["changes"] as? [String: Any] else { throw RPCError.invalidResponse }
        guard changes.isEmpty else { throw RPCError.server("There are already staged configuration changes in this session. Review them before making another change.") }
    }

    func timeZones(token: String) async throws -> [RouterTimeZone] {
        let result = try await call(token: token, object: "luci", method: "getTimezones")
        return result.compactMap { name, value in
            guard let fields = value as? [String: Any], let posix = fields["tzstring"] as? String, !posix.isEmpty else { return nil }
            return RouterTimeZone(name: name, posix: posix)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func stageTimeZone(token: String, section: String, zone: RouterTimeZone) async throws {
        let available = try await timeZones(token: token)
        guard available.contains(where: { $0.name == zone.name && $0.posix == zone.posix }) else {
            throw RPCError.server("The selected time zone is no longer available on this router.")
        }
        try await ensureNoStagedChanges(token: token)
        _ = try await call(token: token, object: "uci", method: "set", arguments: ["config": "system", "section": section, "values": ["zonename": zone.name, "timezone": zone.posix]])
    }

    func stageHostname(token: String, section: String, hostname: String) async throws {
        try await ensureNoStagedChanges(token: token)
        _ = try await call(token: token, object: "uci", method: "set", arguments: ["config": "system", "section": section, "values": ["hostname": hostname]])
    }

    func stageWirelessSSID(token: String, section: String, ssid: String) async throws {
        guard !section.isEmpty, (1...32).contains(ssid.utf8.count), !ssid.contains("\0") else {
            throw RPCError.server("The network name must contain between 1 and 32 UTF-8 bytes.")
        }
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": "wireless", "section": section])
        guard let values = result["values"] as? [String: Any], values[".type"] as? String == "wifi-iface" else {
            throw RPCError.server("The wireless network configuration is no longer available.")
        }
        try await ensureNoStagedChanges(token: token)
        _ = try await call(token: token, object: "uci", method: "set", arguments: ["config": "wireless", "section": section, "values": ["ssid": ssid]])
    }

    func stageWirelessEnabled(token: String, section: String, enabled: Bool) async throws {
        guard !section.isEmpty else { throw RPCError.invalidResponse }
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": "wireless", "section": section])
        guard let values = result["values"] as? [String: Any], values[".type"] as? String == "wifi-iface" else {
            throw RPCError.server("The wireless network configuration is no longer available.")
        }
        try await ensureNoStagedChanges(token: token)
        _ = try await call(token: token, object: "uci", method: "set", arguments: ["config": "wireless", "section": section, "values": ["disabled": enabled ? "0" : "1"]])
    }

    static func supportsWirelessPassword(_ encryption: String?) -> Bool {
        guard let encryption else { return false }
        let mode = encryption.split(separator: "+", maxSplits: 1).first.map(String.init) ?? ""
        return ["psk2", "psk-mixed", "sae", "sae-mixed"].contains(mode)
    }

    static func validWirelessPassword(_ password: String, encryption: String?) -> Bool {
        guard supportsWirelessPassword(encryption) else { return false }
        let bytes = Array(password.utf8)
        if (8...63).contains(bytes.count), bytes.allSatisfy({ (32...126).contains($0) }) { return true }
        let mode = encryption?.split(separator: "+", maxSplits: 1).first
        return (mode == "psk2" || mode == "psk-mixed") && bytes.count == 64 && bytes.allSatisfy {
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }
    }

    func stageWirelessPassword(token: String, section: String, password: String) async throws {
        guard !section.isEmpty else { throw RPCError.invalidResponse }
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": "wireless", "section": section])
        guard let values = result["values"] as? [String: Any], values[".type"] as? String == "wifi-iface",
              let encryption = values["encryption"] as? String, Self.validWirelessPassword(password, encryption: encryption) else {
            throw RPCError.server("The password or the network's encryption mode is not supported.")
        }
        try await ensureNoStagedChanges(token: token)
        _ = try await call(token: token, object: "uci", method: "set", arguments: ["config": "wireless", "section": section, "values": ["key": password]])
    }

    func applyWithRollback(token: String, timeout: Int) async throws {
        let routerKey = baseURL.absoluteString
        let deadline = Date().addingTimeInterval(TimeInterval(timeout))
        pendingChangeStore.markPending(routerKey: routerKey, deadline: deadline, uncertain: true)
        do {
            _ = try await call(token: token, object: "uci", method: "apply", arguments: ["rollback": true, "timeout": timeout])
            pendingChangeStore.markPending(routerKey: routerKey, deadline: deadline, uncertain: false)
        } catch let error as RPCError {
            switch error {
            case .accessDenied, .rpc:
                pendingChangeStore.clear(routerKey: routerKey)
            default:
                break
            }
            throw error
        } catch {
            throw error
        }
    }

    func confirmChanges(token: String) async throws {
        _ = try await call(token: token, object: "uci", method: "confirm")
        pendingChangeStore.clear(routerKey: baseURL.absoluteString)
    }

    func rollbackChanges(token: String) async throws {
        _ = try await call(token: token, object: "uci", method: "rollback")
        pendingChangeStore.clear(routerKey: baseURL.absoluteString)
    }

    func stagedChanges(token: String) async throws -> [String: Any] {
        let existing = try await call(token: token, object: "uci", method: "changes")
        guard let changes = existing["changes"] as? [String: Any] else { throw RPCError.invalidResponse }
        return changes
    }

    func revertStagedChanges(token: String) async throws {
        let changes = try await stagedChanges(token: token)
        for config in changes.keys {
            _ = try await call(token: token, object: "uci", method: "revert", arguments: ["config": config])
        }
    }

    func cgiRequest(token: String, endpoint: String, field: String, value: String,
                    expectedMIMEType: String? = nil, timeout: TimeInterval = 60, maximumBytes: Int = 8_000_000) async throws -> Data {
        var fields = URLComponents()
        fields.queryItems = [URLQueryItem(name: "sessionid", value: token), URLQueryItem(name: field, value: value)]
        var request = URLRequest(url: baseURL.appendingPathComponent("cgi-bin/\(endpoint)"))
        request.timeoutInterval = timeout
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = fields.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        return try await boundedData(for: request, maximumBytes: maximumBytes, expectedMIMEType: expectedMIMEType, statusErrorPrefix: "Request failed")
    }

    private func boundedData(for request: URLRequest, maximumBytes: Int, expectedMIMEType: String? = nil, statusErrorPrefix: String) async throws -> Data {
        let delegate = BoundedDownloadDelegate(maximumBytes: maximumBytes, expectedMIMEType: expectedMIMEType, statusErrorPrefix: statusErrorPrefix)
        let task = session.dataTask(with: request)
        task.delegate = delegate
        return try await delegate.start(task: task)
    }

    func uciConfigurations(token: String) async throws -> [String] {
        let result = try await call(token: token, object: "uci", method: "configs")
        guard let configs = result["configs"] as? [String] else { throw RPCError.invalidResponse }
        return configs.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func uciSections(token: String, config: String) async throws -> [UCISection] {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
        guard !config.isEmpty, config.utf8.count <= 255, config.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw RPCError.server("Enter a valid UCI configuration name.")
        }
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": config])
        guard let values = result["values"] as? [String: [String: Any]] else { throw RPCError.invalidResponse }
        return try values.map { try UCISection.parse(id: $0.key, values: $0.value) }
            .sorted { $0.index == $1.index ? $0.id < $1.id : $0.index < $1.index }
    }

    func stageDHCPPool(token: String, original: UCISection, enabled: Bool, dynamic: Bool,
                       start: String, limit: String, leaseTime: String) async throws {
        guard original.type == "dhcp" else { throw RPCError.invalidResponse }
        var values: [String: String] = [:]
        if enabled != (original.string("ignore") != "1") { values["ignore"] = enabled ? "0" : "1" }
        if dynamic != (original.string("dynamicdhcp") != "0") { values["dynamicdhcp"] = dynamic ? "1" : "0" }
        if start != (original.string("start") ?? "") {
            var ip = in_addr()
            guard UInt32(start) != nil || start.withCString({ inet_pton(AF_INET, $0, &ip) }) == 1 else {
                throw RPCError.server("Enter a valid pool start offset or IPv4 address.")
            }
            values["start"] = start
        }
        if limit != (original.string("limit") ?? "") {
            guard let number = UInt32(limit), number > 0 else { throw RPCError.server("Enter a valid pool size greater than zero.") }
            values["limit"] = limit
        }
        if leaseTime != (original.string("leasetime") ?? "") {
            guard leaseTime.range(of: "^([0-9]+[smhdwSMHDW]?|infinite|deprecated)$", options: .regularExpression) != nil else {
                throw RPCError.server("Enter a lease time such as 12h or infinite.")
            }
            values["leasetime"] = leaseTime
        }
        guard !values.isEmpty else { return }
        try await ensureNoStagedChanges(token: token)
        let current = try await uciSections(token: token, config: "dhcp")
        guard current.contains(where: { $0.id == original.id && $0.revision == original.revision }) else {
            throw RPCError.server("The DHCP pool changed or was removed. Refresh and try again.")
        }
        _ = try await call(token: token, object: "uci", method: "set", arguments: ["config": "dhcp", "section": original.id, "values": values])
    }

    func stageNewDHCPPool(token: String, interface: String) async throws {
        let interfaces = try await uciSections(token: token, config: "network")
        guard interfaces.contains(where: { $0.type == "interface" && $0.id == interface }) else {
            throw RPCError.server("The network interface no longer exists. Refresh and try again.")
        }
        try await ensureNoStagedChanges(token: token)
        let sections = try await uciSections(token: token, config: "dhcp")
        guard !sections.contains(where: { $0.type == "dhcp" && $0.string("interface") == interface }) else {
            throw RPCError.server("A DHCP server is already configured for this interface.")
        }
        _ = try await call(token: token, object: "uci", method: "add", arguments: ["config": "dhcp", "type": "dhcp", "values": ["interface": interface, "ignore": "1"]])
    }

    func stageNewUCISection(token: String, config: String, original: [UCISection], type: String, name: String?) async throws {
        let typeCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
        let nameCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_")
        guard !type.isEmpty, type.utf8.count <= 255, type.unicodeScalars.allSatisfy({ typeCharacters.contains($0) }),
              name.map({ !$0.isEmpty && $0.utf8.count <= 255 && $0.unicodeScalars.allSatisfy({ nameCharacters.contains($0) }) }) ?? true else {
            throw RPCError.server("Enter a valid section type and name.")
        }
        let current = try await uciSections(token: token, config: config)
        guard current == original else { throw RPCError.server("The configuration changed on the router. Reload it before adding a section.") }
        if let name, current.contains(where: { $0.id == name }) { throw RPCError.server("A section with this name already exists.") }
        try await ensureNoStagedChanges(token: token)
        var arguments: [String: Any] = ["config": config, "type": type]
        if let name { arguments["name"] = name }
        _ = try await call(token: token, object: "uci", method: "add", arguments: arguments)
    }

    func stageRemoveUCISection(token: String, config: String, section: UCISection) async throws {
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": config, "section": section.id])
        guard let values = result["values"] as? [String: Any],
              try UCISection.parse(id: section.id, values: values).revision == section.revision else {
            throw RPCError.server("The section changed on the router. Reload it before removing it.")
        }
        try await ensureNoStagedChanges(token: token)
        _ = try await call(token: token, object: "uci", method: "delete", arguments: ["config": config, "section": section.id])
    }

    func stageUCIOption(token: String, config: String, section: UCISection, option: UCIOption, updated: UCIOptionValue) async throws {
        guard section.options.contains(option), !option.name.hasPrefix(".") else { throw RPCError.invalidResponse }
        switch (option.value, updated) {
        case (.string, .string), (.list, .list): break
        default: throw RPCError.invalidResponse
        }
        let value = try encodedUCIValue(updated)
        guard updated != option.value else { return }
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": config, "section": section.id])
        guard let values = result["values"] as? [String: Any],
              try UCISection.parse(id: section.id, values: values).revision == section.revision else {
            throw RPCError.server("The section changed on the router. Reload it before saving.")
        }
        try await ensureNoStagedChanges(token: token)
        _ = try await call(token: token, object: "uci", method: "set", arguments: ["config": config, "section": section.id, "values": [option.name: value]])
    }

    func stageNewUCIOption(token: String, config: String, section: UCISection, name: String, value: UCIOptionValue) async throws {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_")
        guard !name.isEmpty, name.utf8.count <= 255, name.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw RPCError.server("Option names may contain only letters, numbers, and underscores.")
        }
        let raw = try encodedUCIValue(value)
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": config, "section": section.id])
        guard let values = result["values"] as? [String: Any],
              try UCISection.parse(id: section.id, values: values).revision == section.revision else {
            throw RPCError.server("The section changed on the router. Reload it before saving.")
        }
        guard values[name] == nil else { throw RPCError.server("An option with this name already exists.") }
        try await ensureNoStagedChanges(token: token)
        _ = try await call(token: token, object: "uci", method: "set", arguments: ["config": config, "section": section.id, "values": [name: raw]])
    }

    private func encodedUCIValue(_ value: UCIOptionValue) throws -> Any {
        switch value {
        case .string(let text):
            guard text.utf8.count <= 65_536, !text.contains("\0") else { throw RPCError.server("The value is too large or contains a null character.") }
            return text
        case .list(let entries):
            guard !entries.isEmpty, entries.count <= 1024,
                  entries.allSatisfy({ !$0.contains("\0") && $0.utf8.count <= 4096 }) else {
                throw RPCError.server("A list must contain between 1 and 1024 valid entries.")
            }
            return entries
        }
    }

    func stageRemoveUCIOption(token: String, config: String, section: UCISection, option: UCIOption) async throws {
        guard section.options.contains(option), !option.name.hasPrefix(".") else { throw RPCError.invalidResponse }
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": config, "section": section.id])
        guard let values = result["values"] as? [String: Any],
              try UCISection.parse(id: section.id, values: values).revision == section.revision else {
            throw RPCError.server("The section changed on the router. Reload it before removing the option.")
        }
        try await ensureNoStagedChanges(token: token)
        _ = try await call(token: token, object: "uci", method: "delete", arguments: ["config": config, "section": section.id, "option": option.name])
    }

    func crontab(token: String) async throws -> CrontabSnapshot {
        do {
            let result = try await call(token: token, object: "file", method: "read", arguments: ["path": "/etc/crontabs/root"])
            guard let text = result["data"] as? String else { throw RPCError.invalidResponse }
            guard text.utf8.count <= 65_536 else { throw RPCError.server("The scheduled tasks file is too large to edit.") }
            return CrontabSnapshot(text: text, unverifiedEmpty: false)
        } catch RPCError.rpc(5) {
            let data: Data
            do {
                data = try await cgiRequest(token: token, endpoint: "cgi-download", field: "path", value: "/etc/crontabs/root", expectedMIMEType: "application/octet-stream", maximumBytes: 65_536)
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as URLError {
                throw error
            } catch {
                return CrontabSnapshot(text: "", unverifiedEmpty: true)
            }
            guard data.count <= 65_536, let text = String(data: data, encoding: .utf8) else { throw RPCError.invalidResponse }
            return CrontabSnapshot(text: text, unverifiedEmpty: false)
        }
    }

    func saveCrontab(token: String, original: CrontabSnapshot, updated: String) async throws {
        guard !original.unverifiedEmpty else { throw RPCError.server("The existing scheduled tasks could not be read. Reload them before saving.") }
        guard updated.utf8.count <= 65_536, !updated.contains("\0") else {
            throw RPCError.server("The scheduled tasks file must be no larger than 64 KiB and cannot contain null characters.")
        }
        guard try await crontab(token: token) == original else { throw RPCError.server("Scheduled tasks changed on the router. Reload them before saving.") }
        guard updated != original.text else { return }
        _ = try await call(token: token, object: "file", method: "write", arguments: ["path": "/etc/crontabs/root", "data": updated])
    }

    func reloadCron(token: String) async throws {
        let result = try await call(token: token, object: "file", method: "exec", arguments: ["command": "/etc/init.d/cron", "params": ["reload"]])
        guard let code = result["code"] as? Int else { throw RPCError.invalidResponse }
        guard code == 0 else { throw RPCError.server("Cron reload failed with exit code \(code).") }
    }

    func authorizedSSHKeys(token: String) async throws -> String {
        let result = try await call(token: token, object: "file", method: "read", arguments: ["path": "/etc/dropbear/authorized_keys"])
        guard let text = result["data"] as? String else { throw RPCError.invalidResponse }
        guard text.utf8.count <= 65_536 else { throw RPCError.server("The authorized keys file is too large to edit.") }
        return text
    }

    func saveAuthorizedSSHKeys(token: String, original: String, updated: String) async throws {
        guard updated.utf8.count <= 65_536, !updated.contains("\0"), !updated.contains("-----BEGIN ") else {
            throw RPCError.server("Enter public keys only, up to 64 KiB.")
        }
        guard try await authorizedSSHKeys(token: token) == original else {
            throw RPCError.server("Authorized keys changed on the router. Reload them before saving.")
        }
        guard updated != original else { return }
        _ = try await call(token: token, object: "file", method: "write", arguments: ["path": "/etc/dropbear/authorized_keys", "data": updated, "mode": 384])
    }

    func sshInstances(token: String) async throws -> [SSHInstance] {
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": "dropbear", "type": "dropbear"])
        guard let values = result["values"] as? [String: [String: Any]] else { throw RPCError.invalidResponse }
        return try values.map { id, value in
            func flag(_ key: String, default defaultValue: Bool) -> Bool {
                guard let raw = value[key] as? String else { return defaultValue }
                return ["1", "on", "true", "yes"].contains(raw.lowercased())
            }
            let data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
            let revision = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            let direct = value["DirectInterface"] as? String ?? ""
            let addresses = value["Interface"] as? String ?? ""
            let binding: SSHBinding = !direct.isEmpty ? .direct(direct) : (!addresses.isEmpty ? .addresses(addresses) : .all)
            return SSHInstance(id: id, enabled: flag("enable", default: true),
                               port: value["Port"] as? String ?? "22",
                               passwordAuth: flag("PasswordAuth", default: true),
                               rootPasswordAuth: flag("RootPasswordAuth", default: true),
                               gatewayPorts: flag("GatewayPorts", default: false), binding: binding, revision: revision)
        }.sorted { $0.id < $1.id }
    }

    func stageNewSSHInstance(token: String) async throws {
        try await ensureNoStagedChanges(token: token)
        _ = try await call(token: token, object: "uci", method: "add", arguments: ["config": "dropbear", "type": "dropbear", "values": ["enable": "0"]])
    }

    func stageRemoveSSHInstance(token: String, instance: SSHInstance) async throws {
        guard try await sshInstances(token: token).contains(instance) else { throw RPCError.server("SSH settings changed. Reload them before removing the instance.") }
        try await ensureNoStagedChanges(token: token)
        _ = try await call(token: token, object: "uci", method: "delete", arguments: ["config": "dropbear", "section": instance.id])
    }

    func stageSSHInstance(token: String, original: SSHInstance, enabled: Bool, port: String,
                          passwordAuth: Bool, rootPasswordAuth: Bool, gatewayPorts: Bool, binding: SSHBinding? = nil) async throws {
        guard !port.isEmpty, port.utf8.allSatisfy({ (48...57).contains($0) }), let number = Int(port), (1...65535).contains(number) else {
            throw RPCError.server("Enter a port between 1 and 65535.")
        }
        guard try await sshInstances(token: token).contains(original) else { throw RPCError.server("SSH settings changed. Reload them before saving.") }
        if let binding, binding != original.binding {
            let name: String
            switch binding {
            case .all: name = ""
            case .addresses(let value), .direct(let value):
                guard !value.isEmpty else { throw RPCError.server("Select a network interface.") }
                name = value
            }
            if !name.isEmpty {
                let network = try await call(token: token, object: "network.interface", method: "dump")
                guard let interfaces = network["interface"] as? [[String: Any]], interfaces.contains(where: { ($0["interface"] as? String) == name }) else {
                    throw RPCError.server("The selected network interface is no longer available.")
                }
            }
        }
        try await ensureNoStagedChanges(token: token)
        var values: [String: String] = [:]
        if enabled != original.enabled { values["enable"] = enabled ? "1" : "0" }
        if port != original.port { values["Port"] = port }
        if passwordAuth != original.passwordAuth { values["PasswordAuth"] = passwordAuth ? "on" : "off" }
        if rootPasswordAuth != original.rootPasswordAuth { values["RootPasswordAuth"] = rootPasswordAuth ? "on" : "off" }
        if gatewayPorts != original.gatewayPorts { values["GatewayPorts"] = gatewayPorts ? "on" : "off" }
        if let binding, binding != original.binding {
            switch binding {
            case .all: values["Interface"] = ""; values["DirectInterface"] = ""
            case .addresses(let name): values["Interface"] = name; values["DirectInterface"] = ""
            case .direct(let name): values["Interface"] = ""; values["DirectInterface"] = name
            }
        }
        guard !values.isEmpty else { return }
        _ = try await call(token: token, object: "uci", method: "set", arguments: ["config": "dropbear", "section": original.id, "values": values])
    }

    func upnpSettings(token: String) async throws -> UPnPSettings {
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": "upnpd", "section": "config"])
        guard let values = result["values"] as? [String: Any], values[".type"] as? String == "upnpd" else { throw RPCError.invalidResponse }
        let data = try JSONSerialization.data(withJSONObject: values, options: [.sortedKeys])
        let revision = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return UPnPSettings(enabled: (values["enabled"] as? String) == "1", upnp: (values["enable_upnp"] as? String ?? "1") != "0",
                            natpmp: (values["enable_natpmp"] as? String ?? "1") != "0", secureMode: (values["secure_mode"] as? String ?? "1") != "0", revision: revision)
    }

    func stageUPnPSettings(token: String, original: UPnPSettings, enabled: Bool, upnp: Bool, natpmp: Bool, secureMode: Bool) async throws {
        guard try await upnpSettings(token: token) == original else { throw RPCError.server("UPnP settings changed. Reload them before saving.") }
        try await ensureNoStagedChanges(token: token)
        var values: [String: String] = [:]
        if enabled != original.enabled { values["enabled"] = enabled ? "1" : "0" }
        if upnp != original.upnp { values["enable_upnp"] = upnp ? "1" : "0" }
        if natpmp != original.natpmp { values["enable_natpmp"] = natpmp ? "1" : "0" }
        if secureMode != original.secureMode { values["secure_mode"] = secureMode ? "1" : "0" }
        guard !values.isEmpty else { return }
        _ = try await call(token: token, object: "uci", method: "set", arguments: ["config": "upnpd", "section": "config", "values": values])
    }

    func upnpMappings(token: String) async throws -> [UPnPMapping] {
        let result = try await call(token: token, object: "luci.upnp", method: "get_status")
        guard let entries = result["rules"] as? [[String: Any]] else { throw RPCError.invalidResponse }
        return entries.compactMap { item in
            let id = (item["num"] as? String) ?? (item["num"] as? Int).map(String.init)
            guard let id, let number = Int(id), number > 0,
                  let address = item["intaddr"] as? String,
                  let internalPort = item["intport"] as? Int, let externalPort = item["extport"] as? Int,
                  let proto = item["proto"] as? String else { return nil }
            return UPnPMapping(id: id, host: item["host_hint"] as? String, internalAddress: address,
                               internalPort: internalPort, externalPort: externalPort, proto: proto,
                               description: item["descr"] as? String, expires: item["expires"] as? Int)
        }
    }

    func deleteUPnPMapping(token: String, mapping: UPnPMapping) async throws {
        let current = try await upnpMappings(token: token)
        guard current.contains(where: { $0.sameMapping(as: mapping) }) else {
            throw RPCError.server("The port mapping changed or expired. Refresh the list and try again.")
        }
        let result = try await call(token: token, object: "luci.upnp", method: "delete_rule", arguments: ["token": mapping.id])
        guard (result["result"] as? String) == "OK" else { throw RPCError.server("The router did not accept the deletion request.") }
    }

    func sqmQueues(token: String) async throws -> [SQMQueue] {
        let result = try await call(token: token, object: "uci", method: "get", arguments: ["config": "sqm", "type": "queue"])
        guard let values = result["values"] as? [String: [String: Any]] else { throw RPCError.invalidResponse }
        return try values.map { id, value in
            let data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
            let revision = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            return SQMQueue(id: id, interface: value["interface"] as? String ?? "", enabled: (value["enabled"] as? String) == "1",
                            download: value["download"] as? String ?? "0", upload: value["upload"] as? String ?? "0", revision: revision)
        }.sorted { $0.id < $1.id }
    }

    func stageSQMQueue(token: String, original: SQMQueue, enabled: Bool, download: String, upload: String) async throws {
        func validRate(_ text: String) -> Bool {
            !text.isEmpty && text.utf8.allSatisfy { (48...57).contains($0) } && (UInt32(text) != nil)
        }
        guard validRate(download), validRate(upload) else { throw RPCError.server("Enter valid non-negative rates in kbit/s.") }
        guard try await sqmQueues(token: token).contains(original) else { throw RPCError.server("The SQM queue changed. Reload it before saving.") }
        try await ensureNoStagedChanges(token: token)
        var values: [String: String] = [:]
        if enabled != original.enabled { values["enabled"] = enabled ? "1" : "0" }
        if download != original.download { values["download"] = download }
        if upload != original.upload { values["upload"] = upload }
        guard !values.isEmpty else { return }
        _ = try await call(token: token, object: "uci", method: "set", arguments: ["config": "sqm", "section": original.id, "values": values])
    }

    func installedPackages(token: String) async throws -> [InstalledPackage] {
        try await packageInventory(token: token).packages
    }

    func packageInventory(token: String) async throws -> PackageInventory {
        for backend in [PackageBackend.packageManager, .opkg] {
            guard let executable = backend.executable else { continue }
            do {
                let data = try await cgiRequest(token: token, endpoint: "cgi-exec", field: "command", value: "\(executable) list-installed")
                return PackageInventory(packages: try Self.parseInstalledPackages(data), backend: backend)
            } catch is CancellationError { throw CancellationError() }
            catch let error as URLError { throw error }
            catch { continue }
        }
        do {
            let result = try await call(token: token, object: "rpc-sys", method: "packagelist", arguments: ["all": true])
            guard let packages = result["packages"] as? [String: String] else { throw RPCError.invalidResponse }
            return PackageInventory(packages: packages.map { InstalledPackage(name: $0.key, version: $0.value) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }, backend: .rpcSys)
        } catch {
            throw RPCError.server("Could not load installed packages. Check that LuCI's package manager and cgi-io are installed and this account has access.")
        }
    }

    func runPackageAction(token: String, backend: PackageBackend, action: PackageAction, name: String) async throws -> PackageActionResult {
        guard let executable = backend.executable else { throw RPCError.server("The package manager is not available.") }
        guard action != .upgrade || backend == .packageManager else {
            throw RPCError.server("Individual package upgrades are not supported by this router's package interface.")
        }
        let first = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        let rest = first.union(CharacterSet(charactersIn: "+._-"))
        let command: String
        if action == .update {
            guard name.isEmpty else { throw RPCError.invalidResponse }
            command = "\(executable) update"
        } else {
            guard !name.isEmpty, name.utf8.count <= 255, let initial = name.unicodeScalars.first, first.contains(initial),
                  name.unicodeScalars.allSatisfy({ rest.contains($0) }) else {
                throw RPCError.server("Enter a valid package name.")
            }
            command = "\(executable) \(action.rawValue) \(name)"
        }
        let data = try await cgiRequest(token: token, endpoint: "cgi-exec", field: "command", value: command, timeout: 300, maximumBytes: 1_000_000)
        guard data.count <= 1_000_000,
              let result = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let code = result["code"] as? Int else { throw RPCError.invalidResponse }
        return PackageActionResult(code: code, stdout: result["stdout"] as? String ?? "", stderr: result["stderr"] as? String ?? "")
    }

    func availablePackages(token: String, backend: PackageBackend) async throws -> [InstalledPackage] {
        guard let executable = backend.executable else { throw RPCError.server("Available packages are not supported by this router's package interface.") }
        let data = try await cgiRequest(token: token, endpoint: "cgi-exec", field: "command", value: "\(executable) list-available", timeout: 120, maximumBytes: 32_000_000)
        if data.isEmpty { return [] }
        let packages = try Self.parseInstalledPackages(data, maximumBytes: 32_000_000)
        var seen = Set<String>()
        return packages.filter { seen.insert($0.id).inserted }
    }

    static func parseInstalledPackages(_ data: Data, maximumBytes: Int = 8_000_000) throws -> [InstalledPackage] {
        guard data.count <= maximumBytes, let text = String(data: data, encoding: .utf8) else { throw RPCError.invalidResponse }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("[") {
            guard let entries = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { throw RPCError.invalidResponse }
            let packages = entries.compactMap { item -> InstalledPackage? in
                guard let name = item["name"] as? String, let version = item["version"] as? String else { return nil }
                return InstalledPackage(name: name, version: version)
            }
            guard entries.isEmpty || !packages.isEmpty else { throw RPCError.invalidResponse }
            return packages.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        var packages: [InstalledPackage] = []
        var name: String?
        var version: String?
        var status: String?
        func appendPackage() {
            if let name, let version, status == nil || status?.split(separator: " ").contains("installed") == true {
                packages.append(InstalledPackage(name: name, version: version))
            }
            name = nil; version = nil; status = nil
        }
        for raw in text.components(separatedBy: .newlines) {
            if raw.isEmpty { appendPackage(); continue }
            if raw.hasPrefix("Package: ") { name = String(raw.dropFirst(9)) }
            else if raw.hasPrefix("Version: ") { version = String(raw.dropFirst(9)) }
            else if raw.hasPrefix("Status: ") { status = String(raw.dropFirst(8)) }
        }
        appendPackage()
        guard !packages.isEmpty else { throw RPCError.invalidResponse }
        return packages.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func processes(token: String) async throws -> [RouterProcess] {
        let result = try await call(token: token, object: "luci", method: "getProcessList")
        guard let entries = result["result"] as? [[String: Any]] else { throw RPCError.invalidResponse }
        return entries.compactMap { item in
            let pid = (item["PID"] as? Int) ?? (item["PID"] as? String).flatMap(Int.init)
            guard let pid, pid > 0, let command = item["COMMAND"] as? String else { return nil }
            func display(_ key: String) -> String {
                if let value = item[key] as? String { return value }
                if let value = item[key] as? NSNumber { return value.stringValue }
                return "—"
            }
            return RouterProcess(pid: pid, user: display("USER"), command: command, cpu: display("%CPU"), memory: display("%MEM"))
        }.sorted { $0.pid < $1.pid }
    }

    func signalProcess(token: String, process: RouterProcess, signal: ProcessSignal) async throws {
        guard process.pid > 1 else { throw RPCError.server("The init process cannot be signalled here.") }
        let current = try await processes(token: token)
        guard current.contains(where: { $0.pid == process.pid && $0.command == process.command && $0.user == process.user }) else {
            throw RPCError.server("The process changed or exited. Refresh the list and try again.")
        }
        let result = try await call(token: token, object: "file", method: "exec", arguments: ["command": "/bin/kill", "params": ["-\(signal.rawValue)", String(process.pid)]])
        guard let code = result["code"] as? Int else { throw RPCError.invalidResponse }
        guard code == 0 else { throw RPCError.server("The signal command failed with exit code \(code).") }
    }

    func reboot(token: String) async throws {
        try await ensureNoStagedChanges(token: token)
        let result = try await call(token: token, object: "system", method: "reboot")
        if let code = result["result"] as? Int, code != 0 {
            throw RPCError.server("The reboot request failed with code \(code).")
        }
    }

    func initScripts(token: String) async throws -> [InitScript] {
        let result = try await call(token: token, object: "rc", method: "list")
        return result.compactMap { name, value in
            guard let fields = value as? [String: Any], let enabled = fields["enabled"] as? Bool else { return nil }
            return InitScript(name: name, priority: fields["start"] as? Int, enabled: enabled, running: fields["running"] as? Bool)
        }.sorted {
            if $0.priority != $1.priority { return ($0.priority ?? Int.max) < ($1.priority ?? Int.max) }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    func runInitAction(token: String, name: String, action: InitAction) async throws {
        let result = try await call(token: token, object: "rc", method: "init", arguments: ["name": name, "action": action.rawValue])
        if let status = result["result"] as? Int, status != 0 {
            throw RPCError.server("The action failed with exit code \(status).")
        }
    }

    func runApplicationServiceAction(token: String, script: InitScript, action: InitAction) async throws {
        let scripts = try await initScripts(token: token)
        guard scripts.contains(script) else { throw RPCError.server("The service changed or is no longer available. Refresh and try again.") }
        try await runInitAction(token: token, name: script.name, action: action)
    }

    func call(token: String, object: String, method: String, arguments: [String: Any] = [:]) async throws -> [String: Any] {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 1, "method": "call", "params": [token, object, method, arguments]])
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw RPCError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw RPCError.server("HTTP \(http.statusCode) while contacting the router.") }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw RPCError.invalidResponse }
        if let error = json["error"] as? [String: Any] {
            if error["code"] as? Int == -32002 { throw RPCError.accessDenied }
            throw RPCError.server(error["message"] as? String ?? "JSON-RPC error.")
        }
        guard let result = json["result"] as? [Any], let status = result.first as? Int else { throw RPCError.invalidResponse }
        guard status == 0 else { throw RPCError.rpc(status) }
        return result.count > 1 ? (result[1] as? [String: Any] ?? [:]) : [:]
    }
}

private final class BoundedDownloadDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let maximumBytes: Int
    private let expectedMIMEType: String?
    private let statusErrorPrefix: String
    private let lock = NSLock()
    private var buffer = Data()
    private var storedError: Error?
    private var continuation: CheckedContinuation<Data, Error>?
    private var finished = false

    init(maximumBytes: Int, expectedMIMEType: String?, statusErrorPrefix: String) {
        self.maximumBytes = maximumBytes
        self.expectedMIMEType = expectedMIMEType
        self.statusErrorPrefix = statusErrorPrefix
    }

    func start(task: URLSessionDataTask) async throws -> Data {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                lock.lock()
                self.continuation = continuation
                let alreadyFinished = self.finished
                let error = self.storedError
                let data = self.buffer
                if alreadyFinished { self.continuation = nil }
                lock.unlock()

                if alreadyFinished {
                    if let error { continuation.resume(throwing: error) }
                    else { continuation.resume(returning: data) }
                } else {
                    task.resume()
                }
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else {
            fail(RPCError.invalidResponse)
            completionHandler(.cancel)
            return
        }
        guard http.statusCode == 200 else {
            fail(RPCError.server("\(statusErrorPrefix) (HTTP \(http.statusCode)). Check cgi-io and access permissions."))
            completionHandler(.cancel)
            return
        }
        if let expectedMIMEType, http.mimeType?.lowercased() != expectedMIMEType {
            fail(RPCError.invalidResponse)
            completionHandler(.cancel)
            return
        }
        if http.expectedContentLength > Int64(maximumBytes) {
            fail(RPCError.server("The router response exceeded the \(Self.limitLabel(maximumBytes)) limit."))
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        let exceeded = buffer.count + data.count > maximumBytes
        if !exceeded {
            buffer.append(data)
        }
        lock.unlock()
        if exceeded {
            fail(RPCError.server("The router response exceeded the \(Self.limitLabel(maximumBytes)) limit."))
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let alreadyFinished = finished
        let cont = continuation
        let errorToResume = storedError ?? error
        let data = buffer
        finished = true
        continuation = nil
        lock.unlock()
        guard !alreadyFinished, let cont else { return }
        if let errorToResume {
            cont.resume(throwing: errorToResume)
        } else {
            cont.resume(returning: data)
        }
    }

    private func fail(_ error: Error) {
        lock.lock()
        if storedError == nil { storedError = error }
        let alreadyFinished = finished
        let cont = continuation
        finished = true
        continuation = nil
        buffer.removeAll(keepingCapacity: false)
        lock.unlock()
        if !alreadyFinished, let cont {
            cont.resume(throwing: error)
        }
    }

    private static func limitLabel(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .binary)
    }
}
