import AppKit
import SwiftUI

struct WireGuardView: View {
    let client: RPCClient
    let token: String
    let interfaces: [NetworkInterface]
    let loading: Bool
    @Binding var deadline: Date?
    let refresh: () -> Void
    let change: (NetworkInterface) -> Void

    @State private var statuses: [WireGuardStatus] = []
    @State private var configuredPeersByInterface: [String: [WireGuardConfiguredPeer]] = [:]
    @State private var statusError: String?
    @State private var statusLoading = false
    @State private var addingToInterface: String?
    @State private var removingPeer: WireGuardConfiguredPeer?
    @State private var generatedClientConfig: GeneratedClientConfig?

    struct GeneratedClientConfig: Identifiable {
        let id = UUID()
        let peerName: String
        let configText: String
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("WireGuard").font(.largeTitle.bold())
                    Text("WireGuard interfaces, peers, and client config generator.").foregroundStyle(.secondary)
                }
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Button("Refresh") { refresh(); Task { await loadStatus() } }.disabled(loading || statusLoading)
            }
            if interfaces.isEmpty {
                Text("No WireGuard interfaces found.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(32)
            } else {
                ForEach(interfaces) { interface in
                    GroupBox {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Label(interface.name, systemImage: "lock.shield").font(.headline)
                                Spacer()
                                Text(interface.isUp ? "Up" : "Down").foregroundStyle(.secondary)
                                Button("Add Peer…") { addingToInterface = interface.name }
                                    .disabled(loading || deadline != nil)
                                Button(interface.isUp ? "Stop" : "Start") { change(interface) }
                                    .disabled(loading)
                            }
                            if let device = interface.device { LabeledContent("Device", value: device) }
                            LabeledContent("Addresses", value: interface.addresses.isEmpty ? "—" : interface.addresses.joined(separator: ", "))

                            if let peers = configuredPeersByInterface[interface.name], !peers.isEmpty {
                                Divider()
                                Text("Configured Peers (UCI)").font(.subheadline.bold())
                                ForEach(peers) { peer in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(peer.description.isEmpty ? peer.id : peer.description).font(.subheadline.bold())
                                            Text("\(peer.publicKey.prefix(16))… · \(peer.allowedIPs.joined(separator: ", "))")
                                                .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                                        }
                                        Spacer()
                                        Button("Remove…", role: .destructive) { removingPeer = peer }
                                            .disabled(loading || deadline != nil)
                                    }
                                }
                            }
                        }.padding(4)
                    }
                }
            }
            Divider()
            HStack {
                Text("Live Peer Status").font(.title2.bold())
                if statusLoading { ProgressView().controlSize(.small) }
            }
            if let statusError {
                Text("Peer status unavailable: \(statusError)").foregroundStyle(.secondary).textSelection(.enabled)
            } else if !statusLoading && statuses.isEmpty {
                Text("No active WireGuard instances reported.").foregroundStyle(.secondary)
            }
            ForEach(statuses) { status in
                GroupBox(status.id) {
                    VStack(alignment: .leading, spacing: 10) {
                        if let key = status.publicKey, key != "(none)" { LabeledContent("Public key", value: key).textSelection(.enabled) }
                        if let port = status.listenPort { LabeledContent("Listen port", value: port) }
                        if status.peers.isEmpty { Text("No peers reported.").foregroundStyle(.secondary) }
                        ForEach(status.peers) { peer in
                            Divider()
                            VStack(alignment: .leading, spacing: 6) {
                                Text(peer.name.flatMap { $0.isEmpty ? nil : $0 } ?? "Unnamed peer").font(.headline)
                                LabeledContent("Public key", value: peer.publicKey).textSelection(.enabled)
                                if let endpoint = peer.endpoint { LabeledContent("Endpoint", value: endpoint) }
                                if !peer.allowedIPs.isEmpty { LabeledContent("Allowed IPs", value: peer.allowedIPs.joined(separator: ", ")) }
                                LabeledContent("Last handshake", value: peer.handshake?.formatted(date: .abbreviated, time: .standard) ?? "Never")
                                if let received = peer.received { LabeledContent("Received", value: ByteCountFormatter.string(fromByteCount: Int64(clamping: received), countStyle: .file)) }
                                if let transmitted = peer.transmitted { LabeledContent("Sent", value: ByteCountFormatter.string(fromByteCount: Int64(clamping: transmitted), countStyle: .file)) }
                            }
                        }
                    }.padding(4)
                }
            }
        }
        .task { await loadStatus() }
        .onChange(of: deadline) { value in if value == nil { Task { await loadStatus() } } }
        .sheet(item: Binding(
            get: { addingToInterface.map { IdentifiedString(id: $0) } },
            set: { addingToInterface = $0?.id }
        )) { target in
            let status = statuses.first(where: { $0.id == target.id })
            NewWireGuardPeerSheet(
                client: client, token: token, interface: target.id,
                serverPublicKey: status?.publicKey, serverPort: status?.listenPort,
                deadline: $deadline,
                onGeneratedConfig: { name, conf in
                    generatedClientConfig = GeneratedClientConfig(peerName: name, configText: conf)
                }
            )
        }
        .sheet(item: $generatedClientConfig) { item in
            WireGuardConfigExportSheet(peerName: item.peerName, configText: item.configText)
        }
        .alert(item: $removingPeer) { peer in
            Alert(
                title: Text("Remove WireGuard peer?"),
                message: Text("Remove peer \(peer.description.isEmpty ? peer.id : peer.description) from \(peer.interface)? Changes roll back after 90 seconds unless confirmed."),
                primaryButton: .destructive(Text("Remove")) { Task { await removePeer(peer) } },
                secondaryButton: .cancel()
            )
        }
    }

    private func loadStatus() async {
        statusLoading = true
        defer { statusLoading = false }
        do { statuses = try await client.wireGuardStatus(token: token); statusError = nil }
        catch { statusError = error.localizedDescription }

        var peersMap: [String: [WireGuardConfiguredPeer]] = [:]
        for iface in interfaces {
            if let peers = try? await client.wireGuardConfiguredPeers(token: token, interface: iface.name) {
                peersMap[iface.name] = peers
            }
        }
        configuredPeersByInterface = peersMap
    }

    private func removePeer(_ peer: WireGuardConfiguredPeer) async {
        statusLoading = true
        defer { statusLoading = false }
        do {
            try await client.stageRemoveWireGuardPeer(token: token, peer: peer)
            let limit = Date().addingTimeInterval(90)
            do {
                try await client.applyWithRollback(token: token, timeout: 90)
                deadline = limit
            } catch {
                statusError = "Could not verify whether the change was applied: \(error.localizedDescription)."
            }
        } catch {
            statusError = error.localizedDescription
        }
    }
}

private struct IdentifiedString: Identifiable {
    let id: String
}

private struct NewWireGuardPeerSheet: View {
    let client: RPCClient
    let token: String
    let interface: String
    let serverPublicKey: String?
    let serverPort: String?
    @Binding var deadline: Date?
    let onGeneratedConfig: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var description = ""
    @State private var keyPair = RPCClient.generateWireGuardKeyPair()
    @State private var generatedPublicKey = ""
    @State private var allowedIPs = "10.0.0.2/32"
    @State private var endpointHost = ""
    @State private var clientDNS = "1.1.1.1"
    @State private var keepalive = "25"
    @State private var routeAllowedIPs = true
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add WireGuard Peer (\(interface))").font(.title2.bold())
            TextField("Peer name / description", text: $description).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Client public key", text: $keyPair.publicKey).textFieldStyle(.roundedBorder)
                Button("Regenerate Keys") {
                    keyPair = RPCClient.generateWireGuardKeyPair()
                    generatedPublicKey = keyPair.publicKey
                }
            }
            TextField("Allowed IPs (comma-separated CIDR)", text: $allowedIPs).textFieldStyle(.roundedBorder)
            TextField("Persistent keepalive (seconds)", text: $keepalive).textFieldStyle(.roundedBorder)
            Toggle("Route allowed IPs", isOn: $routeAllowedIPs)
            Divider()
            Text("Client Config Export (optional)").font(.caption.bold()).foregroundStyle(.secondary)
            TextField("Router public endpoint host (e.g. vpn.example.com)", text: $endpointHost).textFieldStyle(.roundedBorder)
            TextField("Client DNS", text: $clientDNS).textFieldStyle(.roundedBorder)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                if saving { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.disabled(saving)
                Button("Apply") { Task { await save() } }
                    .keyboardShortcut(.defaultAction).disabled(saving || deadline != nil)
            }
        }.padding(24).frame(width: 520)
        .onAppear { generatedPublicKey = keyPair.publicKey }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        error = nil
        let ips = allowedIPs.split(whereSeparator: { $0 == "," || $0.isWhitespace }).map(String.init).filter { !$0.isEmpty }
        do {
            try await client.stageNewWireGuardPeer(
                token: token, interface: interface,
                description: description.trimmingCharacters(in: .whitespacesAndNewlines),
                publicKey: keyPair.publicKey.trimmingCharacters(in: .whitespacesAndNewlines),
                presharedKey: "", allowedIPs: ips,
                persistentKeepalive: keepalive.trimmingCharacters(in: .whitespacesAndNewlines),
                routeAllowedIPs: routeAllowedIPs
            )
            let limit = Date().addingTimeInterval(90)
            do {
                try await client.applyWithRollback(token: token, timeout: 90)
                deadline = limit
                let host = endpointHost.trimmingCharacters(in: .whitespacesAndNewlines)
                let port = serverPort ?? "51820"
                let serverKey = serverPublicKey ?? "<ROUTER_PUBLIC_KEY>"
                let clientPrivate = keyPair.publicKey.trimmingCharacters(in: .whitespacesAndNewlines) == generatedPublicKey
                    ? keyPair.privateKey
                    : "<CLIENT_PRIVATE_KEY>"
                let conf = """
                [Interface]
                PrivateKey = \(clientPrivate)
                Address = \(ips.first ?? "10.0.0.2/32")
                DNS = \(clientDNS)

                [Peer]
                PublicKey = \(serverKey)
                AllowedIPs = 0.0.0.0/0, ::/0
                Endpoint = \(host.isEmpty ? "<ROUTER_HOST>" : host):\(port)
                PersistentKeepalive = \(keepalive.isEmpty ? "25" : keepalive)
                """
                let peerLabel = description.isEmpty ? "wireguard-peer" : description
                dismiss()
                onGeneratedConfig(peerLabel, conf)
            } catch {
                self.error = "Could not verify whether the change was applied: \(error.localizedDescription)."
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct WireGuardConfigExportSheet: View {
    let peerName: String
    let configText: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Client Configuration: \(peerName)").font(.title2.bold())
            HStack(alignment: .top, spacing: 16) {
                Text(configText)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                if let qr = QRCodeGenerator.image(from: configText, size: 180) {
                    Image(nsImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 180, height: 180)
                        .background(Color.white)
                        .cornerRadius(8)
                }
            }
            HStack {
                Button("Copy Config") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(configText, forType: .string)
                }
                Button("Save .conf…") {
                    let panel = NSSavePanel()
                    panel.nameFieldStringValue = "\(peerName).conf"
                    if panel.runModal() == .OK, let url = panel.url {
                        try? configText.write(to: url, atomically: true, encoding: .utf8)
                    }
                }
                Spacer()
                Button("Close") { dismiss() }
            }
        }.padding(24).frame(width: 620)
    }
}
