import SwiftUI

struct DHCPLeasesView: View {
    let client: RPCClient
    let token: String
    @Binding var deadline: Date?

    @State private var leases: [DHCPLease] = []
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?
    @State private var query = ""
    @State private var pendingLease: DHCPLease?
    @State private var pendingRemoval: StaticLease?
    @State private var staticLeases: [StaticLease] = []
    @State private var staticLoaded = false
    @State private var showStatic = false

    private var filtered: [DHCPLease] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return leases.filter { lease in
            text.isEmpty || ([lease.hostname, lease.identifier].compactMap { $0 } + lease.addresses)
                .contains { $0.localizedCaseInsensitiveContains(text) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("DHCP Leases").font(.largeTitle.bold())
                    Text("Addresses assigned by the router's DHCP servers.").foregroundStyle(.secondary)
                }
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await load() } }.disabled(loading)
            }
            Picker("Lease type", selection: $showStatic) {
                Text("Active").tag(false)
                Text("Static").tag(true)
            }.pickerStyle(.segmented).labelsHidden().disabled(loading)
            TextField("Search by hostname, address or identifier", text: $query).textFieldStyle(.roundedBorder)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if showStatic {
                let matches = staticLeases.filter { lease in
                    query.isEmpty || ([lease.hostname, lease.ip, lease.duid].compactMap { $0 } + lease.macs)
                        .contains { $0.localizedCaseInsensitiveContains(query) }
                }
                if staticLoaded && matches.isEmpty {
                    Text(staticLeases.isEmpty ? "No static leases found." : "No matching leases.")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(32)
                }
                ForEach(matches) { lease in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label(lease.hostname.flatMap { $0.isEmpty ? nil : $0 } ?? "Unnamed reservation", systemImage: "pin")
                                .font(.headline)
                            Spacer()
                            Button("Delete…", role: .destructive) { pendingRemoval = lease }.disabled(loading || deadline != nil)
                        }
                        LabeledContent("Address", value: lease.ip ?? "—")
                        LabeledContent("MAC addresses", value: lease.macs.isEmpty ? "—" : lease.macs.joined(separator: ", "))
                        if let duid = lease.duid { LabeledContent("DUID", value: duid) }
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                }
            } else {
            if loaded && filtered.isEmpty {
                Text(leases.isEmpty ? "No active leases found." : "No matching leases.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(32)
            }
            ForEach(filtered) { lease in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label(lease.hostname.flatMap { $0.isEmpty ? nil : $0 } ?? "Unknown host", systemImage: "desktopcomputer")
                            .font(.headline)
                        Spacer()
                        Text(lease.isIPv6 ? "IPv6" : "IPv4").font(.caption).foregroundStyle(.secondary)
                        if !lease.isIPv6, lease.identifier != nil, lease.addresses.count == 1, lease.expiry != .expired {
                            Button("Make Static…") { pendingLease = lease }.disabled(loading || deadline != nil)
                        }
                    }
                    LabeledContent("Address", value: lease.addresses.isEmpty ? "—" : lease.addresses.joined(separator: ", "))
                    LabeledContent(lease.isIPv6 ? "DUID" : "MAC address", value: lease.identifier ?? "—")
                    LabeledContent("Expires", value: expiryText(lease.expiry))
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            }
            }
        }
        .task { await load() }
        .onChange(of: showStatic) { _ in Task { await load() } }
        .onChange(of: deadline) { value in if value == nil { Task { await load() } } }
        .alert(item: $pendingRemoval) { lease in
            Alert(title: Text("Delete static lease?"),
                  message: Text("The reservation for \(lease.ip ?? lease.hostname ?? lease.id) will be removed. Confirm within 90 seconds or the router will roll it back."),
                  primaryButton: .destructive(Text("Delete")) { Task { await removeStatic(lease) } },
                  secondaryButton: .cancel())
        }
        .alert(item: $pendingLease) { lease in
            Alert(title: Text("Create static lease?"),
                  message: Text("Reserve \(lease.addresses.first ?? "") for \(lease.identifier ?? ""). Confirm the change within 90 seconds or the router will roll it back."),
                  primaryButton: .default(Text("Apply")) { Task { await makeStatic(lease) } },
                  secondaryButton: .cancel())
        }
    }

    private func makeStatic(_ lease: DHCPLease) async {
        guard let address = lease.addresses.first, let mac = lease.identifier else { return }
        loading = true
        defer { loading = false }
        error = nil
        do {
            try await client.stageStaticLease(token: token, address: address, mac: mac)
            let limit = Date().addingTimeInterval(90)
            do {
                try await client.applyWithRollback(token: token, timeout: 90)
                deadline = limit
            } catch {
                self.error = "Could not verify whether the change was applied: \(error.localizedDescription). It may still be staged or may have been applied with a rollback timer. Check the router before trying again."
            }
        } catch { self.error = error.localizedDescription }
    }

    private func removeStatic(_ lease: StaticLease) async {
        loading = true
        defer { loading = false }
        error = nil
        do {
            try await client.stageStaticLeaseRemoval(token: token, lease: lease)
            let limit = Date().addingTimeInterval(90)
            do {
                try await client.applyWithRollback(token: token, timeout: 90)
                deadline = limit
            } catch {
                self.error = "Could not verify whether the change was applied: \(error.localizedDescription). It may still be staged or may have been applied with a rollback timer. Check the router before trying again."
            }
        } catch { self.error = error.localizedDescription }
    }

    private func expiryText(_ expiry: DHCPLease.Expiry) -> String {
        switch expiry {
        case .unlimited: "Unlimited"
        case .expired: "Expired"
        case .unknown: "Unknown"
        case .seconds(let value):
            Duration.seconds(value).formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: .abbreviated))
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            if showStatic {
                staticLeases = try await client.staticLeases(token: token)
                staticLoaded = true
            } else {
                leases = try await client.dhcpLeases(token: token)
                loaded = true
            }
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
