import SwiftUI

struct UPnPView: View {
    let client: RPCClient
    let token: String
    let readOnly: Bool
    @Binding var deadline: Date?
    @Environment(\.dismiss) private var dismiss
    @State private var mappings: [UPnPMapping] = []
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?
    @State private var pending: UPnPMapping?
    @State private var showingSettings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("UPnP Port Mappings").font(.title2.bold())
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Button("Settings…") { showingSettings = true }.disabled(loading || readOnly || deadline != nil)
                Button("Refresh") { Task { await load() } }.disabled(loading)
            }
            Text("Mappings created by devices on the network. Removing a mapping may interrupt its connection.")
                .font(.callout).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if loaded && mappings.isEmpty { Text("No active mappings.").foregroundStyle(.secondary) }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(mappings) { mapping in
                        GroupBox {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(mapping.host.flatMap { $0.isEmpty ? nil : $0 } ?? mapping.internalAddress).font(.headline)
                                    Spacer()
                                    Button("Delete…", role: .destructive) { pending = mapping }.disabled(loading || readOnly)
                                }
                                LabeledContent("Protocol", value: mapping.proto)
                                LabeledContent("External port", value: String(mapping.externalPort))
                                LabeledContent("Destination", value: "\(mapping.internalAddress):\(mapping.internalPort)")
                                if let description = mapping.description, !description.isEmpty { LabeledContent("Description", value: description) }
                                if let expires = mapping.expires, expires > 0 {
                                    LabeledContent("Expires in", value: Duration.seconds(expires).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated)))
                                }
                            }.padding(4)
                        }
                    }
                }
            }
            HStack { Spacer(); Button("Close") { dismiss() } }
        }.padding(24).frame(minWidth: 500, minHeight: 350)
            .task { await load() }
            .sheet(isPresented: $showingSettings) {
                UPnPSettingsView(client: client, token: token, deadline: $deadline, onApplied: { dismiss() })
            }
            .alert(item: $pending) { mapping in
                Alert(title: Text("Delete port mapping?"),
                      message: Text("Remove the \(mapping.proto) mapping for external port \(mapping.externalPort)?"),
                      primaryButton: .destructive(Text("Delete")) { Task { await remove(mapping) } },
                      secondaryButton: .cancel())
            }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do { mappings = try await client.upnpMappings(token: token); loaded = true; error = nil }
        catch { self.error = error.localizedDescription }
    }

    private func remove(_ mapping: UPnPMapping) async {
        loading = true
        defer { loading = false }
        do {
            try await client.deleteUPnPMapping(token: token, mapping: mapping)
            mappings = try await client.upnpMappings(token: token)
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
