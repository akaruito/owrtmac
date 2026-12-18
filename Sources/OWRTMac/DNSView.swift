import SwiftUI

struct DNSView: View {
    let client: RPCClient
    let token: String
    @Binding var deadline: Date?

    @State private var settings: DNSMasqSettings?
    @State private var domains: [DNSDomainEntry] = []
    @State private var serversText = ""
    @State private var localDomain = ""
    @State private var rebindProtection = true
    @State private var loading = false
    @State private var error: String?
    @State private var showingAddHost = false
    @State private var removingHost: DNSDomainEntry?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("DNS & Hostnames").font(.largeTitle.bold())
                    Text("Manage dnsmasq forwarding servers and local host entries.").foregroundStyle(.secondary)
                }
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await load() } }.disabled(loading)
            }

            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }

            if let settings {
                GroupBox("dnsmasq Settings") {
                    VStack(alignment: .leading, spacing: 12) {
                        TextField("Upstream DNS servers (comma-separated, e.g. 1.1.1.1, 9.9.9.9)", text: $serversText)
                            .textFieldStyle(.roundedBorder)
                        TextField("Local domain (e.g. /lan/)", text: $localDomain)
                            .textFieldStyle(.roundedBorder)
                        Toggle("DNS rebind protection", isOn: $rebindProtection)
                        HStack {
                            Spacer()
                            Button("Apply DNS Settings…") { Task { await saveSettings(settings) } }
                                .disabled(loading || deadline != nil || !hasSettingsChanges(settings))
                        }
                    }.padding(4)
                }
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Custom Hostnames").font(.headline)
                        Spacer()
                        Button("Add Hostname…") { showingAddHost = true }
                            .disabled(loading || deadline != nil)
                    }
                    if domains.isEmpty {
                        Text("No custom DNS host entries configured.").foregroundStyle(.secondary)
                    } else {
                        ForEach(domains) { entry in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.name).font(.headline).textSelection(.enabled)
                                    Text(entry.ip).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                                }
                                Spacer()
                                Button("Remove…", role: .destructive) { removingHost = entry }
                                    .disabled(loading || deadline != nil)
                            }.padding(.vertical, 3)
                        }
                    }
                }.padding(4)
            }
        }
        .task { await load() }
        .onChange(of: deadline) { value in if value == nil { Task { await load() } } }
        .sheet(isPresented: $showingAddHost) {
            NewDNSDomainSheet(client: client, token: token, deadline: $deadline)
        }
        .alert(item: $removingHost) { entry in
            Alert(
                title: Text("Remove hostname?"),
                message: Text("Remove \(entry.name) → \(entry.ip)? Changes roll back after 90 seconds unless confirmed."),
                primaryButton: .destructive(Text("Remove")) { Task { await removeDomain(entry) } },
                secondaryButton: .cancel()
            )
        }
    }

    private func parsedServers() -> [String] {
        serversText.split(whereSeparator: { $0 == "," || $0.isWhitespace }).map(String.init).filter { !$0.isEmpty }
    }

    private func hasSettingsChanges(_ current: DNSMasqSettings) -> Bool {
        parsedServers() != current.servers ||
        localDomain.trimmingCharacters(in: .whitespacesAndNewlines) != current.localDomain ||
        rebindProtection != current.rebindProtection
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let loaded = try await client.dnsSettings(token: token)
            settings = loaded.dnsmasq
            domains = loaded.domains
            serversText = loaded.dnsmasq.servers.joined(separator: ", ")
            localDomain = loaded.dnsmasq.localDomain
            rebindProtection = loaded.dnsmasq.rebindProtection
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func saveSettings(_ original: DNSMasqSettings) async {
        loading = true
        defer { loading = false }
        error = nil
        do {
            try await client.stageDNSMasqSettings(
                token: token, original: original, servers: parsedServers(),
                localDomain: localDomain.trimmingCharacters(in: .whitespacesAndNewlines),
                rebindProtection: rebindProtection
            )
            let limit = Date().addingTimeInterval(90)
            do {
                try await client.applyWithRollback(token: token, timeout: 90)
                deadline = limit
            } catch {
                self.error = "Could not verify whether the change was applied: \(error.localizedDescription)."
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func removeDomain(_ entry: DNSDomainEntry) async {
        loading = true
        defer { loading = false }
        error = nil
        do {
            try await client.stageRemoveDNSDomain(token: token, domain: entry)
            let limit = Date().addingTimeInterval(90)
            do {
                try await client.applyWithRollback(token: token, timeout: 90)
                deadline = limit
            } catch {
                self.error = "Could not verify whether the change was applied: \(error.localizedDescription)."
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct NewDNSDomainSheet: View {
    let client: RPCClient
    let token: String
    @Binding var deadline: Date?
    @Environment(\.dismiss) private var dismiss

    @State private var hostname = ""
    @State private var ip = ""
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add DNS Hostname").font(.title2.bold())
            TextField("Hostname (e.g. nas.lan)", text: $hostname).textFieldStyle(.roundedBorder)
            TextField("IPv4 or IPv6 address", text: $ip).textFieldStyle(.roundedBorder)
            Text("Changes roll back automatically after 90 seconds unless confirmed.")
                .font(.callout).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                if saving { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.disabled(saving)
                Button("Apply") { Task { await save() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(saving || deadline != nil || hostname.isEmpty || ip.isEmpty)
            }
        }.padding(24).frame(width: 440)
    }

    private func save() async {
        saving = true
        defer { saving = false }
        error = nil
        do {
            try await client.stageNewDNSDomain(
                token: token,
                name: hostname.trimmingCharacters(in: .whitespacesAndNewlines),
                ip: ip.trimmingCharacters(in: .whitespacesAndNewlines)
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
