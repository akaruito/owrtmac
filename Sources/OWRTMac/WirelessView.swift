import SwiftUI

struct WirelessView: View {
    let client: RPCClient
    let token: String
    @Binding var deadline: Date?

    @State private var radios: [WirelessRadio] = []
    @State private var radioConfigs: [WirelessRadioConfig] = []
    @State private var clients: [WirelessClient] = []
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?
    @State private var configurationError: String?
    @State private var editing: WirelessNetwork?
    @State private var newSSID = ""
    @State private var newPassword = ""
    @State private var editingPassword = false
    @State private var notice: String?
    @State private var activeAlert: WirelessAlert?
    @State private var editingRadio: WirelessRadioConfig?
    @State private var qrNetwork: WirelessNetwork?

    private enum WirelessAlert: Identifiable {
        case toggle(WirelessNetwork)
        case disconnect(WirelessClient)
        var id: String {
            switch self {
            case .toggle(let network): "toggle:\(network.id)"
            case .disconnect(let client): "disconnect:\(client.id)"
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Wireless").font(.largeTitle.bold())
                    Text("Radio, wireless network status, and connected clients.").foregroundStyle(.secondary)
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
                            if let config = radioConfigs.first(where: { $0.name == radio.name }) {
                                Button("Radio Settings…") { editingRadio = config }
                                    .disabled(loading || deadline != nil)
                            }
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
                                            Button(disabled ? "Enable…" : "Disable…") { activeAlert = .toggle(network) }
                                                .disabled(loading || deadline != nil)
                                        }
                                        if network.section != nil && configurationError == nil {
                                            Button("Wi-Fi QR…") { qrNetwork = network }
                                                .disabled(loading)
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

            Divider()
            HStack {
                Text("Connected Clients").font(.title2.bold())
                Spacer()
                Text("\(clients.count)").foregroundStyle(.secondary)
            }
            if clients.isEmpty {
                Text("No connected wireless clients reported.").foregroundStyle(.secondary)
            } else {
                ForEach(clients) { station in
                    GroupBox {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(station.hostname ?? station.mac).font(.headline).textSelection(.enabled)
                                Text([
                                    station.ipAddress,
                                    station.mac,
                                    station.interface
                                ].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 4) {
                                if let signal = station.signal {
                                    Text("\(signal) dBm").font(.subheadline)
                                }
                                if let tx = station.txRate, let rx = station.rxRate {
                                    Text("TX \(tx / 1000) / RX \(rx / 1000) Mbps")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Button("Disconnect…", role: .destructive) { activeAlert = .disconnect(station) }
                                .disabled(loading)
                        }.padding(4)
                    }
                }
            }
        }
        .task { await load() }
        .onChange(of: deadline) { value in
            if value == nil { Task { await load() } }
        }
        .alert(item: $activeAlert) { alert in
            switch alert {
            case .toggle(let network):
                let enable = network.disabled == true
                return Alert(title: Text(enable ? "Enable wireless network?" : "Disable wireless network?"),
                             message: Text("This change may disconnect wireless clients. It will be rolled back after 90 seconds unless confirmed."),
                             primaryButton: .default(Text(enable ? "Enable" : "Disable")) { Task { await toggleNetwork(network, enable: enable) } },
                             secondaryButton: .cancel())
            case .disconnect(let station):
                return Alert(title: Text("Disconnect client?"),
                             message: Text("Deauthenticate \(station.hostname ?? station.mac) from \(station.interface)?"),
                             primaryButton: .destructive(Text("Disconnect")) { Task { await disconnectClient(station) } },
                             secondaryButton: .cancel())
            }
        }
        .sheet(item: $editingRadio) { config in
            WirelessRadioEditor(client: client, token: token, config: config, deadline: $deadline)
        }
        .sheet(item: $qrNetwork) { network in
            WirelessQRSheet(client: client, token: token, network: network)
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

    private func disconnectClient(_ station: WirelessClient) async {
        loading = true
        defer { loading = false }
        do {
            try await client.disconnectWirelessClient(token: token, interface: station.interface, mac: station.mac)
            notice = "Disconnected \(station.mac)."
            await load()
        } catch {
            self.error = error.localizedDescription
        }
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
            radioConfigs = (try? await client.wirelessRadioConfigs(token: token)) ?? []
            let ifnames = status.radios.flatMap { $0.networks.compactMap(\.interface) }
            clients = (try? await client.wirelessClients(token: token, interfaces: ifnames)) ?? []
        } catch { self.error = error.localizedDescription }
    }
}

private struct WirelessRadioEditor: View {
    let client: RPCClient
    let token: String
    let config: WirelessRadioConfig
    @Binding var deadline: Date?
    @Environment(\.dismiss) private var dismiss

    @State private var channel: String
    @State private var htmode: String
    @State private var txpower: String
    @State private var country: String
    @State private var disabled: Bool
    @State private var saving = false
    @State private var error: String?

    init(client: RPCClient, token: String, config: WirelessRadioConfig, deadline: Binding<Date?>) {
        self.client = client
        self.token = token
        self.config = config
        self._deadline = deadline
        _channel = State(initialValue: config.channel)
        _htmode = State(initialValue: config.htmode)
        _txpower = State(initialValue: config.txpower)
        _country = State(initialValue: config.country)
        _disabled = State(initialValue: config.disabled)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Radio Settings: \(config.name)").font(.title2.bold())
            Toggle("Disable radio", isOn: $disabled)
            TextField("Channel (e.g. auto, 1, 36)", text: $channel).textFieldStyle(.roundedBorder)
            TextField("HT Mode (e.g. HT20, VHT80, HE80)", text: $htmode).textFieldStyle(.roundedBorder)
            TextField("TX Power in dBm (optional, 0–30)", text: $txpower).textFieldStyle(.roundedBorder)
            TextField("Country code (e.g. US, DE, RU)", text: $country).textFieldStyle(.roundedBorder)
            Text("Changes roll back automatically after 90 seconds unless confirmed.")
                .font(.callout).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                if saving { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.disabled(saving)
                Button("Apply") { Task { await save() } }
                    .keyboardShortcut(.defaultAction).disabled(saving || deadline != nil)
            }
        }.padding(24).frame(width: 460)
    }

    private func save() async {
        saving = true
        defer { saving = false }
        error = nil
        do {
            try await client.stageWirelessRadio(
                token: token, original: config,
                channel: channel.trimmingCharacters(in: .whitespacesAndNewlines),
                htmode: htmode.trimmingCharacters(in: .whitespacesAndNewlines),
                txpower: txpower.trimmingCharacters(in: .whitespacesAndNewlines),
                country: country.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
                disabled: disabled
            )
            let limit = Date().addingTimeInterval(90)
            do {
                try await client.applyWithRollback(token: token, timeout: 90)
                deadline = limit
                dismiss()
            } catch {
                self.error = "Could not verify whether the change was applied: \(error.localizedDescription)."
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct WirelessQRSheet: View {
    let client: RPCClient
    let token: String
    let network: WirelessNetwork
    @Environment(\.dismiss) private var dismiss

    @State private var password = ""
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        let ssid = network.name ?? ""
        let payload = QRCodeGenerator.wifiPayload(ssid: ssid, password: password, encryption: network.encryption)
        VStack(spacing: 16) {
            Text("Share Wi-Fi: \(ssid)").font(.title2.bold())
            if loading {
                ProgressView()
            } else if let image = QRCodeGenerator.image(from: payload, size: 220) {
                Image(nsImage: image)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 220, height: 220)
                    .background(Color.white)
                    .cornerRadius(8)
                Text("Scan this QR code with an iPhone or Android device to join.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let error { Text(error).foregroundStyle(.red).font(.caption) }
            HStack {
                Spacer()
                Button("Close") { dismiss() }
            }
        }
        .padding(24)
        .frame(width: 340)
        .task {
            defer { loading = false }
            guard let section = network.section else { return }
            do { password = try await client.wirelessNetworkKey(token: token, section: section) }
            catch { self.error = error.localizedDescription }
        }
    }
}
