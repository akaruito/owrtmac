import Foundation

struct ResourceSnapshot: Identifiable, Equatable {
    let id = UUID()
    let timestamp: Date
    let memoryUsed: UInt64
    let memoryTotal: UInt64
    let memoryAvailable: UInt64?
    let load1: Double
    let load5: Double
    let load15: Double
    let conntrackCount: Int?
    let conntrackMax: Int?
    let temperatureCelsius: Double?

    var memoryUsageFraction: Double {
        guard memoryTotal > 0 else { return 0 }
        return Double(memoryUsed) / Double(memoryTotal)
    }
}

struct StorageVolume: Identifiable, Equatable {
    let id: String
    let filesystem: String
    let mountPoint: String
    let totalBytes: UInt64
    let usedBytes: UInt64
    let availableBytes: UInt64
}

struct ConntrackEntry: Identifiable, Equatable {
    let id: String
    let proto: String
    let state: String?
    let src: String
    let dst: String
    let sport: String?
    let dport: String?
    let bytes: UInt64?
    let packets: UInt64?
}

struct UpgradablePackage: Identifiable, Equatable {
    let name: String
    let currentVersion: String
    let newVersion: String
    var id: String { name }
}

extension RPCClient {
    func resourceSnapshot(token: String) async throws -> ResourceSnapshot {
        let info = try await call(token: token, object: "system", method: "info")
        guard let memoryFields = info["memory"] as? [String: Any],
              let total = memoryFields["total"] as? UInt64,
              let free = memoryFields["free"] as? UInt64,
              free <= total else {
            throw RPCError.invalidResponse
        }
        let loads = (info["load"] as? [Double] ?? []).map { $0 / 65535.0 }
        let conntrackCount = try? await readIntFile(token: token, path: "/proc/sys/net/netfilter/nf_conntrack_count")
        let conntrackMax = try? await readIntFile(token: token, path: "/proc/sys/net/netfilter/nf_conntrack_max")
        let tempMilli = try? await readIntFile(token: token, path: "/sys/class/thermal/thermal_zone0/temp")
        let tempCelsius = tempMilli.map { Double($0) / 1000.0 }
        return ResourceSnapshot(
            timestamp: Date(),
            memoryUsed: total - free,
            memoryTotal: total,
            memoryAvailable: memoryFields["available"] as? UInt64,
            load1: loads.indices.contains(0) ? loads[0] : 0,
            load5: loads.indices.contains(1) ? loads[1] : 0,
            load15: loads.indices.contains(2) ? loads[2] : 0,
            conntrackCount: conntrackCount,
            conntrackMax: conntrackMax,
            temperatureCelsius: tempCelsius
        )
    }

    private func readIntFile(token: String, path: String) async throws -> Int {
        let result = try await call(token: token, object: "file", method: "read", arguments: ["path": path])
        guard let raw = result["data"] as? String,
              let value = Int(raw.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw RPCError.invalidResponse
        }
        return value
    }

    func storageVolumes(token: String) async throws -> [StorageVolume] {
        let result = try await call(token: token, object: "file", method: "exec", arguments: [
            "command": "/bin/df", "params": ["-kP"]
        ])
        guard let stdout = result["stdout"] as? String else { throw RPCError.invalidResponse }
        return Self.parseDFOutput(stdout)
    }

    static func parseDFOutput(_ output: String) -> [StorageVolume] {
        let lines = output.components(separatedBy: .newlines).dropFirst()
        return lines.enumerated().compactMap { index, rawLine in
            let parts = rawLine.split(whereSeparator: \.isWhitespace).map(String.init)
            guard parts.count >= 6,
                  let totalKB = UInt64(parts[1]),
                  let usedKB = UInt64(parts[2]),
                  let availableKB = UInt64(parts[3]),
                  totalKB > 0 else { return nil }
            let mount = parts[5...].joined(separator: " ")
            return StorageVolume(
                id: "\(index):\(mount)",
                filesystem: parts[0],
                mountPoint: mount,
                totalBytes: totalKB * 1024,
                usedBytes: usedKB * 1024,
                availableBytes: availableKB * 1024
            )
        }
    }

    func conntrackEntries(token: String) async throws -> [ConntrackEntry] {
        let result = try await call(token: token, object: "file", method: "read", arguments: ["path": "/proc/net/nf_conntrack"])
        guard let text = result["data"] as? String else { throw RPCError.invalidResponse }
        return Self.parseConntrack(text)
    }

    static func parseConntrack(_ text: String, limit: Int = 2000) -> [ConntrackEntry] {
        var entries: [ConntrackEntry] = []
        for (index, rawLine) in text.components(separatedBy: .newlines).enumerated() {
            guard entries.count < limit else { break }
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard tokens.count >= 4 else { continue }
            let proto = tokens[2]
            var state: String?
            var src: String?
            var dst: String?
            var sport: String?
            var dport: String?
            var bytesTotal: UInt64 = 0
            var packetsTotal: UInt64 = 0
            var hasBytes = false
            var hasPackets = false

            for token in tokens.dropFirst(4) {
                if let eq = token.firstIndex(of: "=") {
                    let key = String(token[..<eq])
                    let value = String(token[token.index(after: eq)...])
                    switch key {
                    case "src": if src == nil { src = value }
                    case "dst": if dst == nil { dst = value }
                    case "sport": if sport == nil { sport = value }
                    case "dport": if dport == nil { dport = value }
                    case "bytes":
                        if let v = UInt64(value) { bytesTotal &+= v; hasBytes = true }
                    case "packets":
                        if let v = UInt64(value) { packetsTotal &+= v; hasPackets = true }
                    default: break
                    }
                } else if state == nil, !token.hasPrefix("["), token.allSatisfy({ $0.isLetter || $0 == "_" }) {
                    state = token
                }
            }
            guard let src, let dst else { continue }
            entries.append(ConntrackEntry(
                id: "\(index):\(proto):\(src):\(sport ?? "")->\(dst):\(dport ?? "")",
                proto: proto,
                state: state,
                src: src,
                dst: dst,
                sport: sport,
                dport: dport,
                bytes: hasBytes ? bytesTotal : nil,
                packets: hasPackets ? packetsTotal : nil
            ))
        }
        return entries
    }

    func upgradablePackages(token: String, backend: PackageBackend) async throws -> [UpgradablePackage] {
        guard let executable = backend.executable else {
            throw RPCError.server("Upgradable package listing is not supported by this router's package interface.")
        }
        let data = try await cgiRequest(token: token, endpoint: "cgi-exec", field: "command", value: "\(executable) list-upgradable", timeout: 120)
        return try Self.parseUpgradablePackages(data)
    }

    static func parseUpgradablePackages(_ data: Data) throws -> [UpgradablePackage] {
        guard data.count <= 8_000_000, let text = String(data: data, encoding: .utf8) else { throw RPCError.invalidResponse }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [] }
        if trimmed.hasPrefix("[") {
            guard let entries = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { throw RPCError.invalidResponse }
            return entries.compactMap { item in
                guard let name = item["name"] as? String else { return nil }
                let old = item["version"] as? String ?? (item["old_version"] as? String ?? "—")
                let new = item["new_version"] as? String ?? (item["upgrade"] as? String ?? "—")
                return UpgradablePackage(name: name, currentVersion: old, newVersion: new)
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        if trimmed.lowercased().contains("access denied") { throw RPCError.invalidResponse }
        var packages: [UpgradablePackage] = []
        for line in trimmed.components(separatedBy: .newlines) {
            let parts = line.components(separatedBy: " - ").map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count >= 3, !parts[0].isEmpty {
                packages.append(UpgradablePackage(name: parts[0], currentVersion: parts[1], newVersion: parts[2]))
            }
        }
        return packages.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func downloadBackupArchive(token: String) async throws -> Data {
        let data = try await cgiRequest(token: token, endpoint: "cgi-backup", field: "sessionid", value: token, timeout: 120, maximumBytes: 64_000_000)
        // cgiRequest sends sessionid twice if field == "sessionid", which is harmless; validate gzip header (0x1f 0x8b)
        guard data.count >= 2, data[data.startIndex] == 0x1f, data[data.index(after: data.startIndex)] == 0x8b else {
            throw RPCError.server("The router did not return a valid gzip backup archive. Check cgi-io and permissions.")
        }
        return data
    }

    func setRouterPassword(token: String, username: String, password: String) async throws {
        guard !username.isEmpty, !password.isEmpty, password.utf8.count <= 128, !password.contains("\0") else {
            throw RPCError.server("Enter a valid non-empty password of up to 128 bytes.")
        }
        let result = try await call(token: token, object: "luci", method: "setPassword", arguments: [
            "username": username,
            "password": password
        ])
        if let code = result["result"] as? Int, code != 0 {
            throw RPCError.server("Password update failed with code \(code).")
        }
    }

    func exportUCIConfigurationText(token: String) async throws -> String {
        let configs = try await uciConfigurations(token: token)
        var lines: [String] = []
        for config in configs {
            guard let sections = try? await uciSections(token: token, config: config) else { continue }
            lines.append("# config \(config)")
            for section in sections {
                lines.append("config \(section.type) '\(section.id)'")
                for option in section.options {
                    switch option.value {
                    case .string(let val):
                        lines.append("\toption \(option.name) '\(val)'")
                    case .list(let list):
                        for item in list {
                            lines.append("\tlist \(option.name) '\(item)'")
                        }
                    }
                }
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}
