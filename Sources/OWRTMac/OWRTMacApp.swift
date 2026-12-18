import SwiftUI
import AppKit

@main
struct OWRTMacApp: App {
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("appLanguage") private var language = "en"
    @ObservedObject private var registry = RouterRegistry.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.locale, Locale(identifier: language))
                .preferredColorScheme(appearance == "light" ? .light : appearance == "dark" ? .dark : nil)
                .onAppear {
                    if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
                       let icon = NSImage(contentsOf: url) {
                        NSApplication.shared.applicationIconImage = icon
                    }
                }
        }
        .windowResizability(.contentMinSize)

        WindowGroup("Router", for: UUID.self) { $deviceID in
            ContentView(initialDeviceID: deviceID)
                .environment(\.locale, Locale(identifier: language))
                .preferredColorScheme(appearance == "light" ? .light : appearance == "dark" ? .dark : nil)
        }
        .windowResizability(.contentMinSize)

        Settings { AppSettingsView().environment(\.locale, Locale(identifier: language)) }

        MenuBarExtra("OWRTMac", systemImage: "wifi.router") {
            MenuBarContentView(registry: registry)
                .environment(\.locale, Locale(identifier: language))
        }
    }
}

private struct MenuBarContentView: View {
    @ObservedObject var registry: RouterRegistry
    private let store = DeviceStore()
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if registry.activeConnections.isEmpty {
            Text("No active router connections")
        } else {
            ForEach(Array(registry.activeConnections.values).sorted(by: { $0.name < $1.name })) { item in
                let wanText = item.wanUp == true ? "WAN Up" : item.wanUp == false ? "WAN Down" : "Connected"
                Text("\(item.name) · \(wanText)")
                Text("\(item.hostname) · \(item.release)")
                    .font(.caption)
                Divider()
            }
        }
        let saved = (try? store.load()) ?? []
        if !saved.isEmpty {
            Menu("Open Router") {
                ForEach(saved) { device in
                    Button(device.name) {
                        NSApplication.shared.activate(ignoringOtherApps: true)
                        openWindow(value: device.id)
                    }
                }
            }
            Divider()
        }
        Button("Show OWRTMac") {
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
        Divider()
        Button("Quit OWRTMac") {
            NSApplication.shared.terminate(nil)
        }
    }
}

enum RouterSection: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case interfaces = "Interfaces"
    case leases = "DHCP Leases"
    case dhcpServers = "DHCP Servers"
    case dns = "DNS & Hostnames"
    case wireless = "Wireless"
    case diagnostics = "Diagnostics"
    case networkApps = "Network Apps"
    case firewall = "Firewall"
    case settings = "General Settings"
    case startup = "Startup"
    case ssh = "SSH Access"
    case scheduledTasks = "Scheduled Tasks"
    case terminal = "Terminal"
    case logs = "Logs"
    case processes = "Processes"
    case packages = "Software"
    case backup = "Backup & Snapshots"
    case reboot = "Reboot"
    case resources = "Live Resources"
    case traffic = "Live Traffic"
    case conntrack = "Active Connections"
    case services = "Applications"
    case vpn = "VPN Applications"
    case wireguard = "WireGuard"

    var id: Self { self }
    var configuration: String? {
        switch self {
        case .settings: "system"
        case .ssh: "dropbear"
        case .interfaces, .wireguard: "network"
        case .wireless: "wireless"
        case .firewall: "firewall"
        case .leases, .dhcpServers, .dns: "dhcp"
        default: nil
        }
    }
    var symbol: String {
        switch self {
        case .overview: "gauge.with.dots.needle.33percent"
        case .interfaces: "network"
        case .leases: "person.2"
        case .dhcpServers: "server.rack"
        case .dns: "globe"
        case .wireless: "wifi"
        case .diagnostics: "stethoscope"
        case .networkApps: "square.stack.3d.up"
        case .firewall: "shield.lefthalf.filled"
        case .settings: "gearshape"
        case .startup: "power"
        case .ssh: "terminal"
        case .scheduledTasks: "calendar.badge.clock"
        case .terminal: "terminal"
        case .logs: "doc.text"
        case .processes: "list.bullet.rectangle"
        case .packages: "shippingbox"
        case .backup: "externaldrive.badge.timemachine"
        case .reboot: "restart"
        case .resources: "chart.bar"
        case .traffic: "chart.xyaxis.line"
        case .conntrack: "arrow.left.arrow.right"
        case .services: "square.stack.3d.up"
        case .vpn: "lock.shield"
        case .wireguard: "network.badge.shield.half.filled"
        }
    }
}

private struct ToolbarGlassContainer: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: 8) { content }
        } else {
            content
        }
    }
}

private struct ToolbarSurface: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content.background(.regularMaterial, in: Capsule())
        }
    }
}

@available(macOS 14, *)
private struct SettingsToolbarButton: View {
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button { openSettings() } label: {
            Image(systemName: "gearshape")
                .frame(width: 38, height: 38)
                .contentShape(Circle())
                .modifier(ToolbarSurface())
        }
        .buttonStyle(.plain)
        .help("Settings")
        .accessibilityLabel("Settings")
    }
}

struct ContentView: View {
    let initialDeviceID: UUID?

    init(initialDeviceID: UUID? = nil) {
        self.initialDeviceID = initialDeviceID
    }

    private let store = DeviceStore()
    @Environment(\.openWindow) private var openWindow
    @State private var windowID = UUID()
    @State private var devices: [Device] = []
    @State private var section: RouterSection = .overview
    @State private var searchText = ""
    @AppStorage("deviceListView") private var listView = false
    @AppStorage("deviceSortDescending") private var sortDescending = false
    @AppStorage("blockHTTPConnections") private var blockHTTPConnections = false
    @AppStorage("notifyOnWANDown") private var notifyOnWANDown = false
    @AppStorage("notifyOnHighMemory") private var notifyOnHighMemory = false
    @AppStorage("notifyOnNewDevice") private var notifyOnNewDevice = false
    @State private var selectedID: UUID?
    @State private var name = ""
    @State private var confirmDelete = false
    @State private var confirmHTTP = false
    @State private var pendingInterface: NetworkInterface?
    @State private var showingEditor = false
    @State private var showingConfiguration = false
    @State private var showingQuickJump = false
    @State private var connectAfterSave = false
    @State private var address = "https://192.168.1.1"
    @State private var username = "root"
    @State private var password = ""
    @State private var sshUsername = ""
    @State private var sshPort = "22"
    @State private var client: RPCClient?
    @State private var token: String?
    @State private var overview: RouterOverview?
    @State private var error: String?
    @State private var loading = false
    @State private var pendingDeadline: Date?
    @State private var pendingUncertain = false
    @State private var hasStagedChanges = false
    @State private var pendingBusy = false
    @State private var pendingNotice: String?
    @State private var certificateWarning: CertificateWarning?
    @State private var certificateDecision: CheckedContinuation<CertificateDecision, Never>?
    @State private var keepAliveBusy = false
    @State private var recoveryBlocked = false
    @State private var lastWANUp: Bool?
    @State private var lastHighMemoryNotified = false
    @State private var knownDHCPMACs: Set<String> = []
    @StateObject private var sshSession = SSHSession()
    @StateObject private var discovery = RouterDiscovery()

    var body: some View {
        navigationContainer {
        VStack(alignment: .leading, spacing: 0) {
            if overview == nil || section.configuration != nil || loading {
            HStack {
                if overview == nil {
                    Text("Devices").font(.largeTitle.bold())
                }
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                if overview != nil {
                    Button { showingQuickJump = true } label: {
                        Label("Quick Jump", systemImage: "command")
                    }
                    .keyboardShortcut("k", modifiers: .command)
                }
                if overview != nil, section.configuration != nil {
                    Button("Advanced Configuration…") { showingConfiguration = true }
                        .disabled(loading || pendingDeadline != nil || pendingBusy)
                }
                if overview == nil {
                    Button {
                        newDevice()
                        showingEditor = true
                    } label: {
                        Image(systemName: "plus")
                            .frame(width: 38, height: 38)
                            .contentShape(Circle())
                            .modifier(ToolbarSurface())
                    }
                    .buttonStyle(.plain)
                    .help("Add device")
                    .accessibilityLabel("Add device")
                    .disabled(loading)

                    if #available(macOS 14, *) {
                        SettingsToolbarButton()
                    } else {
                        Button {
                            NSApp.sendAction(Selector(("showPreferencesWindow:")), to: nil, from: nil)
                        } label: {
                            Image(systemName: "gearshape")
                                .frame(width: 38, height: 38)
                                .contentShape(Circle())
                                .modifier(ToolbarSurface())
                        }
                        .buttonStyle(.plain)
                        .help("Settings")
                        .accessibilityLabel("Settings")
                    }

                    HStack(spacing: 0) {
                        viewModeButton("square.grid.2x2", label: "Grid view", isSelected: !listView) { listView = false }
                        viewModeButton("list.bullet", label: "List view", isSelected: listView) { listView = true }
                    }
                    .padding(3)
                    .modifier(ToolbarSurface())

                    Button { sortDescending.toggle() } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .frame(width: 42, height: 38)
                    }
                    .buttonStyle(.plain)
                    .modifier(ToolbarSurface())
                    .help(sortDescending ? "Sort by name, descending" : "Sort by name, ascending")
                    .accessibilityLabel("Change sort order")

                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Search", text: $searchText).textFieldStyle(.plain)
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                                .buttonStyle(.plain).accessibilityLabel("Clear search")
                        }
                    }
                    .padding(.horizontal, 14).frame(width: 180, height: 38)
                    .modifier(ToolbarSurface())
                }
            }
            .modifier(ToolbarGlassContainer())
            .padding(24)
            }

            let hasTopBar = overview == nil || section.configuration != nil || loading
            if pendingDeadline != nil || hasStagedChanges || pendingNotice != nil || error != nil {
                VStack(alignment: .leading, spacing: 10) {
                    if let deadline = pendingDeadline {
                        GroupBox {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                let remaining = max(0, Int(ceil(deadline.timeIntervalSince(context.date))))
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(pendingUncertain
                                             ? "Unverified configuration change (\(remaining)s)"
                                             : "Confirm configuration changes (\(remaining)s)")
                                            .font(.headline)
                                        Text(pendingUncertain
                                             ? "The apply response was interrupted. Keep or revert changes before the router rolls back at \(deadline.formatted(date: .omitted, time: .standard))."
                                             : "Changes will be rolled back unless confirmed before \(deadline.formatted(date: .omitted, time: .standard)).")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if pendingUncertain {
                                        Button("Dismiss") { dismissUncertainPending() }
                                    }
                                    Button("Revert") { Task { await finishPendingChange(keep: false) } }
                                    Button("Keep Changes") { Task { await finishPendingChange(keep: true) } }
                                }.disabled(pendingBusy)
                            }
                        }
                    } else if hasStagedChanges {
                        GroupBox {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Uncommitted staged configuration changes").font(.headline)
                                    Text("Staged UCI changes were found on the router from a previous operation.")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Revert Staged") { Task { await revertStaged() } }
                                Button("Apply (90s Rollback)") { Task { await applyStaged() } }
                            }.disabled(pendingBusy)
                        }
                    }
                    if let pendingNotice {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text(LocalizedStringKey(pendingNotice))
                                .font(.callout)
                            Spacer()
                            Button {
                                self.pendingNotice = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Dismiss")
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                        )
                    }
                    if let error {
                        Text(error).foregroundStyle(.red).textSelection(.enabled)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, hasTopBar ? 0 : 16)
                .padding(.bottom, 12)
            }

            if let overview {
                if section == .terminal {
                    SSHTerminalView(
                        session: sshSession,
                        routerAddress: address,
                        defaultUsername: sshUsername.isEmpty ? username : sshUsername,
                        defaultPort: sshPort.isEmpty ? "22" : sshPort,
                        onSaveSettings: { user, port in saveSSHSettings(username: user, port: port) }
                    )
                    .padding(24)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            if section == .settings, let client, let token {
                                SystemSettingsView(
                                    client: client, token: token, username: username,
                                    rollbackDeadline: $pendingDeadline,
                                    onPasswordChanged: { updatedPassword in updateStoredPassword(updatedPassword) }
                                )
                            } else if section == .startup, let client, let token {
                                StartupView(client: client, token: token)
                            } else if section == .ssh, let client, let token {
                                SSHView(client: client, token: token, interfaces: overview.interfaces.map(\.name), deadline: $pendingDeadline)
                            } else if section == .scheduledTasks, let client, let token {
                                ScheduledTasksView(client: client, token: token)
                            } else if section == .traffic, let client, let token {
                                TrafficView(client: client, token: token)
                            } else if section == .resources, let client, let token {
                                ResourcesView(client: client, token: token)
                            } else if section == .conntrack, let client, let token {
                                ConntrackView(client: client, token: token)
                            } else if section == .backup, let client, let token {
                                BackupAndSnapshotsView(client: client, token: token, deviceID: selectedID, deviceName: name, hostname: overview.hostname)
                            } else if section == .reboot, let client, let token {
                                RebootView(client: client, token: token, hasPendingChange: pendingDeadline != nil)
                            } else if section == .firewall, let client, let token {
                                FirewallView(client: client, token: token, deadline: $pendingDeadline)
                            } else if section == .diagnostics, let client, let token {
                                DiagnosticsView(client: client, token: token)
                            } else if section == .wireless, let client, let token {
                                WirelessView(client: client, token: token, deadline: $pendingDeadline)
                            } else if section == .dns, let client, let token {
                                DNSView(client: client, token: token, deadline: $pendingDeadline)
                            } else if section == .interfaces, let client, let token {
                                InterfacesView(
                                    client: client, token: token, interfaces: overview.interfaces,
                                    loading: loading, deadline: $pendingDeadline,
                                    onRefresh: { Task { await refresh() } },
                                    onChangeInterface: { pendingInterface = $0 }
                                )
                            } else if section == .packages, let client, let token {
                                PackagesView(client: client, token: token, hasPendingChange: pendingDeadline != nil)
                            } else if section == .processes, let client, let token {
                                ProcessesView(client: client, token: token)
                            } else if section == .logs, let client, let token {
                                LogsView(client: client, token: token)
                            } else if section == .leases, let client, let token {
                                DHCPLeasesView(client: client, token: token, deadline: $pendingDeadline)
                            } else if section == .dhcpServers, let client, let token {
                                DHCPPoolsView(client: client, token: token, deadline: $pendingDeadline)
                            } else if section == .wireguard, let client, let token {
                                WireGuardView(client: client, token: token,
                                              interfaces: overview.interfaces.filter { $0.protocolName == "wireguard" },
                                              loading: loading,
                                              deadline: $pendingDeadline,
                                              refresh: { Task { await refresh() } },
                                              change: { pendingInterface = $0 })
                            } else if (section == .services || section == .vpn || section == .networkApps), let client, let token {
                                ApplicationsView(client: client, token: token, username: username, password: password, deadline: $pendingDeadline,
                                                 category: section == .services ? .services : section == .vpn ? .vpn : .network)
                                    .id(section)
                            } else {
                                OverviewView(
                                    overview: overview,
                                    address: address,
                                    loading: loading,
                                    section: $section,
                                    onRefresh: { Task { await refresh() } }
                                )
                            }
                        }.padding(24)
                    }
                }
            } else if devices.isEmpty {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "wifi.router").font(.system(size: 40)).foregroundStyle(.secondary)
                    Text("No devices yet").font(.title2)
                    Text("Add a router to get started.").foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity)
                Spacer()
            } else if filteredDevices.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.title).foregroundStyle(.secondary)
                    Text("No matching devices").font(.headline)
                    Text("Try a different search.").foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView {
                    if listView {
                        LazyVStack(spacing: 8) {
                            ForEach(filteredDevices) { device in deviceButton(device, compact: true) }
                        }.padding(24)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210, maximum: 300), spacing: 16)], alignment: .leading, spacing: 16) {
                            ForEach(filteredDevices) { device in deviceButton(device, compact: false) }
                        }.padding(24)
                    }
                }
            }
        }
        }
        .frame(minWidth: 650, minHeight: 450)
        .background(shortcutOverlay)
        .sheet(isPresented: $showingQuickJump) {
            QuickJumpSheet(selected: $section)
        }
        .sheet(isPresented: $showingConfiguration) {
            if let client, let token, let configuration = section.configuration {
                UCIConfigurationView(client: client, token: token, title: section.rawValue,
                                     configuration: configuration, deadline: $pendingDeadline)
            }
        }
        .sheet(isPresented: $showingEditor, onDismiss: {
            discovery.stopScan()
            if connectAfterSave { connectAfterSave = false; requestConnection() }
        }) {
            VStack(alignment: .leading, spacing: 14) {
                Text(selectedID == nil ? "Add Device" : "Edit Device").font(.title2.bold())
                TextField("Device name", text: $name)
                TextField("Router address", text: $address)
                TextField("Username", text: $username)
                SecureField("Password", text: $password)
                DisclosureGroup("SSH Options (optional)") {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("SSH username (defaults to router username)", text: $sshUsername)
                        TextField("SSH port (default 22)", text: $sshPort)
                    }.padding(.top, 4)
                }
                if selectedID == nil {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Discover Local Routers").font(.caption.bold()).foregroundStyle(.secondary)
                            Spacer()
                            if discovery.scanning { ProgressView().controlSize(.mini) }
                            Button(discovery.scanning ? "Scanning…" : "Scan") { discovery.startScan() }
                                .disabled(discovery.scanning)
                        }
                        if !discovery.routers.isEmpty {
                            ForEach(discovery.routers) { candidate in
                                Button {
                                    address = candidate.address
                                    if name.isEmpty { name = candidate.name }
                                } label: {
                                    HStack {
                                        Text(candidate.name).font(.caption)
                                        Spacer()
                                        Text(candidate.address).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .buttonStyle(.link)
                            }
                        }
                    }
                }
                Text("Verify untrusted HTTPS certificates before connecting. HTTP sends your password without encryption.")
                    .font(.caption).foregroundStyle(.secondary)
                if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
                HStack {
                    Spacer()
                    Button("Cancel") { showingEditor = false }
                    Button("Save") { saveDevice() }
                        .disabled(!canSave)
                    Button("Save & Connect") { saveDevice(connect: true) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!canSave)
                }
            }.padding(24).frame(width: 440)
        }
        .task(id: pendingDeadline) {
            guard let deadline = pendingDeadline else { return }
            let delay = max(0, deadline.timeIntervalSinceNow) + 2
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, pendingDeadline == deadline else { return }
            if let key = client?.baseURL.absoluteString {
                PendingChangeStore.shared.clear(routerKey: key)
            }
            pendingDeadline = nil
            pendingUncertain = false
            pendingNotice = "The confirmation period has ended. Refresh to check the router's current state."
        }
        .task(id: pendingNotice) {
            guard let notice = pendingNotice else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled, pendingNotice == notice else { return }
            pendingNotice = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: PendingChangeStore.didChangeNotification)) { _ in
            syncPendingFromStore()
        }
        .onAppear {
            do { devices = try store.load() }
            catch { self.error = "Could not load saved devices: \(error.localizedDescription)" }
            if let initialDeviceID, overview == nil {
                selectDevice(initialDeviceID)
                if error == nil, !password.isEmpty { requestConnection() }
            }
        }
        .onDisappear {
            sshSession.reset()
            RouterRegistry.shared.update(windowID: windowID, deviceName: name, address: address, overview: nil)
        }
        .onChange(of: overview?.hostname) { _ in
            RouterRegistry.shared.update(windowID: windowID, deviceName: name, address: address, overview: overview)
        }
        .task(id: token) {
            while !Task.isCancelled, token != nil {
                await keepSessionAlive()
                do { try await Task.sleep(nanoseconds: 30_000_000_000) }
                catch { return }
            }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
            Task { await keepSessionAlive() }
        }
        .alert("Untrusted certificate", isPresented: Binding(
            get: { certificateWarning != nil },
            set: { if !$0 { resolveCertificate(.reject) } }
        ), presenting: certificateWarning) { _ in
            Button("Cancel", role: .cancel) { resolveCertificate(.reject) }
            Button("Trust for This Connection") { resolveCertificate(.connection) }
            Button("Always Trust This Certificate") { resolveCertificate(.always) }
        } message: { warning in
            Text("The certificate for \(warning.host):\(warning.port) could not be verified. Only continue if you have verified this fingerprint through a trusted channel. Always Trust remembers this exact certificate for this host and port.\n\nSubject: \(warning.subject)\nSHA-256: \(warning.fingerprint)\n\nYour credentials could be exposed to an impersonator.")
        }
        .alert("Unencrypted connection", isPresented: $confirmHTTP) {
            Button("Cancel", role: .cancel) { }
            Button("Connect over HTTP") { Task { await connect() } }
        } message: {
            Text("HTTP does not encrypt your connection. Your username, password, and router data can be read or changed by others on the network. Continue only if you accept this risk.")
        }
        .alert(item: $pendingInterface) { interface in
            let action = interface.isUp ? "Stop" : "Start"
            return Alert(
                title: Text("\(action) \(interface.name)?"),
                message: Text("Changing an interface can interrupt network access to the router. The change takes effect immediately."),
                primaryButton: .default(Text(action)) { Task { await changeInterface(interface) } },
                secondaryButton: .cancel()
            )
        }
        .alert("Delete device?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { deleteDevice() }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("The saved device and its password will be removed. Saved certificate trust is also removed unless another saved device uses the same HTTPS host and port.")
        }
    }

    @ViewBuilder
    private var shortcutOverlay: some View {
        if overview != nil {
            HStack {
                Button("") { showingQuickJump = true }.keyboardShortcut("k", modifiers: .command)
                Button("") { Task { await refresh() } }.keyboardShortcut("r", modifiers: .command)
            }
            .frame(width: 0, height: 0)
            .opacity(0)
        }
    }

    @ViewBuilder
    private func navigationContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if let overview {
            NavigationSplitView {
                List(selection: $section) {
                    Section(overview.hostname) {
                        Label(LocalizedStringKey(RouterSection.overview.rawValue), systemImage: RouterSection.overview.symbol).tag(RouterSection.overview)
                    }
                    Section("System") {
                        Label(LocalizedStringKey(RouterSection.settings.rawValue), systemImage: RouterSection.settings.symbol).tag(RouterSection.settings)
                        Label(LocalizedStringKey(RouterSection.startup.rawValue), systemImage: RouterSection.startup.symbol).tag(RouterSection.startup)
                        Label(LocalizedStringKey(RouterSection.ssh.rawValue), systemImage: RouterSection.ssh.symbol).tag(RouterSection.ssh)
                        Label(LocalizedStringKey(RouterSection.terminal.rawValue), systemImage: RouterSection.terminal.symbol).tag(RouterSection.terminal)
                        Label(LocalizedStringKey(RouterSection.scheduledTasks.rawValue), systemImage: RouterSection.scheduledTasks.symbol).tag(RouterSection.scheduledTasks)
                        Label(LocalizedStringKey(RouterSection.logs.rawValue), systemImage: RouterSection.logs.symbol).tag(RouterSection.logs)
                        Label(LocalizedStringKey(RouterSection.processes.rawValue), systemImage: RouterSection.processes.symbol).tag(RouterSection.processes)
                        Label(LocalizedStringKey(RouterSection.packages.rawValue), systemImage: RouterSection.packages.symbol).tag(RouterSection.packages)
                        Label(LocalizedStringKey(RouterSection.backup.rawValue), systemImage: RouterSection.backup.symbol).tag(RouterSection.backup)
                        Label(LocalizedStringKey(RouterSection.reboot.rawValue), systemImage: RouterSection.reboot.symbol).tag(RouterSection.reboot)
                    }
                    Section("Services") {
                        Label(LocalizedStringKey(RouterSection.services.rawValue), systemImage: RouterSection.services.symbol).tag(RouterSection.services)
                    }
                    Section("Network") {
                        Label(LocalizedStringKey(RouterSection.interfaces.rawValue), systemImage: RouterSection.interfaces.symbol).tag(RouterSection.interfaces)
                        Label(LocalizedStringKey(RouterSection.wireless.rawValue), systemImage: RouterSection.wireless.symbol).tag(RouterSection.wireless)
                        Label(LocalizedStringKey(RouterSection.diagnostics.rawValue), systemImage: RouterSection.diagnostics.symbol).tag(RouterSection.diagnostics)
                        Label(LocalizedStringKey(RouterSection.firewall.rawValue), systemImage: RouterSection.firewall.symbol).tag(RouterSection.firewall)
                        Label(LocalizedStringKey(RouterSection.networkApps.rawValue), systemImage: RouterSection.networkApps.symbol).tag(RouterSection.networkApps)
                        Label(LocalizedStringKey(RouterSection.leases.rawValue), systemImage: RouterSection.leases.symbol).tag(RouterSection.leases)
                        Label(LocalizedStringKey(RouterSection.dhcpServers.rawValue), systemImage: RouterSection.dhcpServers.symbol).tag(RouterSection.dhcpServers)
                        Label(LocalizedStringKey(RouterSection.dns.rawValue), systemImage: RouterSection.dns.symbol).tag(RouterSection.dns)
                    }
                    Section("VPN") {
                        Label(LocalizedStringKey(RouterSection.wireguard.rawValue), systemImage: RouterSection.wireguard.symbol).tag(RouterSection.wireguard)
                        Label(LocalizedStringKey(RouterSection.vpn.rawValue), systemImage: RouterSection.vpn.symbol).tag(RouterSection.vpn)
                    }
                    Section("Statistics") {
                        Label(LocalizedStringKey(RouterSection.resources.rawValue), systemImage: RouterSection.resources.symbol).tag(RouterSection.resources)
                        Label(LocalizedStringKey(RouterSection.traffic.rawValue), systemImage: RouterSection.traffic.symbol).tag(RouterSection.traffic)
                        Label(LocalizedStringKey(RouterSection.conntrack.rawValue), systemImage: RouterSection.conntrack.symbol).tag(RouterSection.conntrack)
                    }
                }
                .listStyle(.sidebar)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 0) {
                        Divider()
                        Button {
                            sshSession.reset()
                            self.overview = nil
                            client = nil
                            token = nil
                            RouterRegistry.shared.update(windowID: windowID, deviceName: name, address: address, overview: nil)
                        } label: {
                            Label("Disconnect", systemImage: "rectangle.portrait.and.arrow.right")
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .disabled(loading || pendingDeadline != nil || pendingBusy)
                        .padding(12)
                    }
                    .background(.regularMaterial)
                }
                .navigationSplitViewColumnWidth(min: 160, ideal: 200)
            } detail: {
                content()
            }
        } else {
            content()
        }
    }

    private var filteredDevices: [Device] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return devices.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.address.localizedCaseInsensitiveContains(query) }
            .sorted { left, right in
                let comparison = left.name.localizedStandardCompare(right.name)
                if comparison == .orderedSame { return left.id.uuidString < right.id.uuidString }
                return sortDescending ? comparison == .orderedDescending : comparison == .orderedAscending
            }
    }

    private func viewModeButton(_ symbol: String, label: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 38, height: 32)
                .background(isSelected ? Color.primary.opacity(0.12) : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func deviceButton(_ device: Device, compact: Bool) -> some View {
        Button {
            selectDevice(device.id)
            if error == nil {
                if password.isEmpty { error = "No saved password. Edit this device to add one." }
                else { requestConnection() }
            }
        } label: {
            Group {
                if compact {
                    HStack(spacing: 16) {
                        Image(systemName: "wifi.router").font(.title2).foregroundStyle(.tint)
                        Text(device.name).font(.headline).lineLimit(1)
                        Spacer()
                        Text(device.address).foregroundStyle(.secondary).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Image(systemName: "wifi.router").font(.title2).foregroundStyle(.tint)
                        Text(device.name).font(.headline).lineLimit(1)
                        Text(device.address).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }.frame(maxWidth: .infinity, minHeight: 100, alignment: .leading)
                }
            }
            .padding(18)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(loading)
        .contextMenu {
            Button("Open in New Window") { openWindow(value: device.id) }
            Divider()
            Button("Edit") { selectDevice(device.id); showingEditor = true }
            Button("Delete", role: .destructive) { selectedID = device.id; confirmDelete = true }
        }
    }

    private func selectDevice(_ id: UUID?) {
        sshSession.reset()
        client = nil
        token = nil
        overview = nil
        error = nil
        RouterRegistry.shared.update(windowID: windowID, deviceName: name, address: address, overview: nil)
        guard let id else { newDevice(); return }
        guard let device = devices.first(where: { $0.id == id }) else { return }
        selectedID = id
        name = device.name
        address = device.address
        username = device.username
        sshUsername = device.sshUsername ?? ""
        sshPort = device.sshPort ?? "22"
        password = ""
        do { password = try store.password(for: id) ?? "" }
        catch { self.error = "Could not read password: \(error.localizedDescription)" }
    }

    private func newDevice() {
        sshSession.reset()
        selectedID = nil
        name = ""
        address = "https://192.168.1.1"
        username = "root"
        sshUsername = ""
        sshPort = "22"
        password = ""
        client = nil
        token = nil
        overview = nil
        error = nil
        RouterRegistry.shared.update(windowID: windowID, deviceName: "", address: "", overview: nil)
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !username.isEmpty && !password.isEmpty
    }

    private func saveDevice(connect: Bool = false) {
        do {
            _ = try RPCClient(address: address)
            let trimmedSSHUser = sshUsername.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedSSHPort = sshPort.trimmingCharacters(in: .whitespacesAndNewlines)
            let device = Device(
                id: selectedID ?? UUID(),
                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                address: address.trimmingCharacters(in: .whitespacesAndNewlines),
                username: username,
                sshUsername: trimmedSSHUser.isEmpty ? nil : trimmedSSHUser,
                sshPort: (trimmedSSHPort.isEmpty || trimmedSSHPort == "22") ? nil : trimmedSSHPort
            )
            try store.savePassword(password, for: device.id)
            var updated = devices
            if let index = updated.firstIndex(where: { $0.id == device.id }) {
                updated[index] = device
            } else {
                updated.append(device)
            }
            try store.save(updated)
            devices = updated
            selectedID = device.id
            error = nil
            connectAfterSave = connect
            showingEditor = false
        } catch { self.error = "Could not save device: \(error.localizedDescription)" }
    }

    private func saveSSHSettings(username newSSHUser: String, port newSSHPort: String) {
        guard let selectedID, let idx = devices.firstIndex(where: { $0.id == selectedID }) else { return }
        var updated = devices
        updated[idx].sshUsername = (newSSHUser.isEmpty || newSSHUser == updated[idx].username) ? nil : newSSHUser
        updated[idx].sshPort = (newSSHPort.isEmpty || newSSHPort == "22") ? nil : newSSHPort
        sshUsername = updated[idx].sshUsername ?? ""
        sshPort = updated[idx].sshPort ?? "22"
        if (try? store.save(updated)) != nil {
            devices = updated
        }
    }

    private func updateStoredPassword(_ updatedPassword: String) {
        password = updatedPassword
        if let selectedID {
            try? store.savePassword(updatedPassword, for: selectedID)
        }
    }

    private func deleteDevice() {
        guard let id = selectedID, let device = devices.first(where: { $0.id == id }) else { return }
        do {
            try store.deletePassword(for: id)
            let updated = devices.filter { $0.id != id }
            try store.save(updated)
            CertificateTrustStore().removeTrustIfUnshared(address: device.address, remaining: updated)
            devices = updated
            newDevice()
        } catch { self.error = "Could not delete device: \(error.localizedDescription)" }
    }

    private func resolveCertificate(_ approved: CertificateDecision) {
        let decision = certificateDecision
        certificateDecision = nil
        certificateWarning = nil
        decision?.resume(returning: approved)
    }

    private func requestConnection() {
        guard let components = URLComponents(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = components.scheme?.lowercased() else {
            error = RPCError.invalidAddress.localizedDescription
            return
        }
        if scheme == "http" {
            if blockHTTPConnections {
                error = "HTTP connections are blocked in Settings. Use HTTPS or change the Security setting."
            } else {
                confirmHTTP = true
            }
        } else {
            Task { await connect() }
        }
    }

    private func connect() async {
        if blockHTTPConnections,
           URLComponents(string: address.trimmingCharacters(in: .whitespacesAndNewlines))?.scheme?.lowercased() == "http" {
            error = "HTTP connections are blocked in Settings. Use HTTPS or change the Security setting."
            return
        }
        loading = true
        defer { loading = false }
        error = nil
        client = nil
        token = nil
        overview = nil
        recoveryBlocked = false
        lastWANUp = nil
        lastHighMemoryNotified = false
        knownDHCPMACs = []
        do {
            let delegate = CertificateTrustDelegate { warning in
                await withCheckedContinuation { continuation in
                    certificateDecision = continuation
                    certificateWarning = warning
                }
            }
            let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
            let newClient = try RPCClient(address: address, session: session)
            let newToken = try await newClient.login(username: username, password: password)
            let newOverview = try await newClient.overview(token: newToken)
            client = newClient
            token = newToken
            section = .overview
            overview = newOverview
            RouterRegistry.shared.update(windowID: windowID, deviceName: name, address: address, overview: newOverview)
            if let record = PendingChangeStore.shared.activeRecord(for: newClient.baseURL.absoluteString) {
                pendingDeadline = record.deadline
                pendingUncertain = record.uncertain
                hasStagedChanges = false
            } else {
                pendingDeadline = nil
                pendingUncertain = false
                let staged = (try? await newClient.stagedChanges(token: newToken)) ?? [:]
                hasStagedChanges = !staged.isEmpty
            }
            if let leases = try? await newClient.dhcpLeases(token: newToken) {
                knownDHCPMACs = Set(leases.compactMap { $0.identifier?.uppercased() })
            }
        } catch { self.error = error.localizedDescription }
    }

    private func syncPendingFromStore() {
        guard let key = client?.baseURL.absoluteString else { return }
        if let record = PendingChangeStore.shared.activeRecord(for: key) {
            pendingDeadline = record.deadline
            pendingUncertain = record.uncertain
            hasStagedChanges = false
        }
    }

    private func dismissUncertainPending() {
        if let key = client?.baseURL.absoluteString {
            PendingChangeStore.shared.clear(routerKey: key)
        }
        pendingDeadline = nil
        pendingUncertain = false
    }

    private func revertStaged() async {
        guard let client, let token else { return }
        pendingBusy = true
        defer { pendingBusy = false }
        error = nil
        do {
            try await client.revertStagedChanges(token: token)
            hasStagedChanges = false
            pendingNotice = "Staged configuration changes reverted."
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func applyStaged() async {
        guard let client, let token else { return }
        pendingBusy = true
        defer { pendingBusy = false }
        error = nil
        let limit = Date().addingTimeInterval(90)
        do {
            try await client.applyWithRollback(token: token, timeout: 90)
            pendingDeadline = limit
            pendingUncertain = false
            hasStagedChanges = false
        } catch {
            self.error = "Could not verify whether the change was applied: \(error.localizedDescription)."
        }
    }

    private func finishPendingChange(keep: Bool) async {
        guard let client, let token else { return }
        pendingBusy = true
        defer { pendingBusy = false }
        error = nil
        do {
            if keep {
                try await client.confirmChanges(token: token)
            } else {
                do {
                    try await client.rollbackChanges(token: token)
                } catch RPCError.rpc(5) where pendingUncertain {
                    PendingChangeStore.shared.clear(routerKey: client.baseURL.absoluteString)
                }
                _ = try? await client.revertStagedChanges(token: token)
            }
            pendingDeadline = nil
            pendingUncertain = false
            hasStagedChanges = false
            pendingNotice = keep ? "Configuration changes confirmed." : "Configuration changes reverted."
            do {
                overview = try await client.overview(token: token)
                RouterRegistry.shared.update(windowID: windowID, deviceName: name, address: address, overview: overview)
            }
            catch { self.error = "The change completed, but the router could not be refreshed: \(error.localizedDescription)" }
        } catch {
            self.error = "Could not \(keep ? "confirm" : "revert") the change: \(error.localizedDescription)"
        }
    }

    private func changeInterface(_ interface: NetworkInterface) async {
        guard let client, let token else { return }
        loading = true
        defer { loading = false }
        error = nil
        do {
            try await client.setInterface(token: token, name: interface.name, up: !interface.isUp)
            overview = try await client.overview(token: token)
            RouterRegistry.shared.update(windowID: windowID, deviceName: name, address: address, overview: overview)
        } catch {
            self.error = "Could not complete or verify the interface action: \(error.localizedDescription)"
        }
    }

    private func refresh() async {
        guard let client, let token else { return }
        loading = true
        defer { loading = false }
        error = nil
        do {
            overview = try await client.overview(token: token)
            RouterRegistry.shared.update(windowID: windowID, deviceName: name, address: address, overview: overview)
        }
        catch { self.error = error.localizedDescription }
    }

    private func keepSessionAlive() async {
        guard !keepAliveBusy, let client, let currentToken = token else { return }
        keepAliveBusy = true
        defer { keepAliveBusy = false }
        do {
            try await client.keepSessionAlive(token: currentToken)
            await evaluateAlerts(client: client, token: currentToken)
        } catch let heartbeatError as RPCError where heartbeatError.isAccessDenied {
            guard !recoveryBlocked, pendingDeadline == nil, token == currentToken else { return }
            do {
                let newToken = try await client.login(username: username, password: password)
                try await client.keepSessionAlive(token: newToken)
                guard token == currentToken, pendingDeadline == nil else { return }
                token = newToken
                error = nil
            } catch let verificationError as RPCError where verificationError.isAccessDenied {
                guard token == currentToken else { return }
                recoveryBlocked = true
                self.error = "The router rejected session recovery. Check the account permissions and reconnect."
            } catch {
                guard token == currentToken else { return }
                self.error = "The router session expired and could not be restored: \(error.localizedDescription)"
            }
        } catch {
            // Temporary connectivity errors are retried on the next keep-alive.
        }
    }

    private func evaluateAlerts(client: RPCClient, token: String) async {
        guard notifyOnWANDown || notifyOnHighMemory || notifyOnNewDevice else { return }
        if notifyOnWANDown || notifyOnHighMemory, let latestOverview = try? await client.overview(token: token) {
            RouterRegistry.shared.update(windowID: windowID, deviceName: name, address: address, overview: latestOverview)
            if notifyOnWANDown, let wan = latestOverview.interfaces.first(where: { $0.name == "wan" || $0.name == "wan6" }) {
                if lastWANUp == true && !wan.isUp {
                    NotificationManager.postAlert(
                        title: "WAN Down on \(latestOverview.hostname)",
                        body: "Interface \(wan.name) is no longer up."
                    )
                }
                lastWANUp = wan.isUp
            }
            if notifyOnHighMemory, let mem = latestOverview.memory, mem.total > 0 {
                let ratio = Double(mem.total - mem.free) / Double(mem.total)
                if ratio > 0.90 && !lastHighMemoryNotified {
                    NotificationManager.postAlert(
                        title: "High Memory Usage on \(latestOverview.hostname)",
                        body: "Memory usage reached \(Int((ratio * 100).rounded()))%."
                    )
                    lastHighMemoryNotified = true
                } else if ratio < 0.80 {
                    lastHighMemoryNotified = false
                }
            }
        }
        if notifyOnNewDevice, let leases = try? await client.dhcpLeases(token: token) {
            let currentMACs = Set(leases.compactMap { $0.identifier?.uppercased() })
            if !knownDHCPMACs.isEmpty {
                let newlySeen = currentMACs.subtracting(knownDHCPMACs)
                if let firstNew = newlySeen.first,
                   let match = leases.first(where: { $0.identifier?.uppercased() == firstNew }) {
                    NotificationManager.postAlert(
                        title: "New Device on \(overview?.hostname ?? name)",
                        body: "\(match.hostname ?? firstNew) (\(match.addresses.first ?? ""))"
                    )
                }
            }
            knownDHCPMACs.formUnion(currentMACs)
        }
    }
}

private struct QuickJumpSheet: View {
    @Binding var selected: RouterSection
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [RouterSection] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return RouterSection.allCases.filter {
            text.isEmpty ||
            $0.rawValue.localizedCaseInsensitiveContains(text) ||
            NSLocalizedString($0.rawValue, comment: "").localizedCaseInsensitiveContains(text)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Jump to section…", text: $query)
                .textFieldStyle(.roundedBorder)
            List(filtered) { item in
                Button {
                    selected = item
                    dismiss()
                } label: {
                    Label(LocalizedStringKey(item.rawValue), systemImage: item.symbol)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .padding(.vertical, 2)
            }
            .frame(height: 260)
            HStack {
                Spacer()
                Button("Close") { dismiss() }
            }
        }
        .padding(20)
        .frame(width: 360)
    }
}
