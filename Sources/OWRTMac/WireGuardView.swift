import SwiftUI

struct WireGuardView: View {
    let client: RPCClient
    let token: String
    let interfaces: [NetworkInterface]
    let loading: Bool
    let refresh: () -> Void
    let change: (NetworkInterface) -> Void

    @State private var statuses: [WireGuardStatus] = []
    @State private var statusError: String?
    @State private var statusLoading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("WireGuard").font(.largeTitle.bold())
                    Text("WireGuard interfaces reported by the router.").foregroundStyle(.secondary)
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
                                Button(interface.isUp ? "Stop" : "Start") { change(interface) }
                                    .disabled(loading)
                            }
                            if let device = interface.device { LabeledContent("Device", value: device) }
                            LabeledContent("Addresses", value: interface.addresses.isEmpty ? "—" : interface.addresses.joined(separator: ", "))
                        }.padding(4)
                    }
                }
            }
            Divider()
            HStack {
                Text("Peers").font(.title2.bold())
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
        }.task { await loadStatus() }
    }

    private func loadStatus() async {
        statusLoading = true
        defer { statusLoading = false }
        do { statuses = try await client.wireGuardStatus(token: token); statusError = nil }
        catch { statusError = error.localizedDescription }
    }
}
