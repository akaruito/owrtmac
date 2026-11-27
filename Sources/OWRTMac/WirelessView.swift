import SwiftUI

struct WirelessView: View {
    let client: RPCClient
    let token: String

    @State private var radios: [WirelessRadio] = []
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?
    @State private var configurationError: String?
    @State private var editing: WirelessNetwork?
    @State private var newSSID = ""
    @State private var newPassword = ""
    @State private var editingPassword = false
    @Binding var deadline: Date?
    @State private var notice: String?
    @State private var pendingToggle: WirelessNetwork?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Wireless").font(.largeTitle.bold())
                    Text("Radio and wireless network status.").foregroundStyle(.secondary)
                }
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await load() } }.disabled(loading)
            }
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if let configurationError {
                Text("Wireless configuration could not be loaded: \(configurationError) Disabled networks may be missing, and editing is unavailable.")
                    .foregroundStyle(.secondary).textSelection(.enabled)
            }
            if let notice { Text(notice).foregroundStyle(.secondary) }
            if loaded && radios.isEmpty {
                Text("No wireless radios found.").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(32)
            }
            ForEach(radios) { radio in
                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label(radio.name, systemImage: "antenna.radiowaves.left.and.right").font(.headline)
                            Spacer()
                            Text(radio.disabled ? "Disabled" : radio.pending ? "Starting" : radio.up ? "Up" : "Down")
                                .foregroundStyle(.secondary)
                        }
                        if let channel = radio.channel { LabeledContent("Channel", value: channel) }
                        if radio.networks.isEmpty {
                            Text("No wireless networks reported.").foregroundStyle(.secondary)
                        } else {
                            ForEach(radio.networks) { network in
                                Divider()
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(network.name.flatMap { $0.isEmpty ? nil : $0 } ?? "Hidden network").font(.headline)
                                        Spacer()
                                        if let disabled = network.disabled {
                                            Text(disabled ? "Disabled" : "Enabled").font(.caption).foregroundStyle(.secondary)
                                            Button(disabled ? "Enable…" : "Disable…") { pendingToggle = network }
                                                .disabled(loading || deadline != nil)
                                        }
                                        if network.section != nil && configurationError == nil {
                                            Menu("Edit") {
                                                Button("Network Name…") { editingPassword = false; newSSID = network.name ?? ""; editing = network }
                                                if RPCClient.supportsWirelessPassword(network.encryption) {
                                                    Button("Password…") { editingPassword = true; newPassword = ""; editing = network }
                                                }
                                            }.disabled(loading || deadline != nil)
                                        }
                                    }
                                    if let mode = network.mode { LabeledContent("Mode", value: mode) }
                                    if let interface = network.interface { LabeledContent("Interface", value: interface) }
                                    if let encryption = network.encryption { LabeledContent("Encryption", value: encryption) }
                                }
                            }
                        }
                    }.padding(4)
                }
            }
        }
        .task { await load() }
        .onChange(of: deadline) { value in
            if value == nil { Task { await load() } }
        }
        .alert(item: $pendingToggle) { network in
            let enable = network.disabled == true
            return Alert(title: Text(enable ? "Enable wireless network?" : "Disable wireless network?"),
                         message: Text("This change may disconnect wireless clients. It will be rolled back after 90 seconds unless confirmed."),
                         primaryButton: .default(Text(enable ? "Enable" : "Disable")) { Task { await toggleNetwork(network, enable: enable) } },
                         secondaryButton: .cancel())
        }
        .sheet(item: $editing, onDismiss: { newPassword = "" }) { network in
            VStack(alignment: .leading, spacing: 16) {
                Text(editingPassword ? "Change Wi-Fi Password" : "Edit Network Name").font(.title2.bold())
                if editingPassword {
                    SecureField("New password", text: $newPassword).textFieldStyle(.roundedBorder)
                    Text("Use 8–63 printable ASCII characters. WPA2 also accepts a 64-digit hexadecimal key.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    TextField("SSID", text: $newSSID).textFieldStyle(.roundedBorder)
                }
                Text("Changing wireless settings may disconnect clients. The router will revert the change after 90 seconds unless you confirm it.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button("Cancel") { editing = nil; newPassword = "" }
                    Button("Apply") {
                        let password = editingPassword ? newPassword : nil
                        editing = nil
                        newPassword = ""
                        Task { await changeNetwork(network, password: password) }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(editingPassword ? !RPCClient.validWirelessPassword(newPassword, encryption: network.encryption) : (!(1...32).contains(newSSID.utf8.count) || newSSID.contains("\0") || newSSID == network.name))
                }
            }.padding(24).frame(width: 420)
        }
    }

    private func toggleNetwork(_ network: WirelessNetwork, enable: Bool) async {
        guard let section = network.section else { return }
        loading = true
        defer { loading = false }
        error = nil
        do {
            try await client.stageWirelessEnabled(token: token, section: section, enabled: enable)
            let limit = Date().addingTimeInterval(90)
            do {
                try await client.applyWithRollback(token: token, timeout: 90)
                deadline = limit
            } catch {
                self.error = "Could not verify whether the change was applied: \(error.localizedDescription). It may be staged or pending rollback. Check the router before trying again."
            }
        } catch { self.error = error.localizedDescription }
    }

    private func changeNetwork(_ network: WirelessNetwork, password: String?) async {
        guard let section = network.section else { return }
        loading = true
        defer { loading = false }
        error = nil
        notice = nil
        do {
            if let password {
                try await client.stageWirelessPassword(token: token, section: section, password: password)
            } else {
                try await client.stageWirelessSSID(token: token, section: section, ssid: newSSID)
            }
            let limit = Date().addingTimeInterval(90)
            do {
                try await client.applyWithRollback(token: token, timeout: 90)
                deadline = limit
            } catch {
                self.error = "Could not verify whether the change was applied: \(error.localizedDescription). It may still be staged, or it may have been applied with a rollback timer. Check the router before trying again."
            }
        } catch { self.error = error.localizedDescription }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let status = try await client.wirelessStatus(token: token)
            radios = status.radios
            configurationError = status.configurationError
            loaded = true
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
