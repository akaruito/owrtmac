import SwiftUI

struct InterfacesView: View {
    let client: RPCClient
    let token: String
    let interfaces: [NetworkInterface]
    let loading: Bool
    @Binding var deadline: Date?
    let onRefresh: () -> Void
    let onChangeInterface: (NetworkInterface) -> Void

    private enum Tab: String, CaseIterable {
        case interfaces = "Interfaces"
        case routes = "Routing"
        case neighbors = "ARP / Neighbors"
    }

    @State private var tab: Tab = .interfaces
    @State private var configs: [InterfaceConfig] = []
    @State private var routes: [RouteEntry] = []
    @State private var staticRoutes: [StaticRoute] = []
    @State private var neighbors: [NeighborEntry] = []
    @State private var busy = false
    @State private var error: String?
    @State private var editingConfig: InterfaceConfig?
    @State private var showingAddRoute = false
    @State private var removingRoute: StaticRoute?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Interfaces").font(.largeTitle.bold())
                    Text("Network interfaces, routing table, and discovered neighbors.").foregroundStyle(.secondary)
                }
                Spacer()
                if loading || busy { ProgressView().controlSize(.small) }
                if tab == .routes {
                    Button("Add Static Route…") { showingAddRoute = true }
                        .disabled(busy || deadline != nil || interfaces.isEmpty)
                }
                Button("Refresh") {
                    onRefresh()
                    Task { await loadTabData() }
                }.disabled(loading || busy)
            }

            Picker("Section", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()

            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }

            switch tab {
            case .interfaces:
                GroupBox("Interfaces") {
                    if interfaces.isEmpty {
                        Text("No interfaces found").foregroundStyle(.secondary)
                    } else {
                        ForEach(interfaces) { interface in
                            HStack {
                                Image(systemName: "circle.fill").font(.caption2).foregroundStyle(interface.isUp ? .green : .secondary)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(interface.name).font(.headline)
                                    Text([interface.protocolName, interface.device].compactMap { $0 }.joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(interface.addresses.joined(separator: ", ")).foregroundStyle(.secondary).textSelection(.enabled)
                                Text(interface.isUp ? "Up" : "Down").foregroundStyle(.secondary)
                                if let cfg = configs.first(where: { $0.id == interface.name }),
                                   ["static", "dhcp", "none"].contains(cfg.proto) {
                                    Button("Edit…") { editingConfig = cfg }
                                        .disabled(loading || busy || deadline != nil)
                                }
                                Button(interface.isUp ? "Stop" : "Start") { onChangeInterface(interface) }
                                    .disabled(loading || busy)
                            }.padding(.vertical, 4)
                        }
                    }
                }
            case .routes:
                GroupBox("Static IPv4 Routes (UCI)") {
                    if staticRoutes.isEmpty {
                        Text("No static routes configured.").foregroundStyle(.secondary)
                    } else {
                        ForEach(staticRoutes) { route in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(route.target)\(route.netmask.isEmpty ? "" : " / \(route.netmask)")").font(.headline)
                                    Text("Interface: \(route.interface)\(route.gateway.isEmpty ? "" : " · via \(route.gateway)")\(route.metric.isEmpty ? "" : " · metric \(route.metric)")")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Remove…", role: .destructive) { removingRoute = route }
                                    .disabled(busy || deadline != nil)
                            }.padding(.vertical, 3)
                        }
                    }
                }
                GroupBox("Active Kernel Routes") {
                    if routes.isEmpty {
                        Text("No active routes reported.").foregroundStyle(.secondary)
                    } else {
                        ForEach(routes) { route in
                            HStack {
                                Text(route.destination).font(.system(.body, design: .monospaced))
                                Spacer()
                                Text([route.gateway.map { "via \($0)" }, route.device, route.metric.map { "metric \($0)" }].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }.padding(.vertical, 2)
                        }
                    }
                }
            case .neighbors:
                GroupBox("ARP / NDP Neighbors") {
                    if neighbors.isEmpty {
                        Text("No neighbor entries reported.").foregroundStyle(.secondary)
                    } else {
                        ForEach(neighbors) { entry in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.ip).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                                    Text(entry.mac ?? "No MAC").font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                                }
                                Spacer()
                                Text(entry.device).foregroundStyle(.secondary)
                                Text(entry.state).font(.caption).foregroundStyle(.secondary)
                            }.padding(.vertical, 3)
                        }
                    }
                }
            }
        }
        .task(id: tab) { await loadTabData() }
        .onChange(of: deadline) { value in if value == nil { Task { await loadTabData() } } }
        .sheet(item: $editingConfig) { cfg in
            InterfaceConfigEditor(client: client, token: token, config: cfg, deadline: $deadline)
        }
        .sheet(isPresented: $showingAddRoute) {
            NewStaticRouteSheet(client: client, token: token, interfaces: interfaces.map(\.name), deadline: $deadline)
        }
        .alert(item: $removingRoute) { route in
            Alert(
                title: Text("Remove static route?"),
                message: Text("Removing route to \(route.target) may affect reachability. Confirm within 90 seconds or the router will roll it back."),
                primaryButton: .destructive(Text("Remove")) { Task { await removeRoute(route) } },
                secondaryButton: .cancel()
            )
        }
    }

    private func loadTabData() async {
        busy = true
        defer { busy = false }
        error = nil
        do {
            switch tab {
            case .interfaces:
                configs = try await client.interfaceConfigs(token: token)
            case .routes:
                async let r = client.routingTable(token: token)
                async let s = client.staticRoutes(token: token)
                routes = try await r
                staticRoutes = try await s
            case .neighbors:
                neighbors = try await client.arpNeighbors(token: token)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func removeRoute(_ route: StaticRoute) async {
        busy = true
        defer { busy = false }
        error = nil
        do {
            try await client.stageRemoveStaticRoute(token: token, route: route)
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

private struct InterfaceConfigEditor: View {
    let client: RPCClient
    let token: String
    let config: InterfaceConfig
    @Binding var deadline: Date?
    @Environment(\.dismiss) private var dismiss

    @State private var proto: String
    @State private var ipaddr: String
    @State private var netmask: String
    @State private var gateway: String
    @State private var dnsText: String
    @State private var mtu: String
    @State private var saving = false
    @State private var error: String?

    init(client: RPCClient, token: String, config: InterfaceConfig, deadline: Binding<Date?>) {
        self.client = client
        self.token = token
        self.config = config
        self._deadline = deadline
        _proto = State(initialValue: config.proto)
        _ipaddr = State(initialValue: config.ipaddr)
        _netmask = State(initialValue: config.netmask)
        _gateway = State(initialValue: config.gateway)
        _dnsText = State(initialValue: config.dns.joined(separator: ", "))
        _mtu = State(initialValue: config.mtu)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit Interface: \(config.id)").font(.title2.bold())
            Picker("Protocol", selection: $proto) {
                Text("Static address").tag("static")
                Text("DHCP client").tag("dhcp")
                Text("Unmanaged").tag("none")
            }
            if proto == "static" {
                TextField("IPv4 address", text: $ipaddr).textFieldStyle(.roundedBorder)
                TextField("Subnet mask (e.g. 255.255.255.0)", text: $netmask).textFieldStyle(.roundedBorder)
                TextField("Gateway (optional)", text: $gateway).textFieldStyle(.roundedBorder)
            }
            TextField("DNS servers (comma-separated, optional)", text: $dnsText).textFieldStyle(.roundedBorder)
            TextField("MTU (optional, e.g. 1500)", text: $mtu).textFieldStyle(.roundedBorder)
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
        }.padding(24).frame(width: 480)
    }

    private func save() async {
        saving = true
        defer { saving = false }
        error = nil
        let dns = dnsText.split(whereSeparator: { $0 == "," || $0.isWhitespace }).map(String.init).filter { !$0.isEmpty }
        do {
            try await client.stageInterfaceConfig(
                token: token, original: config, proto: proto,
                ipaddr: ipaddr.trimmingCharacters(in: .whitespacesAndNewlines),
                netmask: netmask.trimmingCharacters(in: .whitespacesAndNewlines),
                gateway: gateway.trimmingCharacters(in: .whitespacesAndNewlines),
                dns: dns,
                mtu: mtu.trimmingCharacters(in: .whitespacesAndNewlines)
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

private struct NewStaticRouteSheet: View {
    let client: RPCClient
    let token: String
    let interfaces: [String]
    @Binding var deadline: Date?
    @Environment(\.dismiss) private var dismiss

    @State private var interface = ""
    @State private var target = ""
    @State private var netmask = "255.255.255.0"
    @State private var gateway = ""
    @State private var metric = ""
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add Static IPv4 Route").font(.title2.bold())
            Picker("Interface", selection: $interface) {
                ForEach(interfaces, id: \.self) { Text($0).tag($0) }
            }
            TextField("Target network (e.g. 10.20.0.0)", text: $target).textFieldStyle(.roundedBorder)
            TextField("Subnet mask (e.g. 255.255.255.0)", text: $netmask).textFieldStyle(.roundedBorder)
            TextField("Gateway (optional)", text: $gateway).textFieldStyle(.roundedBorder)
            TextField("Metric (optional)", text: $metric).textFieldStyle(.roundedBorder)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                if saving { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.disabled(saving)
                Button("Apply") { Task { await save() } }
                    .keyboardShortcut(.defaultAction).disabled(saving || deadline != nil || interface.isEmpty || target.isEmpty)
            }
        }
        .padding(24).frame(width: 460)
        .onAppear { if interface.isEmpty { interface = interfaces.first ?? "" } }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        error = nil
        do {
            try await client.stageStaticRoute(
                token: token, interface: interface,
                target: target.trimmingCharacters(in: .whitespacesAndNewlines),
                netmask: netmask.trimmingCharacters(in: .whitespacesAndNewlines),
                gateway: gateway.trimmingCharacters(in: .whitespacesAndNewlines),
                metric: metric.trimmingCharacters(in: .whitespacesAndNewlines)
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
