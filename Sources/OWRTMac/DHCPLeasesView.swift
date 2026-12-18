import SwiftUI

struct DHCPLeasesView: View {
    let client: RPCClient
    let token: String
    @Binding var deadline: Date?
    @Environment(\.locale) private var locale

    @State private var leases: [DHCPLease] = []
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?
    @State private var query = ""
    @State private var staticLeases: [StaticLease] = []
    @State private var staticLoaded = false
    @State private var showStatic = false
    @State private var showNewLease = false
    @State private var editingLease: StaticLease?
    @State private var notice: String?
    @State private var activeAlert: LeaseAlert?
    @State private var wakeTargetMAC: String?

    private enum LeaseAlert: Identifiable {
        case removeStatic(StaticLease)
        case makeStatic(DHCPLease)

        var id: String {
            switch self {
            case .removeStatic(let lease): "remove:\(lease.id)"
            case .makeStatic(let lease): "make:\(lease.id)"
            }
        }
    }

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
                if showStatic {
                    Button("Add Static Lease…") { showNewLease = true }
                        .disabled(loading || !staticLoaded || deadline != nil)
                }
            }
            Picker("Lease type", selection: $showStatic) {
                Text("Active").tag(false)
                Text("Static").tag(true)
            }.pickerStyle(.segmented).labelsHidden().disabled(loading)
            TextField("Search by hostname, address or identifier", text: $query).textFieldStyle(.roundedBorder)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if let notice { Text(notice).foregroundStyle(.secondary) }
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
                            if let mac = lease.macs.first {
                                Button("Wake…") { wakeTargetMAC = mac }.disabled(loading)
                            }
                            if lease.macs.count == 1, lease.ip != nil {
                                Button("Edit…") { editingLease = lease }.disabled(loading || deadline != nil)
                            }
                            Button("Delete…", role: .destructive) { activeAlert = .removeStatic(lease) }.disabled(loading || deadline != nil)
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
                        if !lease.isIPv6, let mac = lease.identifier {
                            Button("Wake…") { wakeTargetMAC = mac }.disabled(loading)
                        }
                        if !lease.isIPv6, lease.identifier != nil, lease.addresses.count == 1, lease.expiry != .expired {
                            Button("Make Static…") { activeAlert = .makeStatic(lease) }.disabled(loading || deadline != nil)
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
        .sheet(isPresented: $showNewLease) {
            StaticLeaseEditor(client: client, token: token, deadline: $deadline, original: nil)
        }
        .sheet(item: $editingLease) { lease in
            StaticLeaseEditor(client: client, token: token, deadline: $deadline, original: lease)
        }
        .alert(item: $activeAlert) { alert in
            switch alert {
            case .removeStatic(let lease):
                return Alert(
                    title: Text("Delete static lease?"),
                    message: Text("The reservation for \(lease.ip ?? lease.hostname ?? lease.id) will be removed. Confirm within 90 seconds or the router will roll it back."),
                    primaryButton: .destructive(Text("Delete")) { Task { await removeStatic(lease) } },
                    secondaryButton: .cancel()
                )
            case .makeStatic(let lease):
                return Alert(
                    title: Text("Create static lease?"),
                    message: Text("Reserve \(lease.addresses.first ?? "") for \(lease.identifier ?? ""). Confirm the change within 90 seconds or the router will roll it back."),
                    primaryButton: .default(Text("Apply")) { Task { await makeStatic(lease) } },
                    secondaryButton: .cancel()
                )
            }
        }
        .background(
            Color.clear
                .alert("Wake on LAN", isPresented: Binding(get: { wakeTargetMAC != nil }, set: { if !$0 { wakeTargetMAC = nil } })) {
                    Button("Send from Router") {
                        if let mac = wakeTargetMAC { Task { await sendWakeFromRouter(mac) } }
                        wakeTargetMAC = nil
                    }
                    Button("Broadcast from Mac") {
                        if let mac = wakeTargetMAC { sendWakeFromMac(mac) }
                        wakeTargetMAC = nil
                    }
                    Button("Cancel", role: .cancel) { wakeTargetMAC = nil }
                } message: {
                    Text("Send a Wake-on-LAN magic packet to \(wakeTargetMAC ?? "")?")
                }
        )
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
            Duration.seconds(value).formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: .abbreviated).locale(locale))
        }
    }

    private func sendWakeFromRouter(_ mac: String) async {
        loading = true
        defer { loading = false }
        error = nil
        do {
            try await client.wakeOnLANViaRouter(token: token, mac: mac)
            notice = "Wake-on-LAN packet sent from router to \(mac)."
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func sendWakeFromMac(_ mac: String) {
        error = nil
        do {
            try WakeOnLAN.sendLocalBroadcast(mac: mac)
            notice = "Wake-on-LAN broadcast sent from this Mac to \(mac)."
        } catch {
            self.error = error.localizedDescription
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

private struct StaticLeaseEditor: View {
    let client: RPCClient
    let token: String
    @Binding var deadline: Date?
    let original: StaticLease?
    @Environment(\.dismiss) private var dismiss
    @State private var hostname = ""
    @State private var address = ""
    @State private var mac = ""
    @State private var saving = false
    @State private var error: String?
    @State private var confirm = false

    init(client: RPCClient, token: String, deadline: Binding<Date?>, original: StaticLease?) {
        self.client = client
        self.token = token
        self._deadline = deadline
        self.original = original
        self._hostname = State(initialValue: original?.hostname ?? "")
        self._address = State(initialValue: original?.ip ?? "")
        self._mac = State(initialValue: original?.macs.first ?? "")
    }

    private var unchanged: Bool {
        guard let original else { return false }
        return hostname.trimmingCharacters(in: .whitespacesAndNewlines) == (original.hostname ?? "") &&
            address.trimmingCharacters(in: .whitespacesAndNewlines) == original.ip &&
            mac.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(original.macs[0]) == .orderedSame
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(original == nil ? "Add Static Lease" : "Edit Static Lease").font(.title2.bold())
            Text("Reserve an IPv4 address for a device's MAC address.").foregroundStyle(.secondary)
            Form {
                TextField("Hostname (optional)", text: $hostname)
                TextField("IPv4 address", text: $address)
                TextField("MAC address", text: $mac)
            }.formStyle(.grouped)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                if saving { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.disabled(saving)
                Button("Apply…") { confirm = true }
                    .disabled(saving || unchanged || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || mac.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24).frame(width: 480)
        .alert(original == nil ? "Create static lease?" : "Change static lease?", isPresented: $confirm) {
            Button("Cancel", role: .cancel) { }
            Button("Apply") { Task { await save() } }
        } message: {
            Text("Confirm the change within 90 seconds or the router will roll it back.")
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        error = nil
        do {
            let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
            let mac = mac.trimmingCharacters(in: .whitespacesAndNewlines)
            let hostname = hostname.trimmingCharacters(in: .whitespacesAndNewlines)
            if let original {
                try await client.stageStaticLeaseEdit(token: token, original: original, address: address, mac: mac, hostname: hostname)
            } else {
                try await client.stageNewStaticLease(token: token, address: address, mac: mac, hostname: hostname)
            }
            let limit = Date().addingTimeInterval(90)
            do {
                try await client.applyWithRollback(token: token, timeout: 90)
                deadline = limit
                dismiss()
            } catch {
                self.error = "Could not verify whether the change was applied: \(error.localizedDescription). It may be staged or pending rollback. Check the router before trying again."
            }
        } catch { self.error = error.localizedDescription }
    }
}
