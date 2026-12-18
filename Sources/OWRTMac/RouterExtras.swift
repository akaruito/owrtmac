import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Darwin
import Foundation
import Network
import UserNotifications

// MARK: - QR Code Generation

enum QRCodeGenerator {
    private static let context = CIContext()

    static func image(from string: String, size: CGFloat = 220) -> NSImage? {
        guard let data = string.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scale = max(1, floor(size / max(output.extent.width, 1)))
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: scaled.extent.width, height: scaled.extent.height))
    }

    static func wifiPayload(ssid: String, password: String, encryption: String?, hidden: Bool = false) -> String {
        func escape(_ text: String) -> String {
            text.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: ";", with: "\\;")
                .replacingOccurrences(of: ",", with: "\\,")
                .replacingOccurrences(of: ":", with: "\\:")
        }
        let type: String
        if let encryption, encryption.contains("sae") || encryption.contains("psk") {
            type = "WPA"
        } else if let encryption, encryption.contains("wep") {
            type = "WEP"
        } else {
            type = password.isEmpty ? "nopass" : "WPA"
        }
        let hiddenFlag = hidden ? "H:true;" : ""
        return "WIFI:T:\(type);S:\(escape(ssid));P:\(escape(password));\(hiddenFlag);"
    }
}

// MARK: - Local Wake-on-LAN Packet

enum WakeOnLAN {
    static func magicPacket(mac: String) throws -> Data {
        let cleaned = mac.trimmingCharacters(in: .whitespacesAndNewlines)
        guard RPCClient.isValidMAC(cleaned) else {
            throw RPCError.server("Enter a valid MAC address (AA:BB:CC:DD:EE:FF).")
        }
        let bytes = cleaned.split(separator: ":").compactMap { UInt8($0, radix: 16) }
        guard bytes.count == 6 else { throw RPCError.server("Invalid MAC address.") }
        var packet = Data(repeating: 0xFF, count: 6)
        for _ in 0..<16 { packet.append(contentsOf: bytes) }
        return packet
    }

    static func sendLocalBroadcast(mac: String, port: UInt16 = 9) throws {
        let packet = try magicPacket(mac: mac)
        let sock = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard sock >= 0 else { throw RPCError.server("Could not open UDP socket for Wake-on-LAN.") }
        defer { Darwin.close(sock) }
        var broadcast: Int32 = 1
        setsockopt(sock, SOL_SOCKET, SO_BROADCAST, &broadcast, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("255.255.255.255")
        let sent = packet.withUnsafeBytes { rawBuffer in
            withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    sendto(sock, rawBuffer.baseAddress, packet.count, 0, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        guard sent == packet.count else {
            throw RPCError.server("Failed to broadcast Wake-on-LAN magic packet.")
        }
    }
}

// MARK: - Local UCI Snapshots & Diff

struct UCISnapshot: Codable, Identifiable, Equatable {
    let id: UUID
    let deviceID: UUID?
    let deviceName: String
    let label: String
    let createdAt: Date
    let content: String
}

enum SnapshotDiffLineKind {
    case context, added, removed
}

struct SnapshotDiffLine: Identifiable, Equatable {
    let id = UUID()
    let kind: SnapshotDiffLineKind
    let text: String
}

struct UCISnapshotStore {
    private let defaultsKey = "savedUCISnapshots"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> [UCISnapshot] {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode([UCISnapshot].self, from: data) else { return [] }
        return decoded.sorted { $0.createdAt > $1.createdAt }
    }

    func save(_ snapshots: [UCISnapshot]) throws {
        let data = try JSONEncoder().encode(snapshots)
        defaults.set(data, forKey: defaultsKey)
    }

    static func diff(old oldText: String, new newText: String) -> [SnapshotDiffLine] {
        let oldLines = oldText.components(separatedBy: .newlines)
        let newLines = newText.components(separatedBy: .newlines)
        let difference = newLines.difference(from: oldLines)
        var removedIndices = Set<Int>()
        var insertedIndices = Set<Int>()
        for change in difference {
            switch change {
            case .remove(let offset, _, _): removedIndices.insert(offset)
            case .insert(let offset, _, _): insertedIndices.insert(offset)
            }
        }
        var result: [SnapshotDiffLine] = []
        var oldIndex = 0
        var newIndex = 0
        while oldIndex < oldLines.count || newIndex < newLines.count {
            if oldIndex < oldLines.count && removedIndices.contains(oldIndex) {
                result.append(SnapshotDiffLine(kind: .removed, text: "- " + oldLines[oldIndex]))
                oldIndex += 1
            } else if newIndex < newLines.count && insertedIndices.contains(newIndex) {
                result.append(SnapshotDiffLine(kind: .added, text: "+ " + newLines[newIndex]))
                newIndex += 1
            } else if oldIndex < oldLines.count && newIndex < newLines.count {
                result.append(SnapshotDiffLine(kind: .context, text: "  " + newLines[newIndex]))
                oldIndex += 1
                newIndex += 1
            } else if oldIndex < oldLines.count {
                result.append(SnapshotDiffLine(kind: .removed, text: "- " + oldLines[oldIndex]))
                oldIndex += 1
            } else if newIndex < newLines.count {
                result.append(SnapshotDiffLine(kind: .added, text: "+ " + newLines[newIndex]))
                newIndex += 1
            }
        }
        return result
    }
}

// MARK: - Router Discovery (Gateway + Bonjour)

struct DiscoveredRouter: Identifiable, Hashable {
    let id: String
    let name: String
    let address: String
    let source: String
}

@MainActor
final class RouterDiscovery: ObservableObject {
    @Published private(set) var routers: [DiscoveredRouter] = []
    @Published private(set) var scanning = false
    private var browsers: [NWBrowser] = []

    func startScan() {
        stopScan()
        scanning = true
        var initial: [DiscoveredRouter] = []
        if let gateway = Self.defaultGatewayIP() {
            initial.append(DiscoveredRouter(
                id: "gateway:\(gateway)",
                name: "Default Gateway (\(gateway))",
                address: "https://\(gateway)",
                source: "Default route"
            ))
        }
        routers = initial

        for (serviceType, scheme, label) in [("_https._tcp", "https", "Bonjour HTTPS"), ("_http._tcp", "http", "Bonjour HTTP")] {
            let browser = NWBrowser(for: .bonjour(type: serviceType, domain: "local."), using: .tcp)
            browser.browseResultsChangedHandler = { [weak self] results, _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    for result in results {
                        if case .service(let name, _, _, _) = result.endpoint {
                            let host = name.lowercased().replacingOccurrences(of: " ", with: "-") + ".local"
                            let entry = DiscoveredRouter(
                                id: "\(serviceType):\(name)",
                                name: name,
                                address: "\(scheme)://\(host)",
                                source: label
                            )
                            if !self.routers.contains(where: { $0.id == entry.id }) {
                                self.routers.append(entry)
                            }
                        }
                    }
                }
            }
            browser.start(queue: .main)
            browsers.append(browser)
        }
        Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            stopScan()
        }
    }

    func stopScan() {
        for browser in browsers { browser.cancel() }
        browsers.removeAll()
        scanning = false
    }

    static func defaultGatewayIP() -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/sbin/route")
        process.arguments = ["-n", "get", "default"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard let output = String(data: data, encoding: .utf8) else { return nil }
            for line in output.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("gateway:") {
                    let ip = trimmed.dropFirst(8).trimmingCharacters(in: .whitespaces)
                    if RPCClient.isValidIPv4(ip) { return ip }
                }
            }
        } catch {
            return nil
        }
        return nil
    }
}

// MARK: - Notifications & Device Reachability

enum NotificationManager {
    private static var isAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    static func requestAuthorizationIfNeeded() {
        guard isAppBundle else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func postAlert(title: String, body: String) {
        guard isAppBundle else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

// MARK: - Shared Router Connection State (for MenuBarExtra & Multi-Window)

@MainActor
final class RouterRegistry: ObservableObject {
    static let shared = RouterRegistry()

    struct ActiveConnection: Identifiable {
        let id: UUID
        let name: String
        let address: String
        let hostname: String
        let release: String
        let wanUp: Bool?
        let uptime: TimeInterval
    }

    @Published private(set) var activeConnections: [UUID: ActiveConnection] = [:]

    func update(windowID: UUID, deviceName: String, address: String, overview: RouterOverview?) {
        guard let overview else {
            activeConnections.removeValue(forKey: windowID)
            return
        }
        let wan = overview.interfaces.first(where: { $0.name == "wan" || $0.name == "wan6" })
        activeConnections[windowID] = ActiveConnection(
            id: windowID,
            name: deviceName.isEmpty ? overview.hostname : deviceName,
            address: address,
            hostname: overview.hostname,
            release: overview.release,
            wanUp: wan?.isUp,
            uptime: overview.uptime
        )
    }
}
