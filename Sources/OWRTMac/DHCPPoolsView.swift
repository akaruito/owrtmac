import SwiftUI

struct DHCPPoolsView: View {
    let client: RPCClient
    let token: String
    @Binding var deadline: Date?
    @State private var pools: [UCISection] = []
    @State private var editing: UCISection?
    @State private var removing: UCISection?
    @State private var interfaces: [String] = []
    @State private var interfaceError: String?
    @State private var showingAdd = false
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("DHCP Servers").font(.largeTitle.bold())
                    Text("Configure DHCP pools for network interfaces.").foregroundStyle(.secondary)
                }
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await load() } }.disabled(loading)
                Button("Add Server…") { showingAdd = true }
                    .disabled(loading || !loaded || deadline != nil || interfaces.isEmpty)
            }
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if let interfaceError { Text("Could not load network interfaces: \(interfaceError)").foregroundStyle(.secondary).textSelection(.enabled) }
            if loaded && pools.isEmpty { Text("No DHCP pools configured.").foregroundStyle(.secondary) }
            ForEach(pools) { pool in
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label(pool.string("interface") ?? pool.id, systemImage: "network").font(.headline)
                            Spacer()
                            Text(pool.string("ignore") == "1" ? "Disabled" : "Enabled").foregroundStyle(.secondary)
                            Button("Edit…") { editing = pool }.disabled(loading || deadline != nil)
                            Button("Remove…", role: .destructive) { removing = pool }.disabled(loading || deadline != nil)
                        }
                        LabeledContent("Pool start", value: pool.string("start") ?? "Automatic")
                        LabeledContent("Pool size", value: pool.string("limit") ?? "Automatic")
                        LabeledContent("Lease time", value: pool.string("leasetime") ?? "Default")
                    }.padding(4)
                }
            }
        }
        .task { await load() }
        .onChange(of: deadline) { value in if value == nil { Task { await load() } } }
        .sheet(item: $editing) { pool in
            DHCPPoolEditor(client: client, token: token, pool: pool, deadline: $deadline)
        }
        .sheet(isPresented: $showingAdd) {
            NewDHCPPoolView(client: client, token: token, interfaces: interfaces, deadline: $deadline)
        }
        .alert(item: $removing) { pool in
            Alert(title: Text("Remove DHCP server?"),
                  message: Text("Removing the server for \(pool.string("interface") ?? pool.id) may affect clients on that network. Confirm within 90 seconds or the router will roll back the change."),
                  primaryButton: .destructive(Text("Remove")) { Task { await remove(pool) } },
                  secondaryButton: .cancel())
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            pools = try await client.uciSections(token: token, config: "dhcp").filter { $0.type == "dhcp" }
            loaded = true
            error = nil
        } catch { self.error = error.localizedDescription }
        do {
            interfaces = try await client.uciSections(token: token, config: "network").filter { $0.type == "interface" }.map(\.id)
            interfaceError = nil
        } catch { interfaces = []; interfaceError = error.localizedDescription }
    }

    private func remove(_ pool: UCISection) async {
        loading = true
        defer { loading = false }
        error = nil
        do {
            try await client.stageRemoveUCISection(token: token, config: "dhcp", section: pool)
            let limit = Date().addingTimeInterval(90)
            do {
                try await client.applyWithRollback(token: token, timeout: 90)
                deadline = limit
            } catch {
                self.error = "Could not verify whether the change was applied: \(error.localizedDescription). It may be staged or pending rollback. Check the router before trying again."
            }
        } catch { self.error = error.localizedDescription }
    }
}

private struct NewDHCPPoolView: View {
    let client: RPCClient
    let token: String
    let interfaces: [String]
    @Binding var deadline: Date?
    @Environment(\.dismiss) private var dismiss
    @State private var interface = ""
    @State private var loading = false
    @State private var confirm = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add DHCP Server").font(.title2.bold())
            Picker("Interface", selection: $interface) {
                Text("Select an interface").tag("")
                ForEach(interfaces, id: \.self) { name in Text(name).tag(name) }
            }
            Text("The server will be created disabled. Edit it to configure the pool and enable it. Confirm the change within 90 seconds or it will be rolled back.")
                .font(.callout).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                if loading { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.disabled(loading)
                Button("Add…") { confirm = true }.disabled(loading || interface.isEmpty || deadline != nil)
            }
        }.padding(24).frame(width: 460)
        .alert("Add DHCP server?", isPresented: $confirm) {
            Button("Cancel", role: .cancel) { }
            Button("Add") { Task { await add() } }
        } message: { Text("Create a disabled DHCP server for \(interface)?") }
    }

    private func add() async {
        loading = true
        defer { loading = false }
        error = nil
        do {
            try await client.stageNewDHCPPool(token: token, interface: interface)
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

private struct DHCPPoolEditor: View {
    let client: RPCClient
    let token: String
    let pool: UCISection
    @Binding var deadline: Date?
    @Environment(\.dismiss) private var dismiss
    @State private var enabled: Bool
    @State private var dynamic: Bool
    @State private var start: String
    @State private var limit: String
    @State private var leaseTime: String
    @State private var loading = false
    @State private var error: String?

    init(client: RPCClient, token: String, pool: UCISection, deadline: Binding<Date?>) {
        self.client = client; self.token = token; self.pool = pool; self._deadline = deadline
        _enabled = State(initialValue: pool.string("ignore") != "1")
        _dynamic = State(initialValue: pool.string("dynamicdhcp") != "0")
        _start = State(initialValue: pool.string("start") ?? "")
        _limit = State(initialValue: pool.string("limit") ?? "")
        _leaseTime = State(initialValue: pool.string("leasetime") ?? "")
    }

    private var changed: Bool {
        enabled != (pool.string("ignore") != "1") || dynamic != (pool.string("dynamicdhcp") != "0") ||
        start != (pool.string("start") ?? "") || limit != (pool.string("limit") ?? "") || leaseTime != (pool.string("leasetime") ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit DHCP Server").font(.title2.bold())
            Text(pool.string("interface") ?? pool.id).foregroundStyle(.secondary)
            Toggle("Enable DHCP on this interface", isOn: $enabled)
            Toggle("Allocate dynamic addresses", isOn: $dynamic)
            TextField("Pool start offset or IPv4 address", text: $start)
            TextField("Pool size", text: $limit)
            TextField("Lease time, e.g. 12h", text: $leaseTime)
            Text("Fields left empty use the router defaults. To remove an existing value, use Advanced Configuration. Changes roll back after 90 seconds unless confirmed.")
                .font(.callout).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                if loading { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.disabled(loading)
                Button("Apply") { Task { await apply() } }.keyboardShortcut(.defaultAction)
                    .disabled(loading || deadline != nil || !changed)
            }
        }.padding(24).frame(width: 480)
    }

    private func apply() async {
        loading = true
        defer { loading = false }
        error = nil
        do {
            try await client.stageDHCPPool(token: token, original: pool, enabled: enabled, dynamic: dynamic,
                                           start: start, limit: limit, leaseTime: leaseTime)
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
